-- Agency workers: their hours over the agency's own period, against its invoice.
--   1. Each agency has its terms: the period, the rate of an hour or a day, overtime, the fee.
--   2. A sheet counts the days of its workers in one period from Attendance, project by project.
--      Closing it keeps the figures and locks the days.
--   3. The agency's invoice is compared with the sheet before a bill is made. A difference needs
--      a reason. The bill is a draft: it is checked, approved and paid like any other.
-- Safe to run again.

-- @chunk
create table if not exists public.agency_terms (
  company_id uuid not null references public.companies(id) on delete cascade,
  agency_id uuid not null references public.partners(id) on delete cascade,
  cycle text not null default 'month' check (cycle in ('month', 'fortnight', 'week')),
  first_day integer not null default 1 check (first_day between 1 and 28),
  starts_on date not null default '2026-01-05',
  basis text not null default 'hour' check (basis in ('hour', 'day')),
  rate numeric(18,4) check (rate >= 0),
  normal_hours numeric(5,2) not null default 8 check (normal_hours > 0 and normal_hours <= 24),
  ot_multiplier numeric(6,3) not null default 1 check (ot_multiplier >= 0),
  break_minutes integer not null default 0 check (break_minutes between 0 and 240),
  fee_pct numeric(6,3) not null default 0 check (fee_pct between 0 and 100),
  due_days integer not null default 15 check (due_days between 0 and 180),
  account_id uuid references public.accounts(id),
  updated_at timestamptz not null default now(),
  primary key (company_id, agency_id)
);
comment on table public.agency_terms is 'What was agreed with an agency that supplies workers. starts_on is the first day of any one period, for weeks and fortnights.';
create table if not exists public.agency_rates (
  employee_id uuid primary key references public.hr_employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  rate numeric(18,4) not null check (rate >= 0)
);
comment on table public.agency_rates is 'The rate of one agency worker, where it is not the one of the agency.';
create table if not exists public.agency_sheets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  agency_id uuid not null references public.partners(id) on delete restrict,
  date_from date not null,
  date_to date not null check (date_to >= date_from),
  closed_at timestamptz,
  closed_by text,
  kept jsonb,
  invoice_no text,
  invoice_date date,
  invoice_amount numeric(18,2),
  note text,
  bill_id uuid references public.invoices(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, agency_id, date_from)
);
comment on table public.agency_sheets is 'The hours of one agency over one period. kept holds the figures once it is closed.';
do $$ declare t text; begin
  foreach t in array array['agency_terms', 'agency_rates', 'agency_sheets'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select to authenticated using (company_id in (select my_company_ids()) and can_see(company_id, ''salaries''))', t || '_r', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- The period of an agency that holds a day.
create or replace function public.agency_period(p_company uuid, p_agency uuid, p_date date, out d1 date, out d2 date)
language plpgsql stable security definer set search_path to 'public' as $function$
declare t agency_terms; n int;
begin
  select * into t from agency_terms where company_id = p_company and agency_id = p_agency;
  if coalesce(t.cycle, 'month') = 'month' then
    d1 := date_trunc('month', p_date)::date + coalesce(t.first_day, 1) - 1;
    if d1 > p_date then d1 := (date_trunc('month', p_date) - interval '1 month')::date + coalesce(t.first_day, 1) - 1; end if;
    d2 := (d1 + interval '1 month')::date - 1;
  else
    n := case t.cycle when 'week' then 7 else 14 end;
    d1 := t.starts_on + n * floor((p_date - t.starts_on)::numeric / n)::int;
    d2 := d1 + n - 1;
  end if;
end $function$;
revoke all on function public.agency_period(uuid, uuid, date) from public, anon, authenticated;

-- One line per worker and project. open: days with one punch, whose hours nobody can know.
create or replace function public.agency_hours(p_company uuid, p_agency uuid, p_from date, p_to date)
returns table(employee_id uuid, project_id uuid, days numeric, hours numeric, ot numeric, rate numeric, amount numeric, open integer)
language sql stable security definer set search_path to 'public' as $function$
  with t as (
    select coalesce(x.basis, 'hour') as basis, x.rate, coalesce(x.normal_hours, 8) as normal, coalesce(x.ot_multiplier, 1) as mult, coalesce(x.break_minutes, 0) as brk
      from (select 1) one left join agency_terms x on x.company_id = p_company and x.agency_id = p_agency
  ), d as (
    select h.employee_id, h.project_id, coalesce(r.rate, t.rate) as rate, t.basis, t.normal, t.mult, t.brk,
           h.kind = 'work' and (h.time_in is null) <> (h.time_out is null) as is_open,
           case when h.kind = 'night' then t.normal when h.kind = 'daynight' then 2 * t.normal
                when h.time_in is null or h.time_out is null then 0
                else (select greatest(0, s.m - case when s.m > 300 then t.brk else 0 end) / 60.0
                        from (select extract(epoch from (h.time_out - h.time_in + case when h.time_out < h.time_in then interval '24 hours' else interval '0' end)) / 60 as m) s) end as hrs,
           case when h.kind = 'daynight' then 2 else 1 end as shifts
      from hr_time_days h join hr_employees e on e.id = h.employee_id cross join t left join agency_rates r on r.employee_id = e.id
     where h.company_id = p_company and e.worker_type = 'agency' and e.agency_id = p_agency and h.work_date between p_from and p_to
       and h.kind in ('work', 'night', 'daynight') and (h.kind <> 'work' or h.time_in is not null or h.time_out is not null)
  ), m as (
    select d.*, case when is_open then 0 when hrs < normal / 2 then 0.5 else shifts end as dd, greatest(0, hrs - normal * shifts) as over from d
  )
  select m.employee_id, m.project_id, sum(m.dd)::numeric, round(sum(m.hrs)::numeric, 2), round(sum(m.over)::numeric, 2), max(m.rate),
         round(coalesce(sum(case when m.basis = 'day' then m.dd * m.rate + m.over * m.rate / m.normal * m.mult else (m.hrs - m.over) * m.rate + m.over * m.rate * m.mult end), 0)::numeric, 2),
         count(*) filter (where m.is_open)::int
    from m group by 1, 2
$function$;
revoke all on function public.agency_hours(uuid, uuid, date, date) from public, anon, authenticated;

create or replace function public.agency_figures(p_company uuid, p_agency uuid, p_from date, p_to date)
returns jsonb language sql stable security definer set search_path to 'public' as $function$
  with h as materialized (select * from agency_hours(p_company, p_agency, p_from, p_to)),
  s as (select coalesce(sum(amount), 0) as work, coalesce((select fee_pct from agency_terms where company_id = p_company and agency_id = p_agency), 0) as pct from h)
  select jsonb_build_object('work', s.work, 'fee', round(s.work * s.pct / 100, 2), 'total', s.work + round(s.work * s.pct / 100, 2), 'fee_pct', s.pct,
    'days', (select coalesce(sum(days), 0) from h), 'hours', (select coalesce(sum(hours), 0) from h), 'open', (select coalesce(sum(open), 0) from h),
    'norate', (select count(distinct employee_id) from h where rate is null),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'no', e.employee_no, 'days', x.days, 'hours', x.hours, 'ot', x.ot, 'rate', x.rate, 'own', own.rate is not null, 'amount', x.amount, 'open', x.open) order by e.name)
                 from (select employee_id, sum(days) days, sum(hours) hours, sum(ot) ot, max(rate) rate, sum(amount) amount, sum(open) open from h group by 1) x
                 join hr_employees e on e.id = x.employee_id left join agency_rates own on own.employee_id = e.id), '[]'::jsonb),
    'projects', coalesce((select jsonb_agg(jsonb_build_object('id', x.project_id, 'name', p.name, 'days', x.days, 'hours', x.hours, 'amount', x.amount) order by p.name nulls last)
                 from (select project_id, sum(days) days, sum(hours) hours, sum(amount) amount from h group by 1) x left join projects p on p.id = x.project_id), '[]'::jsonb)) from s
$function$;
revoke all on function public.agency_figures(uuid, uuid, date, date) from public, anon, authenticated;

create or replace function public.may_see_agency(p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select auth.uid() is null or (p_company in (select my_company_ids()) and can_see(p_company, 'salaries'))
$function$;
revoke all on function public.may_see_agency(uuid) from public, anon;
grant execute on function public.may_see_agency(uuid) to authenticated;

-- @chunk
-- Every agency of a company, the period it is in, and the sheets so far.
create or replace function public.agency_board(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if not may_see_agency(p_company) then raise exception 'Your role cannot see what agencies cost.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'terms', to_jsonb(t),
      'workers', (select count(*) from hr_employees e where e.company_id = p_company and e.agency_id = p.id and e.worker_type = 'agency' and e.is_active),
      'from', now_p.d1, 'to', now_p.d2, 'now', agency_figures(p_company, p.id, now_p.d1, now_p.d2) - 'people' - 'projects',
      'last_from', old_p.d1, 'last_to', old_p.d2, 'last', case when not exists (select 1 from agency_sheets s where s.company_id = p_company and s.agency_id = p.id and s.date_from = old_p.d1)
                                                               then agency_figures(p_company, p.id, old_p.d1, old_p.d2) - 'people' - 'projects' end,
      'sheets', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'from', s.date_from, 'to', s.date_to, 'closed', s.closed_at is not null, 'total', coalesce(s.kept, agency_figures(p_company, p.id, s.date_from, s.date_to)) -> 'total',
                             'invoice_no', s.invoice_no, 'invoice_amount', s.invoice_amount, 'bill_id', s.bill_id, 'bill_state', b.state, 'paid', b.payment_state) order by s.date_from desc)
                             from agency_sheets s left join invoices b on b.id = s.bill_id where s.company_id = p_company and s.agency_id = p.id), '[]'::jsonb)) order by p.name)
    from partners p left join agency_terms t on t.company_id = p_company and t.agency_id = p.id
    cross join lateral agency_period(p_company, p.id, current_date) now_p
    cross join lateral agency_period(p_company, p.id, now_p.d1 - 1) old_p
   where exists (select 1 from hr_employees e where e.company_id = p_company and e.agency_id = p.id and e.worker_type = 'agency') or t.agency_id is not null
      or exists (select 1 from agency_sheets s where s.company_id = p_company and s.agency_id = p.id)), '[]'::jsonb);
end $function$;
revoke all on function public.agency_board(uuid) from public, anon;
grant execute on function public.agency_board(uuid) to authenticated;

create or replace function public.agency_terms_set(p_company uuid, p_agency uuid, p jsonb)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  if not may_pay(p_company) then raise exception 'Your role cannot change what was agreed with an agency.'; end if;
  if not exists (select 1 from partners where id = p_agency and (company_id = p_company or company_id is null)) then raise exception 'This agency is not in this company.'; end if;
  if nullif(p ->> 'account_id', '') is not null and not exists (select 1 from accounts where id = (p ->> 'account_id')::uuid and company_id = p_company) then raise exception 'This account is not in this company.'; end if;
  insert into agency_terms(company_id, agency_id, cycle, first_day, starts_on, basis, rate, normal_hours, ot_multiplier, break_minutes, fee_pct, due_days, account_id)
  values (p_company, p_agency, coalesce(p ->> 'cycle', 'month'), coalesce((p ->> 'first_day')::int, 1), coalesce(nullif(p ->> 'starts_on', '')::date, '2026-01-05'), coalesce(p ->> 'basis', 'hour'), (p ->> 'rate')::numeric,
          coalesce((p ->> 'normal_hours')::numeric, 8), coalesce((p ->> 'ot_multiplier')::numeric, 1), coalesce((p ->> 'break_minutes')::int, 0), coalesce((p ->> 'fee_pct')::numeric, 0), coalesce((p ->> 'due_days')::int, 15), nullif(p ->> 'account_id', '')::uuid)
  on conflict (company_id, agency_id) do update set cycle = excluded.cycle, first_day = excluded.first_day, starts_on = excluded.starts_on, basis = excluded.basis, rate = excluded.rate, normal_hours = excluded.normal_hours,
     ot_multiplier = excluded.ot_multiplier, break_minutes = excluded.break_minutes, fee_pct = excluded.fee_pct, due_days = excluded.due_days, account_id = excluded.account_id, updated_at = now();
end $function$;
revoke all on function public.agency_terms_set(uuid, uuid, jsonb) from public, anon;
grant execute on function public.agency_terms_set(uuid, uuid, jsonb) to authenticated;

create or replace function public.agency_rate_set(p_employee uuid, p_rate numeric)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare e hr_employees;
begin
  select * into e from hr_employees where id = p_employee;
  if e.id is null or not may_pay(e.company_id) then raise exception 'Your role cannot change this rate.'; end if;
  if p_rate is null then delete from agency_rates where employee_id = p_employee; return; end if;
  insert into agency_rates(employee_id, company_id, rate) values (p_employee, e.company_id, p_rate) on conflict (employee_id) do update set rate = excluded.rate;
end $function$;
revoke all on function public.agency_rate_set(uuid, numeric) from public, anon;
grant execute on function public.agency_rate_set(uuid, numeric) to authenticated;

-- The sheet of the period that holds a day, started the first time it is asked for.
create or replace function public.agency_sheet_open(p_company uuid, p_agency uuid, p_date date)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare w record; sid uuid;
begin
  if not may_pay(p_company) then raise exception 'Your role cannot prepare agency hours.'; end if;
  if not exists (select 1 from partners where id = p_agency and (company_id = p_company or company_id is null)) then raise exception 'This agency is not in this company.'; end if;
  select * into w from agency_period(p_company, p_agency, p_date);
  select id into sid from agency_sheets where company_id = p_company and agency_id = p_agency and date_from <= w.d2 and date_to >= w.d1 order by date_from desc limit 1;
  if sid is not null then return sid; end if;
  insert into agency_sheets(company_id, agency_id, date_from, date_to) values (p_company, p_agency, w.d1, w.d2) returning id into sid;
  return sid;
end $function$;
revoke all on function public.agency_sheet_open(uuid, uuid, date) from public, anon;
grant execute on function public.agency_sheet_open(uuid, uuid, date) to authenticated;

create or replace function public.agency_sheet(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare s agency_sheets;
begin
  select * into s from agency_sheets where id = p_id;
  if s.id is null or not may_see_agency(s.company_id) then raise exception 'This sheet no longer exists, or your role cannot see it.'; end if;
  return (to_jsonb(s) - 'kept') || jsonb_build_object('name', (select name from partners where id = s.agency_id), 'terms', (select to_jsonb(t) from agency_terms t where t.company_id = s.company_id and t.agency_id = s.agency_id),
    'fig', coalesce(s.kept, agency_figures(s.company_id, s.agency_id, s.date_from, s.date_to)), 'bill_state', (select state from invoices where id = s.bill_id), 'bill_number', (select number from invoices where id = s.bill_id));
end $function$;
revoke all on function public.agency_sheet(uuid) from public, anon;
grant execute on function public.agency_sheet(uuid) to authenticated;

create or replace function public.agency_sheet_close(p_id uuid, p_close boolean)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare s agency_sheets; f jsonb;
begin
  select * into s from agency_sheets where id = p_id for update;
  if s.id is null or not may_pay(s.company_id) then raise exception 'Your role cannot close agency hours.'; end if;
  if not p_close then
    if s.bill_id is not null then raise exception 'A bill was made from this sheet. Delete the draft bill first.'; end if;
    update agency_sheets set closed_at = null, closed_by = null, kept = null where id = p_id; return;
  end if;
  if s.closed_at is not null then return; end if;
  if s.date_to >= current_date then raise exception 'The period ends on %. Close it after that day.', to_char(s.date_to, 'DD Mon YYYY'); end if;
  f := agency_figures(s.company_id, s.agency_id, s.date_from, s.date_to);
  if (f ->> 'open')::int > 0 then raise exception '% with only one punch: nobody can tell the hours. Correct them first.', (f ->> 'open') || case when (f ->> 'open')::int = 1 then ' day' else ' days' end; end if;
  if (f ->> 'norate')::int > 0 then raise exception '% without a rate. Set the rate of the agency, or of each of them.', (f ->> 'norate') || case when (f ->> 'norate')::int = 1 then ' worker' else ' workers' end; end if;
  update agency_sheets set closed_at = now(), closed_by = lower(coalesce(auth.jwt() ->> 'email', '')), kept = f where id = p_id;
end $function$;
revoke all on function public.agency_sheet_close(uuid, boolean) from public, anon;
grant execute on function public.agency_sheet_close(uuid, boolean) to authenticated;

-- The agency's invoice against the sheet, and a draft bill from it.
create or replace function public.agency_sheet_bill(p_id uuid, p_no text, p_date date, p_amount numeric, p_note text, p_number text)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare s agency_sheets; t agency_terms; c companies; bid uuid; diff numeric; r record; n int := 10; one uuid; per text;
begin
  select * into s from agency_sheets where id = p_id for update;
  if s.id is null or not may_pay(s.company_id) then raise exception 'Your role cannot make this bill.'; end if;
  if s.closed_at is null then raise exception 'Close the hours first, so the bill and the sheet say the same.'; end if;
  if s.bill_id is not null then raise exception 'A bill was already made from this sheet.'; end if;
  if nullif(btrim(p_no), '') is null then raise exception 'Type the number of the agency''s invoice.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Type the amount of the invoice before tax.'; end if;
  if exists (select 1 from invoices i where i.company_id = s.company_id and i.move_type = 'in_invoice' and i.partner_id = s.agency_id and lower(btrim(i.ref)) = lower(btrim(p_no)) and i.state <> 'cancel') then raise exception 'A bill with this invoice number already exists for this agency.'; end if;
  select * into t from agency_terms where company_id = s.company_id and agency_id = s.agency_id;
  select * into c from companies where id = s.company_id;
  diff := round(p_amount - (s.kept ->> 'total')::numeric, 2);
  if diff <> 0 and nullif(btrim(p_note), '') is null then raise exception 'The invoice differs from the hours by %. Write why it is accepted, or ask the agency to correct it.', diff; end if;
  per := to_char(s.date_from, 'DD Mon') || ' to ' || to_char(s.date_to, 'DD Mon YYYY');
  -- one project: the bill is the project's. Several: the sheet itself carries the cost of each.
  if jsonb_array_length(s.kept -> 'projects') = 1 then one := (s.kept -> 'projects' -> 0 ->> 'id')::uuid; end if;
  insert into invoices(company_id, move_type, partner_id, number, ref, invoice_date, due_date, currency_code, state, project_id, amount_untaxed, amount_tax, amount_total, amount_residual, created_by)
  values (s.company_id, 'in_invoice', s.agency_id, p_number, btrim(p_no), coalesce(p_date, current_date), coalesce(p_date, s.date_to) + coalesce(t.due_days, 15), c.currency_code, 'draft', one, p_amount, 0, p_amount, p_amount, auth.uid()) returning id into bid;
  for r in select x ->> 'name' as name, (x ->> 'hours')::numeric as hours, (x ->> 'days')::numeric as days, (x ->> 'amount')::numeric as amount from jsonb_array_elements(s.kept -> 'projects') x loop
    insert into invoice_lines(company_id, invoice_id, sequence, name, quantity, unit_price, price_subtotal, account_id)
    values (s.company_id, bid, n, 'Agency workers, ' || per || ', ' || coalesce(r.name, 'no project') || ' (' || trim_scale(r.days) || ' days, ' || trim_scale(r.hours) || ' h)', 1, r.amount, r.amount, t.account_id); n := n + 10;
  end loop;
  if (s.kept ->> 'fee')::numeric <> 0 then
    insert into invoice_lines(company_id, invoice_id, sequence, name, quantity, unit_price, price_subtotal, account_id)
    values (s.company_id, bid, n, 'Agency fee, ' || trim_scale((s.kept ->> 'fee_pct')::numeric) || '%', 1, (s.kept ->> 'fee')::numeric, (s.kept ->> 'fee')::numeric, t.account_id); n := n + 10;
  end if;
  if diff <> 0 then
    insert into invoice_lines(company_id, invoice_id, sequence, name, quantity, unit_price, price_subtotal, account_id)
    values (s.company_id, bid, n, 'Difference with the hours: ' || left(btrim(p_note), 200), 1, diff, diff, t.account_id);
  end if;
  update agency_sheets set invoice_no = btrim(p_no), invoice_date = p_date, invoice_amount = p_amount, note = nullif(btrim(p_note), ''), bill_id = bid where id = p_id;
  return bid;
end $function$;
revoke all on function public.agency_sheet_bill(uuid, text, date, numeric, text, text) from public, anon;
grant execute on function public.agency_sheet_bill(uuid, text, date, numeric, text, text) to authenticated;

-- A closed sheet in the cost of each project, with its share of the fee, unless its bill is
-- posted on the project itself.
create or replace function public.project_agency_cost(p_company uuid, p_project uuid default null)
returns table(project_id uuid, amount numeric) language sql stable security definer set search_path to 'public' as $function$
  select (x ->> 'id')::uuid, sum((x ->> 'amount')::numeric * (1 + (s.kept ->> 'fee_pct')::numeric / 100))
    from agency_sheets s cross join lateral jsonb_array_elements(s.kept -> 'projects') x left join invoices b on b.id = s.bill_id
   where s.company_id = p_company and s.closed_at is not null and x ->> 'id' is not null and (p_project is null or (x ->> 'id')::uuid = p_project)
     and not (b.id is not null and b.state = 'posted' and b.project_id is not null)
     and p_company in (select my_company_ids()) and p_company not in (select my_cost_closed_ids()) and can_see(p_company, 'costs')
   group by 1
$function$;
revoke all on function public.project_agency_cost(uuid, uuid) from public, anon;
grant execute on function public.project_agency_cost(uuid, uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.guard_time_day_posted()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.hr_time_days;
begin
  if tg_op = 'DELETE' then d := old; else d := new; end if;
  if tg_op = 'UPDATE' and (new.time_in, new.time_out, new.kind, new.excused, new.project_id) is not distinct from (old.time_in, old.time_out, old.kind, old.excused, old.project_id) then return new; end if;
  if auth.uid() is null then return d; end if;
  if exists (select 1 from public.hr_payslips s where s.employee_id = d.employee_id and s.company_id = d.company_id
        and s.pay_by = 'time' and s.state in ('confirmed', 'paid') and d.work_date between s.date_from and s.date_to) then
    raise exception 'The pay for % is already posted, so that day can no longer be changed.', to_char(d.work_date, 'DD Mon YYYY');
  end if;
  if exists (select 1 from public.hr_payslips s join public.hr_payslip_runs r on r.id = s.run_id where s.employee_id = d.employee_id and s.company_id = d.company_id
        and s.pay_by = 'time' and r.attendance_closed_at is not null and d.work_date between s.date_from and s.date_to) then
    raise exception 'The attendance for % is closed for pay. Reopen it on the pay run first.', to_char(d.work_date, 'DD Mon YYYY');
  end if;
  if exists (select 1 from public.agency_sheets s join public.hr_employees e on e.id = d.employee_id where s.company_id = d.company_id and s.agency_id = e.agency_id and e.worker_type = 'agency'
        and s.closed_at is not null and d.work_date between s.date_from and s.date_to) then
    raise exception 'The agency hours for % are closed. Reopen the agency sheet first.', to_char(d.work_date, 'DD Mon YYYY');
  end if;
  return d;
end $function$;

CREATE OR REPLACE FUNCTION public.project_cost_parts(p_company uuid, p_project uuid DEFAULT NULL::uuid)
 RETURNS TABLE(project_id uuid, kind text, cost_code_id uuid, currency_code text, amount numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with ok as (
    select c.id, c.currency_code as home from public.companies c
     where c.id = p_company and c.id in (select public.my_company_ids())
       and c.id not in (select public.my_cost_closed_ids())
  ), pc as materialized (
    select x.product_id, x.cost_code_id from ok, public.product_cost_codes(ok.id) x
  ), bids as (
    select t.id, t.project_id, k.total_cost from public.tenders t join ok on t.company_id = ok.id
      join public.tender_costs k on k.tender_id = t.id
     where t.project_id is not null and t.status not in ('lost', 'cancelled')
       and (p_project is null or t.project_id = p_project)
  ), bparts as (
    select b.id, b.project_id, x.cost_code_id, sum(l.quantity * x.amount) as amt
      from bids b join public.tender_line_parts x on x.tender_id = b.id join public.tender_lines l on l.id = x.line_id
     group by 1, 2, 3
  ), bills as (
    select i.id, i.project_id, i.cost_code_id, coalesce(i.currency_code, ok.home) as cur, coalesce(nullif(i.amount_untaxed, 0), i.amount_total, 0) as head
      from public.invoices i join ok on i.company_id = ok.id
     where i.move_type = 'in_invoice' and i.state = 'posted' and i.project_id is not null
       and (p_project is null or i.project_id = p_project)
  ), z as (
    select project_id, 'estimate'::text as kind, cost_code_id, (select home from ok) as cur, amt from bparts
    union all   -- what the lines do not split stays visible, without a part
    select b.project_id, 'estimate', null, (select home from ok), coalesce(b.total_cost, 0) - coalesce((select sum(x.amt) from bparts x where x.id = b.id), 0) from bids b
    union all
    select g.project_id, 'budget', g.cost_code_id, ok.home, g.amount from public.project_budgets g join ok on g.company_id = ok.id
     where p_project is null or g.project_id = p_project
    union all
    select o.project_id, 'ordered', coalesce(l.cost_code_id, o.cost_code_id, pc.cost_code_id), coalesce(o.currency_code, ok.home), l.price_subtotal
      from public.purchase_orders o join ok on o.company_id = ok.id
      join public.purchase_order_lines l on l.order_id = o.id left join pc on pc.product_id = l.product_id
     where o.project_id is not null and o.state in ('sent', 'purchase', 'done') and (p_project is null or o.project_id = p_project)
    union all
    select o.project_id, 'ordered', o.cost_code_id, coalesce(o.currency_code, ok.home), coalesce(nullif(o.amount_untaxed, 0), o.amount_total, 0)
      from public.purchase_orders o join ok on o.company_id = ok.id
     where o.project_id is not null and o.state in ('sent', 'purchase', 'done') and (p_project is null or o.project_id = p_project)
       and not exists (select 1 from public.purchase_order_lines l where l.order_id = o.id)
    union all
    select b.project_id, 'bill', coalesce(l.cost_code_id, b.cost_code_id, pc.cost_code_id), b.cur, l.price_subtotal
      from bills b join public.invoice_lines l on l.invoice_id = b.id
      left join public.products p on p.id = l.product_id left join pc on pc.product_id = l.product_id
     where coalesce(p.type, '') not in ('storable', 'consumable')
    union all
    select b.project_id, 'bill', b.cost_code_id, b.cur, b.head from bills b
     where not exists (select 1 from public.invoice_lines l where l.invoice_id = b.id)
    union all
    select m.project_id, 'issue', coalesce(m.cost_code_id, pc.cost_code_id), ok.home, m.quantity * coalesce(p.cost_price, 0)
      from public.stock_moves m join ok on m.company_id = ok.id
      join public.products p on p.id = m.product_id left join pc on pc.product_id = m.product_id
     where m.project_id is not null and (p_project is null or m.project_id = p_project)
    union all
    select j.project_id, 'labour', (select c.id from public.cost_codes c where c.company_id = ok.id and c.is_active and c.category ilike 'labour%' order by c.sort, c.code limit 1), ok.home, j.labour_cost
      from public.install_jobs j join ok on j.company_id = ok.id
     where j.project_id is not null and (p_project is null or j.project_id = p_project)
    union all   -- payslips, by the days each person worked on the project (329)
    select y.project_id, 'labour', (select c.id from public.cost_codes c where c.company_id = ok.id and c.is_active and c.category ilike 'labour%' order by c.sort, c.code limit 1), ok.home, y.amount
      from ok, public.project_payroll_cost(ok.id, p_project) y
    union all   -- hours people logged on the project, where an hour has a cost (330)
    select y.project_id, 'labour', (select c.id from public.cost_codes c where c.company_id = ok.id and c.is_active and c.category ilike 'labour%' order by c.sort, c.code limit 1), ok.home, y.amount
      from ok, public.project_time_cost(ok.id, p_project) y
    union all   -- closed hours of agency workers (331)
    select y.project_id, 'labour', (select c.id from public.cost_codes c where c.company_id = ok.id and c.is_active and c.category ilike 'labour%' order by c.sort, c.code limit 1), ok.home, y.amount
      from ok, public.project_agency_cost(ok.id, p_project) y
  )
  select z.project_id, z.kind, z.cost_code_id, z.cur, round(sum(z.amt), 2) from z
   group by 1, 2, 3, 4 having abs(sum(z.amt)) >= 0.05
$function$;

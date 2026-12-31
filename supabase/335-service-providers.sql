-- Outsourcing: people on their own service contract, beside the workers an agency sends (331).
--   1. A contract has a fee for each of its periods. The fee follows the hours worked against
--      the hours expected, or is fixed.
--   2. The provider sends invoices on account while the period runs. Each one is compared with
--      what is earned so far before a draft bill is made. Closing a period keeps its figures
--      and locks its days. What was paid too much comes off the next period.
--   3. A signed contract ends the person's pay terms the day before it starts, so nobody is
--      paid twice for one day.
--   4. The bills and payments of a provider are somebody's pay: whoever cannot see salaries
--      does not see them in Purchase either.
-- Additive, safe to run again.

-- @chunk
alter table public.hr_employees drop constraint if exists hr_employees_worker_type_check;
alter table public.hr_employees add constraint hr_employees_worker_type_check check (worker_type in ('staff', 'day', 'agency', 'provider'));

create table if not exists public.service_contracts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.hr_employees(id) on delete no action,
  partner_id uuid not null references public.partners(id) on delete no action,
  title text not null,
  date_from date not null,
  date_to date not null check (date_to >= date_from),
  measured boolean not null default true,
  hours_week numeric(5,2) not null default 45 check (hours_week > 0 and hours_week <= 100),
  break_minutes integer not null default 60 check (break_minutes between 0 and 240),
  project_id uuid references public.projects(id) on delete set null,
  account_id uuid references public.accounts(id),
  due_days integer not null default 0 check (due_days between 0 and 180),
  penalty numeric(18,2) check (penalty >= 0),
  note text,
  signed_on date,
  signed_by text,
  ended_on date,
  end_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ended_on is null or signed_on is not null)
);
comment on table public.service_contracts is 'A person who works under a service contract and sends invoices. Not signed yet: signed_on is empty and nothing is paid from it.';
comment on column public.service_contracts.partner_id is 'The contact whose invoices are paid: the person, or the company they invoice through.';
create index if not exists idx_service_contracts_employee on public.service_contracts(employee_id);
create index if not exists idx_service_contracts_partner on public.service_contracts(partner_id);
create index if not exists idx_service_contracts_company on public.service_contracts(company_id);

create table if not exists public.service_periods (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.service_contracts(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  date_from date not null,
  date_to date not null check (date_to >= date_from),
  fee numeric(18,2) not null check (fee >= 0),
  expected_hours numeric(9,2),
  extra_hours numeric(9,2) not null default 0 check (extra_hours >= 0),
  extra_note text,
  closed_at timestamptz,
  closed_by text,
  kept jsonb,
  unique (contract_id, date_from)
);
comment on table public.service_periods is 'The fee of one period of a service contract. extra_hours are those approved in writing above the expected ones. kept holds hours and earned once it is closed.';
create index if not exists idx_service_periods_company on public.service_periods(company_id);

create table if not exists public.service_bills (
  bill_id uuid primary key references public.invoices(id) on delete cascade,
  period_id uuid not null references public.service_periods(id) on delete no action,
  company_id uuid not null references public.companies(id) on delete cascade,
  note text,
  created_at timestamptz not null default now()
);
comment on table public.service_bills is 'Which period of a service contract a bill is paid against. The amount is read from the bill itself.';
create index if not exists idx_service_bills_period on public.service_bills(period_id);
create index if not exists idx_service_bills_company on public.service_bills(company_id);

do $$ declare t text; begin
  foreach t in array array['service_contracts', 'service_periods', 'service_bills'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select to authenticated using (company_id in (select my_company_ids()) and can_see(company_id, ''salaries''))', t || '_r', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  foreach t in array array['service_contracts', 'service_periods'] loop
    execute format('drop trigger if exists trg_audit on public.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute function public.audit_row()', t);
  end loop;
end $$;

-- @chunk
-- The hours of a person from one day to another. open: days with one punch only. A day off,
-- a holiday or a leave is no hours. A break is taken off a day of more than five hours.
create or replace function public.service_hours(p_contract uuid, p_from date, p_to date)
returns table(work_date date, time_in time, time_out time, kind text, hours numeric, is_open boolean)
language sql stable security definer set search_path to 'public' as $function$
  select d.work_date, d.time_in, d.time_out, d.kind,
         round((case when d.kind in ('night', 'daynight') then coalesce(sh.net, c.hours_week / 5) * case when d.kind = 'night' then 1 else 2 end
              when d.time_in is null or d.time_out is null then 0
              else greatest(0, s.m - case when s.m > 300 then c.break_minutes else 0 end) / 60.0 end)::numeric, 2),
         d.kind = 'work' and d.work_date < current_date and (d.time_in is null) <> (d.time_out is null)
    from service_contracts c
    join hr_time_days d on d.employee_id = c.employee_id and d.company_id = c.company_id and d.work_date between p_from and p_to
    join hr_employees e on e.id = c.employee_id
    left join lateral (select greatest(0, h.hours - c.break_minutes / 60.0) as net from hr_shifts h where h.id = e.shift_id) sh on true
    cross join lateral (select extract(epoch from (d.time_out - d.time_in + case when d.time_out < d.time_in then interval '24 hours' else interval '0' end)) / 60 as m) s
   where c.id = p_contract and d.kind in ('work', 'night', 'daynight') and (d.kind <> 'work' or d.time_in is not null or d.time_out is not null)
$function$;
revoke all on function public.service_hours(uuid, date, date) from public, anon, authenticated;

-- Every period of a contract with what it earned, what was invoiced and what is left. A
-- period that was invoiced for more than it earned hands the difference to the next one.
create or replace function public.service_figures(p_contract uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare c service_contracts; p service_periods; out jsonb := '[]'::jsonb; last date; upto date; h numeric; o int; earned numeric; inv numeric; paid numeric; n int; brought numeric := 0; bal numeric; st text; prev_closed boolean := true;
begin
  select * into c from service_contracts where id = p_contract;
  for p in select * from service_periods where contract_id = p_contract order by date_from loop
    last := least(p.date_to, coalesce(c.ended_on, p.date_to)); upto := least(last, current_date); h := 0; o := 0; earned := 0;
    st := case when c.ended_on is not null and p.date_from > c.ended_on then 'dropped' when p.closed_at is not null then 'closed'
               when p.date_from > current_date then 'later' when last >= current_date then 'running' else 'over' end;
    if st = 'closed' then
      h := (p.kept ->> 'hours')::numeric; earned := (p.kept ->> 'earned')::numeric; last := (p.kept ->> 'to')::date;
    elsif st in ('running', 'over') then
      select coalesce(sum(x.hours), 0), count(*) filter (where x.is_open) into h, o from service_hours(c.id, p.date_from, upto) x;
      if c.measured then earned := round(p.fee * least(h, p.expected_hours + p.extra_hours) / nullif(p.expected_hours, 0), 2);
      else earned := round(p.fee * (upto - p.date_from + 1) / (p.date_to - p.date_from + 1), 2); end if;
    end if;
    select coalesce(sum(i.amount_untaxed), 0), coalesce(sum(case when i.state = 'posted' then i.amount_total - i.amount_residual else 0 end), 0), count(*) into inv, paid, n
      from service_bills b join invoices i on i.id = b.bill_id where b.period_id = p.id and i.state <> 'cancel';
    bal := coalesce(earned, 0) + brought - inv;
    out := out || jsonb_build_object('id', p.id, 'from', p.date_from, 'to', p.date_to, 'last', last, 'fee', p.fee, 'expected', p.expected_hours, 'extra', p.extra_hours, 'extra_note', p.extra_note,
      'state', st, 'hours', h, 'open', o, 'earned', coalesce(earned, 0), 'brought', brought, 'invoiced', inv, 'paid', paid, 'bills', n, 'balance', bal, 'closed_by', p.closed_by);
    brought := case when st = 'closed' then least(0, bal) else 0 end;
  end loop;
  return out;
end $function$;
revoke all on function public.service_figures(uuid) from public, anon, authenticated;

create or replace function public.service_status(c service_contracts)
returns text language sql stable set search_path to 'public' as $function$
  select case when c.signed_on is null then 'draft' when c.ended_on is not null and c.ended_on < current_date then 'ended' when c.date_to < current_date then 'ended'
              when c.date_from > current_date then 'later' else 'running' end
$function$;
revoke all on function public.service_status(service_contracts) from public, anon, authenticated;

create or replace function public.service_board(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if not may_see_agency(p_company) then raise exception 'Your role cannot see what service providers cost.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'employee_id', c.employee_id, 'name', e.name, 'title', c.title, 'from', c.date_from, 'to', coalesce(c.ended_on, c.date_to), 'status', service_status(c),
      'measured', c.measured, 'payroll', e.worker_type in ('staff', 'day'), 'periods', service_figures(c.id)) order by service_status(c) = 'ended', e.name, c.date_from)
    from service_contracts c join hr_employees e on e.id = c.employee_id where c.company_id = p_company), '[]'::jsonb);
end $function$;
revoke all on function public.service_board(uuid) from public, anon;
grant execute on function public.service_board(uuid) to authenticated;

create or replace function public.service_contract(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare c service_contracts;
begin
  select * into c from service_contracts where id = p_id;
  if c.id is null or not may_see_agency(c.company_id) then raise exception 'This contract no longer exists, or your role cannot see it.'; end if;
  return to_jsonb(c) || jsonb_build_object('status', service_status(c), 'periods', service_figures(c.id),
    'person', (select jsonb_build_object('name', e.name, 'type', e.worker_type, 'no', e.employee_no, 'login', e.user_id is not null, 'active', e.is_active, 'shift', e.shift_id is not null) from hr_employees e where e.id = c.employee_id),
    'partner', (select name from partners where id = c.partner_id), 'project', (select name from projects where id = c.project_id),
    'tasks', (select count(*) from project_tasks t where t.company_id = c.company_id and t.assignee_id = c.employee_id and t.completed_at is null and coalesce(t.board_stage, '') <> 'done'),
    'pay_terms', (select count(*) from hr_contracts k where k.employee_id = c.employee_id and k.state = 'running' and (k.date_end is null or k.date_end >= c.date_from)),
    'bills', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'period_id', b.period_id, 'number', i.number, 'ref', i.ref, 'date', i.invoice_date, 'amount', i.amount_untaxed, 'state', i.state, 'paid', i.payment_state, 'left', i.amount_residual, 'note', b.note) order by i.invoice_date, b.created_at)
                         from service_bills b join service_periods p on p.id = b.period_id join invoices i on i.id = b.bill_id where p.contract_id = c.id), '[]'::jsonb));
end $function$;
revoke all on function public.service_contract(uuid) from public, anon;
grant execute on function public.service_contract(uuid) to authenticated;

create or replace function public.service_period_days(p_period uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare p service_periods; c service_contracts;
begin
  select * into p from service_periods where id = p_period;
  if p.id is null or not may_see_agency(p.company_id) then raise exception 'This period no longer exists, or your role cannot see it.'; end if;
  select * into c from service_contracts where id = p.contract_id;
  return coalesce((select jsonb_agg(jsonb_build_object('date', x.work_date, 'in', to_char(x.time_in, 'HH24:MI'), 'out', to_char(x.time_out, 'HH24:MI'), 'kind', x.kind, 'hours', x.hours, 'open', x.is_open) order by x.work_date)
    from service_hours(c.id, p.date_from, least(p.date_to, coalesce(c.ended_on, p.date_to), current_date)) x), '[]'::jsonb);
end $function$;
revoke all on function public.service_period_days(uuid) from public, anon;
grant execute on function public.service_period_days(uuid) to authenticated;

-- @chunk
-- One contract, written whole. A period that is closed or has an invoice keeps its days and fee.
create or replace function public.service_contract_set(p_company uuid, p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare c service_contracts; e hr_employees; eid uuid := nullif(p ->> 'employee_id', '')::uuid; pid uuid := nullif(p ->> 'partner_id', '')::uuid; acc uuid := nullif(p ->> 'account_id', '')::uuid; prj uuid := nullif(p ->> 'project_id', '')::uuid;
  d1 date := nullif(p ->> 'date_from', '')::date; d2 date := nullif(p ->> 'date_to', '')::date; hw numeric := coalesce(nullif(p ->> 'hours_week', '')::numeric, 45); r record; nxt date; cid uuid; k service_periods; keep date[] := '{}';
begin
  if not may_pay(p_company) then raise exception 'Your role cannot change service contracts.'; end if;
  if nullif(btrim(p ->> 'title'), '') is null then raise exception 'Write what the person does for you.'; end if;
  if d1 is null or d2 is null or d2 < d1 then raise exception 'Give the first and the last day of the contract.'; end if;
  if jsonb_array_length(coalesce(p -> 'periods', '[]'::jsonb)) = 0 then raise exception 'A contract needs at least one period with its fee.'; end if;
  if p_id is not null then
    select * into c from service_contracts where id = p_id and company_id = p_company for update;
    if c.id is null then raise exception 'This contract no longer exists.'; end if;
    if c.ended_on is not null then raise exception 'This contract was ended. Take the end back before changing it.'; end if;
    eid := c.employee_id;
    if c.signed_on is not null and d1 <> c.date_from then raise exception 'The first day of a signed contract stays as it is.'; end if;
  end if;
  if eid is null then
    if nullif(btrim(p ->> 'name'), '') is null then raise exception 'Choose the person, or type the name of a new one.'; end if;
    insert into hr_employees(company_id, name, first_name, last_name, worker_type, employee_type, is_active, hire_date) values (p_company, btrim(p ->> 'name'), split_part(btrim(p ->> 'name'), ' ', 1), nullif(btrim(substr(btrim(p ->> 'name'), length(split_part(btrim(p ->> 'name'), ' ', 1)) + 1)), ''), 'provider', 'contractor', true, d1) returning id into eid;
  end if;
  select * into e from hr_employees where id = eid and company_id = p_company;
  if e.id is null then raise exception 'This person is not in this company.'; end if;
  if e.worker_type = 'agency' then raise exception '% is sent by an agency, which sends the invoice. Change what the person is on their page first.', e.name; end if;
  if exists (select 1 from service_contracts o where o.employee_id = eid and o.id is distinct from p_id and o.date_from <= d2 and coalesce(o.ended_on, o.date_to) >= d1) then raise exception '% already has a service contract over these days.', e.name; end if;
  if pid is null then pid := employee_partner(eid); end if;
  if not exists (select 1 from partners x where x.id = pid and (x.company_id = p_company or x.company_id is null)) then raise exception 'The contact who sends the invoices is not in this company.'; end if;
  if acc is not null and not exists (select 1 from accounts a where a.id = acc and a.company_id = p_company) then raise exception 'This account is not in this company.'; end if;
  if prj is not null and not exists (select 1 from projects x where x.id = prj and x.company_id = p_company) then raise exception 'This project is not in this company.'; end if;
  if c.id is not null and pid <> c.partner_id and exists (select 1 from service_bills b join service_periods q on q.id = b.period_id where q.contract_id = c.id) then raise exception 'Invoices were already received from the first contact, so it stays on this contract.'; end if;

  if p_id is null then
    insert into service_contracts(company_id, employee_id, partner_id, title, date_from, date_to) values (p_company, eid, pid, btrim(p ->> 'title'), d1, d2) returning id into cid;
  else cid := p_id; end if;
  update service_contracts set partner_id = pid, title = btrim(p ->> 'title'), date_from = d1, date_to = d2, measured = coalesce((p ->> 'measured')::boolean, true), hours_week = hw, break_minutes = coalesce(nullif(p ->> 'break_minutes', '')::int, 60),
     project_id = prj, account_id = acc, due_days = coalesce(nullif(p ->> 'due_days', '')::int, 0), penalty = nullif(p ->> 'penalty', '')::numeric, note = nullif(btrim(p ->> 'note'), ''), updated_at = now() where id = cid;

  nxt := d1;
  for r in select (x ->> 'from')::date as f, (x ->> 'to')::date as t, (x ->> 'fee')::numeric as fee from jsonb_array_elements(p -> 'periods') x order by 1 loop
    if r.f is distinct from nxt or r.t is null or r.t < r.f then raise exception 'The periods must follow each other without a gap. The one from % should start on %.', coalesce(to_char(r.f, 'DD Mon YYYY'), 'an empty day'), to_char(nxt, 'DD Mon YYYY'); end if;
    if r.fee is null or r.fee < 0 then raise exception 'Give the fee of the period from %.', to_char(r.f, 'DD Mon YYYY'); end if;
    select * into k from service_periods where contract_id = cid and date_from = r.f;
    if k.id is not null and (k.closed_at is not null or exists (select 1 from service_bills b where b.period_id = k.id)) then
      if (k.date_to, k.fee) is distinct from (r.t, r.fee::numeric(18,2)) then raise exception 'The period from % is closed or has an invoice, so its days and fee stay as they are.', to_char(r.f, 'DD Mon YYYY'); end if;
      if k.closed_at is null then update service_periods set expected_hours = round((r.t - r.f + 1) / 7.0 * hw) where id = k.id; end if;
    elsif k.id is not null then
      update service_periods set date_to = r.t, fee = r.fee, expected_hours = round((r.t - r.f + 1) / 7.0 * hw) where id = k.id;
    else
      insert into service_periods(contract_id, company_id, date_from, date_to, fee, expected_hours) values (cid, p_company, r.f, r.t, r.fee, round((r.t - r.f + 1) / 7.0 * hw));
    end if;
    keep := keep || r.f; nxt := r.t + 1;
  end loop;
  if nxt - 1 <> d2 then raise exception 'The periods stop on %, and the contract on %.', to_char(nxt - 1, 'DD Mon YYYY'), to_char(d2, 'DD Mon YYYY'); end if;
  if exists (select 1 from service_periods q where q.contract_id = cid and q.date_from <> all (keep) and (q.closed_at is not null or exists (select 1 from service_bills b where b.period_id = q.id))) then raise exception 'A period that is closed or has an invoice cannot be taken out.'; end if;
  delete from service_periods q where q.contract_id = cid and q.date_from <> all (keep);
  return cid;
end $function$;
revoke all on function public.service_contract_set(uuid, uuid, jsonb) from public, anon;
grant execute on function public.service_contract_set(uuid, uuid, jsonb) to authenticated;

-- Signed: from its first day the person is paid against invoices, and no longer by payroll.
create or replace function public.service_contract_sign(p_id uuid, p_on date)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare c service_contracts; e hr_employees;
begin
  select * into c from service_contracts where id = p_id for update;
  if c.id is null or not may_pay(c.company_id) then raise exception 'Your role cannot put this contract in force.'; end if;
  if p_on is null then raise exception 'Give the day it was signed.'; end if;
  if c.signed_on is not null then raise exception 'This contract is already signed.'; end if;
  select * into e from hr_employees where id = c.employee_id for update;
  if e.worker_type = 'agency' then raise exception '% is sent by an agency.', e.name; end if;
  if exists (select 1 from hr_payslips s where s.employee_id = e.id and s.state in ('confirmed', 'paid') and s.date_to >= c.date_from) then
    raise exception 'A payslip of % is already posted for days after %. The contract would pay those days again.', e.name, to_char(c.date_from, 'DD Mon YYYY'); end if;
  update hr_contracts set state = 'expired' where employee_id = e.id and state = 'running' and date_start >= c.date_from;
  update hr_contracts set date_end = c.date_from - 1 where employee_id = e.id and state = 'running' and (date_end is null or date_end >= c.date_from);
  update service_contracts set signed_on = p_on, signed_by = lower(coalesce(auth.jwt() ->> 'email', '')), updated_at = now() where id = c.id;
  update hr_employees set worker_type = 'provider', employee_type = 'contractor', agency_id = null where id = e.id;
  update partners set is_vendor = true where id = c.partner_id and not coalesce(is_vendor, false);
end $function$;
revoke all on function public.service_contract_sign(uuid, date) from public, anon;
grant execute on function public.service_contract_sign(uuid, date) to authenticated;

-- Ended before its last day: the hours up to that day count, and the later periods fall away.
-- No day takes the end back.
create or replace function public.service_contract_end(p_id uuid, p_on date, p_note text)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare c service_contracts;
begin
  select * into c from service_contracts where id = p_id for update;
  if c.id is null or not may_pay(c.company_id) then raise exception 'Your role cannot end this contract.'; end if;
  if c.signed_on is null then raise exception 'This contract is not signed. Delete it instead.'; end if;
  if exists (select 1 from service_periods p where p.contract_id = c.id and p.closed_at is not null and (p.date_to >= coalesce(p_on, c.ended_on) and (p.kept ->> 'to')::date is distinct from p_on)) then raise exception 'A period that holds or follows this day is closed. Reopen it first.'; end if;
  if p_on is null then
    if exists (select 1 from service_contracts o where o.employee_id = c.employee_id and o.id <> c.id and o.date_from <= c.date_to and coalesce(o.ended_on, o.date_to) >= c.date_from) then raise exception 'Another contract of this person now covers the days after the end.'; end if;
    update service_contracts set ended_on = null, end_note = null, updated_at = now() where id = c.id; return;
  end if;
  if p_on < c.date_from or p_on >= c.date_to then raise exception 'Give a day from % to %.', to_char(c.date_from, 'DD Mon YYYY'), to_char(c.date_to - 1, 'DD Mon YYYY'); end if;
  if nullif(btrim(p_note), '') is null then raise exception 'Write why it ends.'; end if;
  if exists (select 1 from service_periods p join service_bills b on b.period_id = p.id where p.contract_id = c.id and p.date_from > p_on) then raise exception 'A period after this day already has an invoice.'; end if;
  update service_contracts set ended_on = p_on, end_note = btrim(p_note), updated_at = now() where id = c.id;
end $function$;
revoke all on function public.service_contract_end(uuid, date, text) from public, anon;
grant execute on function public.service_contract_end(uuid, date, text) to authenticated;

create or replace function public.service_contract_delete(p_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare c service_contracts;
begin
  select * into c from service_contracts where id = p_id for update;
  if c.id is null or not may_pay(c.company_id) then raise exception 'Your role cannot delete this contract.'; end if;
  if c.signed_on is not null then raise exception 'A signed contract is ended, not deleted.'; end if;
  delete from service_contracts where id = p_id;
end $function$;
revoke all on function public.service_contract_delete(uuid) from public, anon;
grant execute on function public.service_contract_delete(uuid) to authenticated;

create or replace function public.service_extra_set(p_period uuid, p_hours numeric, p_note text)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p service_periods;
begin
  select * into p from service_periods where id = p_period for update;
  if p.id is null or not may_pay(p.company_id) then raise exception 'Your role cannot approve extra hours.'; end if;
  if p.closed_at is not null then raise exception 'This period is closed. Reopen it first.'; end if;
  if coalesce(p_hours, 0) < 0 then raise exception 'Extra hours cannot be below 0.'; end if;
  if coalesce(p_hours, 0) > 0 and nullif(btrim(p_note), '') is null then raise exception 'Say where the approval is written, for example the email and its date.'; end if;
  update service_periods set extra_hours = coalesce(p_hours, 0), extra_note = case when coalesce(p_hours, 0) > 0 then btrim(p_note) end where id = p_period;
end $function$;
revoke all on function public.service_extra_set(uuid, numeric, text) from public, anon;
grant execute on function public.service_extra_set(uuid, numeric, text) to authenticated;

create or replace function public.service_period_close(p_period uuid, p_close boolean)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p service_periods; c service_contracts; f jsonb;
begin
  select * into p from service_periods where id = p_period;
  if p.id is null or not may_pay(p.company_id) then raise exception 'Your role cannot close a period.'; end if;
  select * into c from service_contracts where id = p.contract_id for update;
  if not p_close then
    if exists (select 1 from service_periods n where n.contract_id = c.id and n.date_from > p.date_from and n.closed_at is not null) then raise exception 'A later period is closed. Reopen that one first.'; end if;
    update service_periods set closed_at = null, closed_by = null, kept = null where id = p_period; return;
  end if;
  if p.closed_at is not null then return; end if;
  if c.signed_on is null then raise exception 'The contract is not signed yet.'; end if;
  if exists (select 1 from service_periods n where n.contract_id = c.id and n.date_from < p.date_from and n.closed_at is null) then raise exception 'Close the period before this one first.'; end if;
  select x into f from jsonb_array_elements(service_figures(c.id)) x where x ->> 'id' = p_period::text;
  if f ->> 'state' = 'dropped' then raise exception 'The contract ended before this period.'; end if;
  if f ->> 'state' <> 'over' then raise exception 'The period ends on %. Close it after that day.', to_char((f ->> 'last')::date, 'DD Mon YYYY'); end if;
  if c.measured and (f ->> 'open')::int > 0 then raise exception '% with only one punch: nobody can tell the hours. Correct them in Attendance first.', (f ->> 'open') || case when (f ->> 'open')::int = 1 then ' day' else ' days' end; end if;
  update service_periods set closed_at = now(), closed_by = lower(coalesce(auth.jwt() ->> 'email', '')), kept = jsonb_build_object('hours', f -> 'hours', 'earned', f -> 'earned', 'to', f -> 'last') where id = p_period;
end $function$;
revoke all on function public.service_period_close(uuid, boolean) from public, anon;
grant execute on function public.service_period_close(uuid, boolean) to authenticated;

-- The provider's invoice against what is earned so far, and a draft bill from it.
create or replace function public.service_period_bill(p_period uuid, p_no text, p_date date, p_amount numeric, p_note text, p_number text)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare p service_periods; c service_contracts; k companies; f jsonb; bid uuid; over numeric; amt numeric := round(p_amount, 2);
begin
  select * into p from service_periods where id = p_period;
  if p.id is null or not may_pay(p.company_id) then raise exception 'Your role cannot make this bill.'; end if;
  select * into c from service_contracts where id = p.contract_id for update;
  if c.signed_on is null then raise exception 'The contract is not signed yet, so nothing is paid from it.'; end if;
  if nullif(btrim(p_no), '') is null then raise exception 'Type the number of the invoice.'; end if;
  if amt is null or amt <= 0 then raise exception 'Type the amount of the invoice.'; end if;
  select x into f from jsonb_array_elements(service_figures(c.id)) x where x ->> 'id' = p_period::text;
  if f ->> 'state' in ('later', 'dropped') then raise exception 'This period % so there is nothing to pay in it.', case when f ->> 'state' = 'later' then 'has not started,' else 'fell away when the contract ended,' end; end if;
  if exists (select 1 from invoices i where i.company_id = c.company_id and i.move_type = 'in_invoice' and i.partner_id = c.partner_id and lower(btrim(i.ref)) = lower(btrim(p_no)) and i.state <> 'cancel') then raise exception 'A bill with this invoice number already exists for this provider.'; end if;
  over := round(amt - (f ->> 'balance')::numeric, 2);
  if over > 0 and nullif(btrim(p_note), '') is null then raise exception 'The invoice is % above what is earned so far. Write why it is accepted, or ask for a corrected one.', over; end if;
  select * into k from companies where id = c.company_id;
  insert into invoices(company_id, move_type, partner_id, number, ref, invoice_date, due_date, currency_code, state, project_id, amount_untaxed, amount_tax, amount_total, amount_residual, created_by)
  values (c.company_id, 'in_invoice', c.partner_id, p_number, btrim(p_no), coalesce(p_date, current_date), coalesce(p_date, current_date) + c.due_days, k.currency_code, 'draft', c.project_id, amt, 0, amt, amt, auth.uid()) returning id into bid;
  insert into invoice_lines(company_id, invoice_id, sequence, name, quantity, unit_price, price_subtotal, account_id)
  values (c.company_id, bid, 10, left(c.title || ', on account, period ' || to_char(p.date_from, 'DD Mon YYYY') || ' to ' || to_char((f ->> 'last')::date, 'DD Mon YYYY'), 250), 1, amt, amt, c.account_id);
  insert into service_bills(bill_id, period_id, company_id, note) values (bid, p.id, c.company_id, nullif(btrim(p_note), ''));
  return bid;
end $function$;
revoke all on function public.service_period_bill(uuid, text, date, numeric, text, text) from public, anon;
grant execute on function public.service_period_bill(uuid, text, date, numeric, text, text) to authenticated;

-- @chunk
-- Nobody is on payroll and on a signed service contract for the same days.
create or replace function public.guard_provider_pay()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.state = 'running' and exists (select 1 from service_contracts c where c.employee_id = new.employee_id and c.signed_on is not null
       and c.date_from <= coalesce(new.date_end, 'infinity'::date) and coalesce(c.ended_on, c.date_to) >= coalesce(new.date_start, '-infinity'::date)) then
    raise exception 'This person has a signed service contract over these days and is paid against invoices. End that contract first (Employees, Outsourcing).';
  end if;
  return new;
end $function$;
drop trigger if exists trg_guard_provider_pay on public.hr_contracts;
create trigger trg_guard_provider_pay before insert or update of state, date_start, date_end, employee_id on public.hr_contracts for each row execute function public.guard_provider_pay();

create or replace function public.guard_provider_type()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if old.worker_type = 'provider' and new.worker_type <> 'provider' and exists (select 1 from service_contracts c where c.employee_id = new.id and c.signed_on is not null and coalesce(c.ended_on, c.date_to) >= current_date) then
    raise exception '% has a signed service contract. End it first (Employees, Outsourcing).', new.name;
  end if;
  if new.worker_type = 'provider' and old.worker_type <> 'provider' and exists (select 1 from hr_contracts k where k.employee_id = new.id and k.state = 'running' and (k.date_end is null or k.date_end >= current_date))
     and not exists (select 1 from service_contracts c where c.employee_id = new.id and c.signed_on is not null) then
    raise exception '% has pay terms here. Prepare the service contract in Outsourcing: signing it ends the pay on the right day.', new.name;
  end if;
  return new;
end $function$;
drop trigger if exists trg_guard_provider_type on public.hr_employees;
create trigger trg_guard_provider_type before update of worker_type on public.hr_employees for each row execute function public.guard_provider_type();

create or replace function public.guard_time_day_posted()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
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
  if exists (select 1 from public.service_contracts c join public.service_periods p on p.contract_id = c.id where c.employee_id = d.employee_id and c.company_id = d.company_id
        and p.closed_at is not null and d.work_date between p.date_from and (p.kept ->> 'to')::date) then
    raise exception 'The period of the service contract that holds % is closed. Reopen it in Outsourcing first.', to_char(d.work_date, 'DD Mon YYYY');
  end if;
  return d;
end $function$;

-- no salary advance to somebody who sends invoices
do $$ declare d text; begin
  d := pg_get_functiondef('public.staff_advance(uuid,numeric,date,uuid,text)'::regprocedure);
  if d not like '%service contract%' then
    d := replace(d, '  if not (coalesce(amt, 0) > 0) then raise', '  if e.worker_type = ''provider'' then raise exception ''% is on a service contract. Money is paid against an invoice, in Outsourcing.'', e.name; end if;' || chr(10) || '  if not (coalesce(amt, 0) > 0) then raise');
    if d not like '%service contract%' then raise exception 'staff_advance changed: look at it again'; end if;
    execute d;
  end if;
end $$;

-- @chunk
-- What a provider is paid is somebody's pay. The contacts under a service contract, in the
-- companies where the signed-in person cannot see salaries:
create or replace function public.my_closed_provider_ids()
returns setof uuid language sql stable security definer set search_path to 'public' as $function$
  select c.partner_id from service_contracts c
   where auth.uid() is not null and c.company_id in (select x.id from my_company_ids() as x(id) where not can_see(x.id, 'salaries'))
$function$;
revoke all on function public.my_closed_provider_ids() from public, anon;
grant execute on function public.my_closed_provider_ids() to authenticated;

drop policy if exists rg_provider on public.invoices;
create policy rg_provider on public.invoices as restrictive for all to authenticated
  using (move_type not like 'in\_%' or partner_id is null or not (partner_id in (select public.my_closed_provider_ids())))
  with check (move_type not like 'in\_%' or partner_id is null or not (partner_id in (select public.my_closed_provider_ids())));
drop policy if exists rg_provider on public.payments;
create policy rg_provider on public.payments as restrictive for all to authenticated
  using (partner_id is null or not (partner_id in (select public.my_closed_provider_ids())))
  with check (partner_id is null or not (partner_id in (select public.my_closed_provider_ids())));
drop policy if exists rg_provider on public.cheques;
create policy rg_provider on public.cheques as restrictive for all to authenticated
  using (partner_id is null or not (partner_id in (select public.my_closed_provider_ids())))
  with check (partner_id is null or not (partner_id in (select public.my_closed_provider_ids())));

create or replace function public.invoice_line_apps_ok(p_invoice uuid, p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select public.can_view_app(p_company,
    case when i.move_type like 'in\_%' then '{accounting,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[]
         when i.move_type like 'out\_%' then '{accounting,sales,counter,plot,events,appoint,service,projects,site,insights}'::text[]
         else '{accounting,sales,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[] end)
    and (i.move_type not like 'in\_%' or public.can_see(p_company, 'supplier_prices'))
    and (i.move_type not like 'in\_%' or i.partner_id is null or i.partner_id not in (select public.my_closed_provider_ids()))
  from public.invoices i where i.id = p_invoice
$function$;

create or replace function public.media_price_closed(p_entity text, p_id uuid, p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select case
    when p_entity in ('purchase_order','rfq','shipment','stock_picking','subcontract','transfer','payment','journal_entry')
      then (p_company is not null and not public.can_see(p_company, 'supplier_prices'))
           or (p_entity = 'payment' and exists (select 1 from public.payments y where y.id = p_id and y.partner_id in (select public.my_closed_provider_ids())))
    when p_entity = 'invoice'
      then (p_company is not null and not public.can_see(p_company, 'supplier_prices')
           and not exists (select 1 from public.invoices i where i.id = p_id and i.move_type like 'out\_%'))
           or exists (select 1 from public.invoices i where i.id = p_id and i.move_type like 'in\_%' and i.partner_id in (select public.my_closed_provider_ids()))
    else false end
$function$;

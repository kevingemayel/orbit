-- The pay run, from closed attendance to money paid, with the ledger behind each step.
--   1. Attendance of a period can be closed on its run: people stop changing the days, and the
--      drafts stop following the clock, so what is reviewed is what is paid.
--   2. An advance is recorded once, in the books and on the person, and comes off the next
--      payslip by itself. What is more than the pay is carried to the month after.
--   3. Posting says what each person is owed (their own auxiliary), clears the advances, and
--      splits the cost over the projects the days were worked on.
--   4. Paying the run is one entry, one line per person, and marks the payslips paid.
-- Safe to run again.

-- @chunk
alter table public.companies add column if not exists staff_advance_account_id uuid references public.accounts(id);
comment on column public.companies.staff_advance_account_id is 'Where money given to staff before payday waits until a payslip takes it off.';
update public.companies c set staff_advance_account_id = a.id
  from public.accounts a
 where a.company_id = c.id and a.is_active and c.staff_advance_account_id is null and c.salary_payable_account_id is not null
   and a.id = (select x.id from public.accounts x where x.company_id = c.id and x.is_active
                and ((x.code = '4281' and x.name ~* 'advance') or (x.code = '4080' and x.name ~* 'employee advance'))
              order by (x.code = '4281') desc limit 1);

alter table public.hr_payslip_runs add column if not exists attendance_closed_at timestamptz, add column if not exists attendance_closed_by text;
-- people the preparer said are not paid in this period, by employee id
alter table public.hr_payslip_runs add column if not exists answers jsonb not null default '{}'::jsonb;

create table if not exists public.staff_payments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.hr_employees(id) on delete restrict,
  kind text not null check (kind in ('advance', 'carried', 'salary')),
  paid_on date not null default current_date,
  amount numeric(18,4) not null check (amount > 0),
  account_id uuid references public.accounts(id),
  entry_id uuid references public.journal_entries(id),
  payslip_id uuid references public.hr_payslips(id) on delete set null,
  cash_movement_id uuid references public.cash_movements(id) on delete cascade,
  note text,
  voided_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
comment on table public.staff_payments is 'Money given to a person: an advance, what an advance left over, or a salary payment. Written by staff_advance, pay_run_paid and the Counter, never by hand.';
create index if not exists staff_payments_person on public.staff_payments(employee_id, paid_on);
create index if not exists staff_payments_slip on public.staff_payments(payslip_id);
create unique index if not exists staff_payments_cash on public.staff_payments(cash_movement_id) where cash_movement_id is not null;
alter table public.staff_payments enable row level security;
drop policy if exists staff_payments_r on public.staff_payments;
create policy staff_payments_r on public.staff_payments for select to authenticated
  using (company_id in (select my_company_ids()) and (can_see(company_id, 'salaries') or employee_id = my_employee_id(company_id)));
revoke insert, update, delete, truncate on public.staff_payments from anon, authenticated;
revoke all on public.staff_payments from anon;
grant select on public.staff_payments to authenticated;

create table if not exists public.hr_payslip_projects (
  payslip_id uuid not null references public.hr_payslips(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  days numeric(8,2) not null,
  amount numeric(18,4) not null,
  primary key (payslip_id, project_id)
);
comment on table public.hr_payslip_projects is 'What a posted payslip cost each project, by the days worked there. Written by payslip_post.';
create index if not exists hr_payslip_projects_project on public.hr_payslip_projects(project_id);
alter table public.hr_payslip_projects enable row level security;
drop policy if exists hr_payslip_projects_r on public.hr_payslip_projects;
create policy hr_payslip_projects_r on public.hr_payslip_projects for select to authenticated
  using (company_id in (select my_company_ids()) and can_see(company_id, 'salaries'));
revoke insert, update, delete, truncate on public.hr_payslip_projects from anon, authenticated;
revoke all on public.hr_payslip_projects from anon;
grant select on public.hr_payslip_projects to authenticated;

-- @chunk
create or replace function public.may_pay(p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select auth.uid() is null or (p_company in (select my_company_ids()) and can_write_company(p_company)
     and can_write_app(p_company, '{accounting,employees}'::text[]) and can_see(p_company, 'salaries'))
$function$;
revoke all on function public.may_pay(uuid) from public, anon;
grant execute on function public.may_pay(uuid) to authenticated;

-- The person as a party in the ledger. Made the first time money is owed or given.
create or replace function public.employee_partner(p_employee uuid)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare e hr_employees; pid uuid; org uuid;
begin
  select * into e from hr_employees where id = p_employee for update;
  if e.id is null then raise exception 'This person no longer exists.'; end if;
  if e.partner_id is not null then return e.partner_id; end if;
  select org_id into org from companies where id = e.company_id;
  -- someone the accountant already keeps under Salaries payable is that contact, not a second one
  select x.partner_id into pid from partner_account_aux x join partners p on p.id = x.partner_id join companies c on c.id = e.company_id
   where x.account_id in (c.salary_payable_account_id, c.staff_advance_account_id) and person_key(p.name) = person_key(e.name) and person_key(e.name) <> ''
     and not exists (select 1 from hr_employees o where o.partner_id = x.partner_id) order by x.created_at limit 1;
  if pid is null then
    insert into partners(org_id, company_id, name, is_customer, is_vendor) values (org, e.company_id, e.name, false, false) returning id into pid;
  end if;
  update hr_employees set partner_id = pid where id = e.id;
  return pid;
end $function$;
revoke all on function public.employee_partner(uuid) from public, anon, authenticated;

-- Advances not yet on a payslip go on the draft that covers them: the latest one that ends
-- on or after the day they were given.
create or replace function public.advances_attach(p_company uuid, p_employee uuid default null)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare p record; sid uuid; n int := 0;
begin
  for p in select * from staff_payments where company_id = p_company and kind in ('advance', 'carried') and payslip_id is null and voided_at is null
             and (p_employee is null or employee_id = p_employee) order by paid_on for update loop
    select s.id into sid from hr_payslips s where s.employee_id = p.employee_id and s.company_id = p_company and coalesce(s.state, 'draft') = 'draft' and s.date_to >= p.paid_on
     order by s.date_to, s.net desc, s.id limit 1;
    if sid is null then continue; end if;
    update staff_payments set payslip_id = sid where id = p.id;
    update hr_payslips set advance = coalesce(advance, 0) + p.amount where id = sid;
    n := n + 1;
  end loop;
  return n;
end $function$;
revoke all on function public.advances_attach(uuid, uuid) from public, anon, authenticated;

create or replace function public.pay_run_advances(p_run uuid)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare c uuid;
begin
  select company_id into c from hr_payslip_runs where id = p_run;
  if c is null or not may_pay(c) then raise exception 'Your role cannot prepare pay.'; end if;
  return advances_attach(c);
end $function$;
revoke all on function public.pay_run_advances(uuid) from public, anon;
grant execute on function public.pay_run_advances(uuid) to authenticated;

-- The accounts money can leave from here: cash and bank, except a till kept in the Counter,
-- whose balance only the Counter keeps right.
create or replace function public.pay_accounts(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if not may_pay(p_company) then raise exception 'Your role cannot pay staff.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'main', exists (select 1 from journals j where j.company_id = p_company and j.type in ('bank', 'cash') and j.default_account_id = a.id)) order by a.code)
    from accounts a where a.company_id = p_company and a.is_active and a.type_code = 'asset_cash'
     and not exists (select 1 from accounts k where k.parent_account_id = a.id and k.is_active)
     and not exists (select 1 from cash_accounts w where w.gl_account_id = a.id and w.is_active is not false)), '[]'::jsonb);
end $function$;
revoke all on function public.pay_accounts(uuid) from public, anon;
grant execute on function public.pay_accounts(uuid) to authenticated;

create or replace function public.pay_account_journal(p_company uuid, p_account uuid)
returns uuid language plpgsql stable security definer set search_path to 'public' as $function$
declare j uuid;
begin
  if not exists (select 1 from accounts a where a.id = p_account and a.company_id = p_company and a.is_active and a.type_code = 'asset_cash') then
    raise exception 'Choose the bank or cash account the money left from.'; end if;
  if exists (select 1 from cash_accounts w where w.gl_account_id = p_account and w.is_active is not false) then
    raise exception 'That till is kept in the Counter. Pay from the Counter, so its balance stays right.'; end if;
  select id into j from journals where company_id = p_company and type in ('bank', 'cash') order by (default_account_id = p_account) desc nulls last, (code = 'BNK') desc limit 1;
  if j is null then raise exception 'This company has no bank or cash journal.'; end if;
  return j;
end $function$;
revoke all on function public.pay_account_journal(uuid, uuid) from public, anon, authenticated;

-- @chunk
create or replace function public.staff_advance(p_employee uuid, p_amount numeric, p_date date, p_account uuid, p_note text default null)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare e hr_employees; c companies; adv uuid; pid uuid; eid uuid; v uuid; amt numeric := round(p_amount, 2);
begin
  select * into e from hr_employees where id = p_employee;
  if e.id is null or not may_pay(e.company_id) then raise exception 'Your role cannot pay staff.'; end if;
  if e.worker_type = 'agency' then raise exception 'The agency pays this person. Give the money to the agency, not to the worker.'; end if;
  if not (coalesce(amt, 0) > 0) then raise exception 'The advance must be above 0.'; end if;
  if p_date is null or p_date > current_date + 1 then raise exception 'Give the day the money was handed over.'; end if;
  select * into c from companies where id = e.company_id;
  select a.id into adv from accounts a where a.id = coalesce(c.staff_advance_account_id, c.salary_payable_account_id) and a.is_active;
  if adv is null then raise exception 'Settings, Companies has no account for staff advances. Choose it under Accounting accounts.'; end if;
  pid := employee_partner(e.id);
  insert into journal_entries(company_id, journal_id, date, ref, narration, currency_code, state, source_type, source_id)
  values (c.id, pay_account_journal(c.id, p_account), p_date, 'Advance', left('Salary advance ' || e.name || coalesce(', ' || nullif(btrim(p_note), ''), ''), 250), c.currency_code, 'draft', 'staff_payment', e.id::text) returning id into eid;
  insert into journal_lines(entry_id, company_id, account_id, partner_id, label, debit, credit) values
    (eid, c.id, adv, pid, 'Salary advance', amt, 0), (eid, c.id, p_account, null, 'Salary advance ' || e.name, 0, amt);
  perform post_entry(eid);
  insert into staff_payments(company_id, employee_id, kind, paid_on, amount, account_id, entry_id, note) values (c.id, e.id, 'advance', p_date, amt, p_account, eid, nullif(btrim(p_note), '')) returning id into v;
  perform advances_attach(c.id, e.id);
  return v;
end $function$;
revoke all on function public.staff_advance(uuid, numeric, date, uuid, text) from public, anon;
grant execute on function public.staff_advance(uuid, numeric, date, uuid, text) to authenticated;

-- Take an advance back out while its payslip is still a draft: a reversing entry, never a deletion.
create or replace function public.staff_advance_void(p_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p staff_payments; je journal_entries; eid uuid;
begin
  select * into p from staff_payments where id = p_id for update;
  if p.id is null or not may_pay(p.company_id) then raise exception 'Your role cannot change this advance.'; end if;
  if p.voided_at is not null then raise exception 'This advance is already cancelled.'; end if;
  if p.kind <> 'advance' then raise exception 'Only an advance can be cancelled here.'; end if;
  if p.cash_movement_id is not null then raise exception 'This advance was paid in the Counter. Void it there.'; end if;
  if exists (select 1 from hr_payslips s where s.id = p.payslip_id and s.state in ('confirmed', 'paid')) then raise exception 'This advance was taken off a payslip that is already posted.'; end if;
  select * into je from journal_entries where id = p.entry_id;
  insert into journal_entries(company_id, journal_id, date, ref, narration, currency_code, state, source_type, source_id)
  values (je.company_id, je.journal_id, current_date, 'Advance', left('Cancelled: ' || je.narration, 250), je.currency_code, 'draft', 'staff_payment', p.employee_id::text) returning id into eid;
  insert into journal_lines(entry_id, company_id, account_id, partner_id, label, debit, credit)
  select eid, company_id, account_id, partner_id, 'Cancelled: ' || coalesce(label, ''), credit, debit from journal_lines where entry_id = je.id;
  perform post_entry(eid);
  update staff_payments set voided_at = now(), payslip_id = null where id = p.id;
  update hr_payslips set advance = greatest(0, coalesce(advance, 0) - p.amount) where id = p.payslip_id and coalesce(state, 'draft') = 'draft';
end $function$;
revoke all on function public.staff_advance_void(uuid) from public, anon;
grant execute on function public.staff_advance_void(uuid) to authenticated;

-- An advance handed over at the Counter is an advance like any other.
create or replace function public.counter_advance() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare p staff_payments; ok boolean; cc text;
begin
  select currency_code into cc from companies where id = new.company_id;
  ok := new.kind = 'advance' and new.party_type = 'employee' and new.party_id is not null and new.status = 'posted' and new.voided_at is null and new.void_of is null and new.direction = 'out'
        and coalesce(new.currency_code, cc) = cc and exists (select 1 from hr_employees where id = new.party_id and company_id = new.company_id);
  select * into p from staff_payments where cash_movement_id = new.id for update;
  if p.id is not null and (not ok or p.amount <> new.amount or p.employee_id <> new.party_id) then
    if exists (select 1 from hr_payslips s where s.id = p.payslip_id and s.state in ('confirmed', 'paid')) then raise exception 'This advance was taken off a payslip that is already posted, so it cannot change.'; end if;
    update hr_payslips set advance = greatest(0, coalesce(advance, 0) - p.amount) where id = p.payslip_id;
    delete from staff_payments where id = p.id; p.id := null;
  end if;
  if ok and p.id is null then
    insert into staff_payments(company_id, employee_id, kind, paid_on, amount, cash_movement_id, note) values (new.company_id, new.party_id, 'advance', new.move_date, new.amount, new.id, new.memo);
    perform advances_attach(new.company_id, new.party_id);
  end if;
  return new;
end $function$;
revoke all on function public.counter_advance() from public, anon, authenticated;
drop trigger if exists trg_counter_advance on public.cash_movements;
create trigger trg_counter_advance after insert or update on public.cash_movements for each row
  when (new.kind = 'advance') execute function public.counter_advance();

-- @chunk
-- What is on a posted payslip is in the books, so nobody types over it.
create or replace function public.guard_payslip_money() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
begin
  if auth.uid() is not null and old.state in ('confirmed', 'paid') and coalesce(current_setting('orbit.pay', true), '') <> 'on'
     and (new.net, new.gross, new.total_deductions, new.employee_id) is distinct from (old.net, old.gross, old.total_deductions, old.employee_id)
        then raise exception 'This payslip is posted, so its pay can no longer change. Put the difference on the next payslip.'; end if;
  if auth.uid() is not null and old.state in ('confirmed', 'paid') and coalesce(current_setting('orbit.pay', true), '') <> 'on'
     and (coalesce(new.advance, 0), coalesce(new.paid, 0)) is distinct from (coalesce(old.advance, 0), coalesce(old.paid, 0))
        then raise exception 'This payslip is posted. Record the money you hand over with Pay, so the books follow.'; end if;
  return new;
end $function$;
revoke all on function public.guard_payslip_money() from public, anon, authenticated;
drop trigger if exists trg_guard_payslip_money on public.hr_payslips;
create trigger trg_guard_payslip_money before update on public.hr_payslips for each row execute function public.guard_payslip_money();

-- A payslip that goes (the run is worked out again) lets its advances go back to waiting.
-- The foreign key does that; the new draft picks them up in pay_run_advances.

create or replace function public.payslip_post(p_slip uuid)
returns uuid language plpgsql security definer set search_path to 'public' as $fn$
declare s hr_payslips; c companies; e hr_employees; pid uuid; jr uuid; eid uuid; exp uuid; pay uuid; ded_acc uuid; adv uuid;
  gross numeric; ded numeric; net numeric; employer numeric; given numeric; clear numeric; total_days numeric; left_over numeric; r record;
begin
  select * into s from hr_payslips where id = p_slip for update;
  if s.id is null then raise exception 'This payslip no longer exists.'; end if;
  if not may_pay(s.company_id) then raise exception 'Your role cannot post payslips.'; end if;
  if coalesce(s.state, 'draft') <> 'draft' then raise exception 'This payslip is already posted.'; end if;
  select * into e from hr_employees where id = s.employee_id;
  if e.worker_type = 'agency' then raise exception '% is paid by an agency, so there is no payslip to post.', e.name; end if;
  gross := round(coalesce(s.gross, 0), 2); ded := round(coalesce(s.total_deductions, 0), 2); net := round(coalesce(s.net, 0), 2);
  if net < 0 then raise exception 'The payslip of % comes to less than zero. Check its days and deductions.', e.name; end if;
  given := round(coalesce(s.advance, 0) + coalesce(s.paid, 0), 2); clear := least(given, net);
  select coalesce(round(sum(amount), 2), 0) into employer from hr_payslip_lines where payslip_id = s.id and category = 'employer_cost';
  select * into c from companies where id = s.company_id;
  if coalesce(s.currency_code, c.currency_code) <> c.currency_code then
    raise exception 'This payslip is in %, and the company keeps its books in %.', s.currency_code, c.currency_code;
  end if;
  perform set_config('orbit.pay', 'on', true);

  if not (gross = 0 and ded = 0 and net = 0 and employer = 0) then
    select a.id into pay from accounts a where a.id = c.salary_payable_account_id and a.is_active;
    if pay is null then raise exception 'Settings, Companies has no salaries payable account set, or that account is archived. Choose it under Accounting accounts, then post again.'; end if;
    select a.id into adv from accounts a where a.id = c.staff_advance_account_id and a.is_active;
    select a.id into exp from accounts a where a.id = c.salary_expense_account_id and a.is_active;
    if exp is null then
      select a.id into exp from accounts a where a.company_id = c.id and a.is_active and a.type_code like 'expense%'
         and (a.name ~* 'salar|payroll|personnel|wage|staff' or a.code = '6000')
       order by (a.name ~* 'salar|payroll|personnel|wage|staff') desc, a.code limit 1;
    end if;
    if exp is null then raise exception 'Settings, Companies has no salary expense account set. Choose it under Accounting accounts, then post again.'; end if;
    if ded <> 0 or employer <> 0 then
      select a.id into ded_acc from accounts a where a.id = c.payroll_deductions_account_id and a.is_active;
      if ded_acc is null then raise exception 'This payslip keeps money back, but Settings, Companies has no payroll deductions account set, or that account is archived. Choose it under Accounting accounts, then post again.'; end if;
    end if;
    select id into jr from journals where company_id = c.id and code = 'MISC' limit 1;
    if jr is null then raise exception 'There is no MISC journal to post to.'; end if;
    pid := employee_partner(e.id);

    insert into journal_entries(company_id, journal_id, date, ref, narration, currency_code, state, source_type, source_id)
    values (c.id, jr, coalesce(s.date_to, current_date), 'Payslip', left('Salary ' || coalesce(e.name, '') || ' ' || coalesce(s.date_from::text, '') || ' to ' || coalesce(s.date_to::text, ''), 250), c.currency_code, 'draft', 'payslip', s.id::text)
    returning id into eid;
    insert into journal_lines(entry_id, company_id, account_id, partner_id, label, debit, credit)
    select eid, c.id, x.acc, x.pid, x.label, x.d, x.c from (values
      (1, exp, null::uuid, 'Gross salary', gross, 0::numeric),
      (2, ded_acc, null, 'Payroll deductions', 0, ded),
      (3, pay, pid, 'Net salary payable', 0, net),
      (4, exp, null, 'Employer costs', employer, 0),
      (5, ded_acc, null, 'Employer cost provision', 0, employer),
      (6, pay, pid, 'Advance taken off', case when adv is null or adv = pay then 0 else clear end, 0),
      (7, adv, pid, 'Advance taken off', 0, case when adv is null or adv = pay then 0 else clear end)) as x(o, acc, pid, label, d, c)
     where x.d <> 0 or x.c <> 0 order by x.o;
  end if;

  -- what the days cost each project
  delete from hr_payslip_projects where payslip_id = s.id;
  select count(*) into total_days from hr_time_days d where d.employee_id = s.employee_id and d.company_id = s.company_id and d.work_date between s.date_from and s.date_to
     and d.kind not in ('absent', 'leave', 'holiday') and (d.time_in is not null or d.time_out is not null or d.kind <> 'work');
  if total_days > 0 and gross + employer > 0 then
    insert into hr_payslip_projects(payslip_id, company_id, project_id, days, amount)
    select s.id, s.company_id, d.project_id, count(*), round((gross + employer) * count(*) / total_days, 2)
      from hr_time_days d join hr_contracts k on k.id = s.contract_id
     where d.employee_id = s.employee_id and d.company_id = s.company_id and d.work_date between s.date_from and s.date_to and d.project_id is not null
       and (k.date_start is null or d.work_date >= k.date_start) and (k.date_end is null or d.work_date <= k.date_end)
       and d.kind not in ('absent', 'leave', 'holiday') and (d.time_in is not null or d.time_out is not null or d.kind <> 'work')
     group by d.project_id;
  end if;

  -- the rule that a second person approves payroll is checked here (guard_payroll_people)
  left_over := given - clear;
  update hr_payslips set state = 'confirmed', journal_entry_id = eid where id = s.id;
  if eid is not null then perform post_entry(eid); end if;
  -- more was given than earned: the rest comes off the next one
  if left_over > 0.004 then
    update hr_payslips set advance = greatest(0, clear - coalesce(paid, 0)), paid = least(coalesce(paid, 0), clear) where id = s.id;
    insert into staff_payments(company_id, employee_id, kind, paid_on, amount, note) values (s.company_id, s.employee_id, 'carried', s.date_to + 1, left_over, 'Left over from the pay to ' || to_char(s.date_to, 'DD Mon YYYY'));
  end if;
  if net - clear < 0.005 then update hr_payslips set state = 'paid' where id = s.id; end if;   -- nothing left to hand over
  perform set_config('orbit.pay', '', true);
  return eid;
end $fn$;
revoke all on function public.payslip_post(uuid) from public, anon;
grant execute on function public.payslip_post(uuid) to authenticated;

-- The whole run, or none of it.
create or replace function public.pay_run_post(p_run uuid)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare r hr_payslip_runs; s record; n int := 0;
begin
  select * into r from hr_payslip_runs where id = p_run for update;
  if r.id is null or not may_pay(r.company_id) then raise exception 'Your role cannot post payroll.'; end if;
  if r.attendance_closed_at is null and exists (select 1 from hr_payslips where run_id = p_run and pay_by = 'time') then raise exception 'Close the attendance of this period first, so the pay cannot change under your hands.'; end if;
  for s in select id from hr_payslips where run_id = p_run and coalesce(state, 'draft') = 'draft' order by created_at, id loop
    perform payslip_post(s.id); n := n + 1;
  end loop;
  if n = 0 then raise exception 'There is no draft payslip to post in this run.'; end if;
  update hr_payslip_runs set state = 'done' where id = p_run;
  return n;
end $function$;
revoke all on function public.pay_run_post(uuid) from public, anon;
grant execute on function public.pay_run_post(uuid) to authenticated;

-- Money handed over for posted payslips. p_rows: [{id: payslip, amount}]; one entry, a line each.
create or replace function public.pay_run_paid(p_company uuid, p_date date, p_account uuid, p_rows jsonb, p_note text default null)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare c companies; pay uuid; jr uuid; eid uuid; r jsonb; s hr_payslips; who text; due numeric; amt numeric; tot numeric := 0; n int := 0;
begin
  if not may_pay(p_company) then raise exception 'Your role cannot pay staff.'; end if;
  if p_date is null or p_date > current_date + 1 then raise exception 'Give the day the money was handed over.'; end if;
  select * into c from companies where id = p_company;
  select a.id into pay from accounts a where a.id = c.salary_payable_account_id and a.is_active;
  if pay is null then raise exception 'Settings, Companies has no salaries payable account set.'; end if;
  jr := pay_account_journal(p_company, p_account);
  perform set_config('orbit.pay', 'on', true);
  insert into journal_entries(company_id, journal_id, date, ref, narration, currency_code, state, source_type, source_id)
  values (p_company, jr, p_date, 'Salaries', left(coalesce(nullif(btrim(p_note), ''), 'Salaries paid'), 250), c.currency_code, 'draft', 'staff_payment', p_company::text) returning id into eid;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    select * into s from hr_payslips where id = (r->>'id')::uuid and company_id = p_company for update;
    if s.id is null then raise exception 'A payslip in this list no longer exists. Open the run again.'; end if;
    select name into who from hr_employees where id = s.employee_id;
    if s.state <> 'confirmed' then raise exception 'The payslip of % is %.', who, case s.state when 'paid' then 'already paid' else 'not posted yet' end; end if;
    due := round(coalesce(s.net, 0) - coalesce(s.advance, 0) - coalesce(s.paid, 0), 2); amt := round((r->>'amount')::numeric, 2);
    if not (coalesce(amt, 0) > 0) then raise exception 'Give the amount paid to %.', who; end if;
    if amt > due + 0.004 then raise exception '% is owed %, not %.', who, due, amt; end if;
    insert into journal_lines(entry_id, company_id, account_id, partner_id, label, debit, credit) values (eid, p_company, pay, employee_partner(s.employee_id), 'Salary paid ' || who, amt, 0);
    insert into staff_payments(company_id, employee_id, kind, paid_on, amount, account_id, entry_id, payslip_id, note) values (p_company, s.employee_id, 'salary', p_date, amt, p_account, eid, s.id, nullif(btrim(p_note), ''));
    update hr_payslips set paid = coalesce(paid, 0) + amt, state = case when due - amt < 0.005 then 'paid' else state end where id = s.id;
    tot := tot + amt; n := n + 1;
  end loop;
  if n = 0 then raise exception 'Choose who was paid.'; end if;
  insert into journal_lines(entry_id, company_id, account_id, label, debit, credit) values (eid, p_company, p_account, 'Salaries paid, ' || n || case when n = 1 then ' person' else ' people' end, 0, tot);
  perform post_entry(eid);
  perform set_config('orbit.pay', '', true);
  return eid;
end $function$;
revoke all on function public.pay_run_paid(uuid, date, uuid, jsonb, text) from public, anon;
grant execute on function public.pay_run_paid(uuid, date, uuid, jsonb, text) to authenticated;

-- @chunk
create or replace function public.pay_run_attendance(p_run uuid, p_close boolean)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare r hr_payslip_runs;
begin
  select * into r from hr_payslip_runs where id = p_run for update;
  if r.id is null or not may_pay(r.company_id) then raise exception 'Your role cannot prepare pay.'; end if;
  if p_close and r.date_to > current_date then raise exception 'This period ends on %. Close its attendance after that day.', to_char(r.date_to, 'DD Mon YYYY'); end if;
  if not p_close and exists (select 1 from hr_payslips where run_id = p_run and state in ('confirmed', 'paid')) then raise exception 'Payslips of this run are posted, so its attendance stays closed.'; end if;
  update hr_payslip_runs set attendance_closed_at = case when p_close then now() end, attendance_closed_by = case when p_close then lower(coalesce(auth.jwt() ->> 'email', '')) end where id = p_run;
end $function$;
revoke all on function public.pay_run_attendance(uuid, boolean) from public, anon;
grant execute on function public.pay_run_attendance(uuid, boolean) to authenticated;

create or replace function public.guard_time_day_posted()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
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
  return d;
end $function$;

-- Labour from payslips, per project and never per person, for whoever may see a project's costs.
create or replace function public.project_payroll_cost(p_company uuid, p_project uuid default null)
returns table(project_id uuid, amount numeric) language sql stable security definer set search_path to 'public' as $function$
  select x.project_id, sum(x.amount) from hr_payslip_projects x join hr_payslips s on s.id = x.payslip_id
   where x.company_id = p_company and s.state in ('confirmed', 'paid') and (p_project is null or x.project_id = p_project)
     and p_company in (select my_company_ids()) and p_company not in (select my_cost_closed_ids()) and can_see(p_company, 'costs')
   group by 1
$function$;
revoke all on function public.project_payroll_cost(uuid, uuid) from public, anon;
grant execute on function public.project_payroll_cost(uuid, uuid) to authenticated;

-- @chunk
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
  )
  select z.project_id, z.kind, z.cost_code_id, z.cur, round(sum(z.amt), 2) from z
   group by 1, 2, 3, 4 having abs(sum(z.amt)) >= 0.05
$function$;
notify pgrst, 'reload schema';

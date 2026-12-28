-- 325: a payslip reaches the ledger in one step, or not at all.
--
-- The app wrote the journal entry, posted it, and only then marked the payslip confirmed,
-- without reading the answer. When the rule that payroll is approved by a second person
-- (guard_payroll_people) refused that last step, the salary was in the ledger and the
-- payslip was still a draft: posting again put the same salary in twice.
--
--   1. payslip_post(payslip) does all of it in one transaction. A refusal anywhere leaves
--      nothing behind, and a payslip that is no longer a draft is refused.
--   2. post_entry refuses a payslip's entry that its payslip does not point to, so a copy of
--      Orbit still open from before this change cannot do it the old way.
--   3. The amount owed names the person, so an account kept per person can say what each
--      one is owed.
-- Safe to run again.

-- @chunk
create or replace function public.payslip_post(p_slip uuid)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare s public.hr_payslips; c public.companies; who text; pid uuid; jr uuid; eid uuid; exp uuid; pay uuid; ded_acc uuid;
  gross numeric; ded numeric; net numeric; employer numeric;
begin
  select * into s from hr_payslips where id = p_slip for update;
  if s.id is null then raise exception 'This payslip no longer exists.'; end if;
  if auth.uid() is not null and not (can_write_company(s.company_id) and can_write_app(s.company_id, '{accounting,employees}'::text[]) and can_see(s.company_id, 'salaries')) then
    raise exception 'Your role cannot post payslips.';
  end if;
  if coalesce(s.state, 'draft') <> 'draft' then raise exception 'This payslip is already posted.'; end if;
  gross := round(coalesce(s.gross, 0), 2); ded := round(coalesce(s.total_deductions, 0), 2); net := round(coalesce(s.net, 0), 2);
  if net < 0 then raise exception 'This payslip comes to less than zero. Check its days and deductions.'; end if;
  select coalesce(round(sum(amount), 2), 0) into employer from hr_payslip_lines where payslip_id = s.id and category = 'employer_cost';
  select * into c from companies where id = s.company_id;
  if coalesce(s.currency_code, c.currency_code) <> c.currency_code then
    raise exception 'This payslip is in %, and the company keeps its books in %.', s.currency_code, c.currency_code;
  end if;
  select e.name, e.partner_id into who, pid from hr_employees e where e.id = s.employee_id;

  -- nobody is owed anything: confirmed, with nothing to write in the ledger
  if gross = 0 and ded = 0 and net = 0 and employer = 0 then
    update hr_payslips set state = 'confirmed' where id = s.id;
    return null;
  end if;

  select a.id into pay from accounts a where a.id = c.salary_payable_account_id and a.is_active;
  if pay is null then raise exception 'Settings, Companies has no salaries payable account set, or that account is archived. Choose it under Accounting accounts, then post again.'; end if;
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

  insert into journal_entries(company_id, journal_id, date, ref, narration, currency_code, state, source_type, source_id)
  values (c.id, jr, coalesce(s.date_to, current_date), 'Payslip', left('Salary ' || coalesce(who, '') || ' ' || coalesce(s.date_from::text, '') || ' to ' || coalesce(s.date_to::text, ''), 250), c.currency_code, 'draft', 'payslip', s.id::text)
  returning id into eid;
  insert into journal_lines(entry_id, company_id, account_id, partner_id, label, debit, credit)
  select eid, c.id, x.acc, x.pid, x.label, x.d, x.c from (values
    (1, exp, null::uuid, 'Gross salary', gross, 0::numeric),
    (2, ded_acc, null, 'Payroll deductions', 0, ded),
    (3, pay, pid, 'Net salary payable', 0, net),
    (4, exp, null, 'Employer costs (EOS/SSF)', employer, 0),
    (5, ded_acc, null, 'Employer cost provision', 0, employer)) as x(o, acc, pid, label, d, c)
   where x.d <> 0 or x.c <> 0 order by x.o;
  -- the rule that a second person approves payroll is checked here (guard_payroll_people)
  update hr_payslips set state = 'confirmed', journal_entry_id = eid where id = s.id;
  perform post_entry(eid);
  return eid;
end $fn$;
revoke all on function public.payslip_post(uuid) from public, anon;
grant execute on function public.payslip_post(uuid) to authenticated;

-- @chunk
create or replace function public.post_entry(p_entry uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare e record; d numeric; c numeric; n int; lk date;
begin
  select * into e from public.journal_entries where id = p_entry;
  if e is null then raise exception 'entry not found'; end if;
  if auth.uid() is not null and not public.can_write_company(e.company_id) then raise exception 'not allowed'; end if;
  if e.state <> 'draft' then raise exception 'entry is not draft'; end if;
  if e.source_type = 'payslip' and not exists (select 1 from public.hr_payslips s where s.id::text = e.source_id and s.journal_entry_id = e.id) then
    raise exception 'Payslips are posted in a new way. Reload Orbit, then post again.';
  end if;
  select coalesce(sum(debit),0), coalesce(sum(credit),0), count(*) into d,c,n from public.journal_lines where entry_id = p_entry;
  if n < 2 then raise exception 'needs two lines'; end if;
  if abs(d - c) > 0.005 then raise exception 'entry not balanced: % <> %', d, c; end if;
  select period_lock_date into lk from public.companies where id = e.company_id;
  if lk is not null and e.date <= lk then raise exception 'period locked on %', lk; end if;
  update public.journal_entries set state='posted', posted_at=now() where id = p_entry;
  update public.document_revisions set reposted_at = now() where doc_type = 'journal_entry' and doc_id = p_entry and reposted_at is null;
end; $function$;
notify pgrst, 'reload schema';

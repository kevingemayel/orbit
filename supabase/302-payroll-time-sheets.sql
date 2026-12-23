-- 302: payroll from a time sheet
--
-- Payroll could only build a payslip from salary heads. A company whose accountant
-- works each month from the clock report (in and out per day, each person with their
-- own hours, grace and overtime rate, day-rate workers beside monthly ones, advances
-- taken off before paying) had to do it in a spreadsheet. This adds:
--   * how a person is paid on the contract: from a salary structure (as before) or
--     from a time sheet, monthly or by the day, with their own overtime and lateness rates
--   * shifts that know Saturday hours, grace and which days are worked
--   * hr_time_days: one row per person per day, as local wall-clock times, keeping what
--     the clock said beside what was corrected by hand
--   * payslips that keep their time measures, manual inputs, advances and what was paid
--   * the company's salary expense account as a setting instead of a guess by name
-- Existing contracts, shifts and payslips behave exactly as before.

alter table public.hr_shifts
  add column if not exists sat_end_time text,
  add column if not exists grace_minutes int not null default 0,
  add column if not exists work_days text not null default '12345';   -- 1 = Monday ... 7 = Sunday

alter table public.hr_contracts
  add column if not exists pay_by text not null default 'structure',
  add column if not exists wage_basis text not null default 'monthly',
  add column if not exists shift_id uuid references public.hr_shifts(id) on delete set null,
  add column if not exists time_rule text not null default 'clock',
  add column if not exists ot_rate numeric(20,4),          -- per hour; null = from the wage; 0 = overtime not paid
  add column if not exists late_rate numeric(20,4),        -- per hour; null = from the wage; 0 = lateness not deducted
  add column if not exists hourly_exclude numeric(20,4) not null default 0,  -- part of the wage left out of the hourly rate
  add column if not exists early_in_counts boolean not null default false,
  add column if not exists round_to numeric(20,4) not null default 0;

alter table public.hr_contracts drop constraint if exists hr_contracts_pay_by_check;
alter table public.hr_contracts add constraint hr_contracts_pay_by_check check (pay_by in ('structure','time'));
alter table public.hr_contracts drop constraint if exists hr_contracts_wage_basis_check;
alter table public.hr_contracts add constraint hr_contracts_wage_basis_check check (wage_basis in ('monthly','daily'));
alter table public.hr_contracts drop constraint if exists hr_contracts_time_rule_check;
alter table public.hr_contracts add constraint hr_contracts_time_rule_check check (time_rule in ('clock','net'));

alter table public.hr_employees add column if not exists clock_name text;   -- the person's name in the clock report

alter table public.hr_payslips
  add column if not exists pay_by text not null default 'structure',
  add column if not exists inputs jsonb not null default '{}'::jsonb,
  add column if not exists measures jsonb not null default '{}'::jsonb,
  add column if not exists advance numeric(20,4) not null default 0,
  add column if not exists paid numeric(20,4) not null default 0;

create table if not exists public.hr_time_days (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.hr_employees(id) on delete cascade,
  work_date date not null,
  time_in time, time_out time,           -- what payroll uses
  clock_in time, clock_out time,         -- what the clock report said
  kind text not null default 'work' check (kind in ('work','holiday','leave','absent')),
  excused boolean not null default false,
  edited boolean not null default false, -- a person changed this day, so an import leaves it alone
  note text,
  updated_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique (company_id, employee_id, work_date)
);
create index if not exists idx_time_days_period on public.hr_time_days(company_id, work_date);

create or replace function public.touch_time_day() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  if auth.uid() is not null then new.updated_by := auth.uid(); end if;
  return new;
end $$;
drop trigger if exists trg_touch_time_day on public.hr_time_days;
create trigger trg_touch_time_day before update on public.hr_time_days
  for each row execute function public.touch_time_day();

-- same gates as attendance, plus the salaries switch: a payroll time sheet carries
-- absences and corrections, so it is read by whoever may see pay, and by the person
alter table public.hr_time_days enable row level security;
drop policy if exists hr_time_days_r on public.hr_time_days;
create policy hr_time_days_r on public.hr_time_days for select using (company_id in (select public.my_company_ids()));
drop policy if exists hr_time_days_w on public.hr_time_days;
create policy hr_time_days_w on public.hr_time_days for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));
drop policy if exists rg_sel on public.hr_time_days;
create policy rg_sel on public.hr_time_days as restrictive for select to authenticated
  using (company_id in (select public.my_view_company_ids('{employees}'::text[])));
drop policy if exists rg_salaries on public.hr_time_days;
create policy rg_salaries on public.hr_time_days as restrictive for select to authenticated
  using (public.can_see(company_id, 'salaries') or employee_id = public.my_employee_id(company_id));
drop policy if exists rg_ins on public.hr_time_days;
create policy rg_ins on public.hr_time_days as restrictive for insert to authenticated
  with check (public.can_write_app(company_id, '{employees}'::text[]));
drop policy if exists rg_upd on public.hr_time_days;
create policy rg_upd on public.hr_time_days as restrictive for update to authenticated
  using (public.can_write_app(company_id, '{employees}'::text[])) with check (public.can_write_app(company_id, '{employees}'::text[]));
drop policy if exists rg_del on public.hr_time_days;
create policy rg_del on public.hr_time_days as restrictive for delete to authenticated
  using (public.can_write_app(company_id, '{employees}'::text[]));

-- who changed a contract or a payslip is worth knowing
drop trigger if exists trg_audit on public.hr_contracts;
create trigger trg_audit after insert or update or delete on public.hr_contracts for each row execute function public.audit_row();
drop trigger if exists trg_audit on public.hr_payslips;
create trigger trg_audit after insert or update or delete on public.hr_payslips for each row execute function public.audit_row();

alter table public.companies
  add column if not exists salary_expense_account_id uuid references public.accounts(id) on delete set null;

notify pgrst, 'reload schema';

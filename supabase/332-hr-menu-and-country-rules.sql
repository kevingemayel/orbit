-- The short Employees menu, and social security and tax rules that stay off until confirmed.
--   1. hr_tools: which extra tools a company sees (skills, rosters, tips, salary structures ...).
--      A tool shows once it holds a record, or once somebody turns it on.
--   2. pay_rules: what the law keeps back from the pay, or makes the company pay on top.
--      A rule is written down switched off. Only pay_rule_switch turns it on, and it asks which
--      accountant confirmed it. While it is off it changes no payslip.
-- Safe to run again.

-- @chunk
alter table public.companies add column if not exists hr_tools text[] not null default '{}';
comment on column public.companies.hr_tools is 'Extra Employees tools turned on by hand. See hr_tools().';
create or replace function public.hr_tools(p_company uuid) returns text[]
language sql stable security definer set search_path to 'public' as $function$
  select case when p_company not in (select my_company_ids()) then '{}'::text[] else (
    select coalesce(array_agg(distinct k), '{}') from (
      select unnest(hr_tools) k from companies where id = p_company
      union all select 'skills' where exists (select 1 from skills where company_id = p_company) or exists (select 1 from certifications where company_id = p_company)
      union all select 'onboarding' where exists (select 1 from hr_onboarding where company_id = p_company)
      union all select 'appraisals' where exists (select 1 from appraisals where company_id = p_company)
      union all select 'roster' where exists (select 1 from hr_roster where company_id = p_company) or exists (select 1 from planning_shifts where company_id = p_company)
                                    or exists (select 1 from shift_templates where company_id = p_company) or exists (select 1 from employee_availability where company_id = p_company)
      union all select 'forecast' where exists (select 1 from labour_standards where company_id = p_company) or exists (select 1 from sales_forecasts where company_id = p_company)
      union all select 'tips' where exists (select 1 from tip_pools where company_id = p_company)
      union all select 'structures' where exists (select 1 from hr_contracts where company_id = p_company and coalesce(pay_by, 'structure') <> 'time' and structure_id is not null)
    ) x) end
$function$;
revoke all on function public.hr_tools(uuid) from public, anon;
grant execute on function public.hr_tools(uuid) to authenticated;

-- @chunk
create or replace function public.hr_tool_set(p_company uuid, p_tool text, p_on boolean) returns text[]
language plpgsql security definer set search_path to 'public' as $function$
begin
  if p_company not in (select my_company_ids()) or not can_write_company(p_company) or not can_manage_app(p_company, '{employees}'::text[]) then
    raise exception 'Your role cannot change the tools of this company.';
  end if;
  if p_tool not in ('skills', 'onboarding', 'appraisals', 'roster', 'forecast', 'tips', 'structures', 'eos', 'payconsol') then raise exception 'There is no such tool.'; end if;
  update companies set hr_tools = case when p_on then array(select distinct unnest(companies.hr_tools || p_tool)) else array_remove(companies.hr_tools, p_tool) end where id = p_company;
  return hr_tools(p_company);
end $function$;
revoke all on function public.hr_tool_set(uuid, text, boolean) from public, anon;
grant execute on function public.hr_tool_set(uuid, text, boolean) to authenticated;

-- @chunk
alter table public.hr_employees add column if not exists country_rules boolean not null default true;
comment on column public.hr_employees.country_rules is 'False for somebody whose social security and tax are handled elsewhere: pay_rules leave this person out.';
create table if not exists public.pay_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 120),
  side text not null check (side in ('employee', 'employer')),
  rate numeric(8,4) check (rate between 0 and 100),
  bands jsonb,
  ceiling numeric(18,2) check (ceiling > 0),
  less_pct numeric(6,3) not null default 0 check (less_pct between 0 and 100),
  less_amount numeric(18,2) not null default 0 check (less_amount >= 0),
  after_social boolean not null default false,
  starts_on date not null default current_date,
  ends_on date check (ends_on is null or ends_on >= starts_on),
  note text,
  is_on boolean not null default false,
  confirmed_by text,
  confirmed_on date,
  switched_by uuid,
  switched_at timestamptz,
  created_at timestamptz not null default now(),
  check ((rate is null) <> (bands is null))
);
create index if not exists pay_rules_company on public.pay_rules(company_id);
comment on table public.pay_rules is 'Social security and tax on pay. Amounts are for one month in the company currency. bands = [{"over": amount, "rate": percent}, ...], each rate on its own slice.';
alter table public.pay_rules enable row level security;
drop policy if exists pay_rules_r on public.pay_rules;
create policy pay_rules_r on public.pay_rules for select to authenticated using (company_id in (select my_company_ids()) and can_see(company_id, 'salaries'));
revoke all on public.pay_rules from anon, authenticated;
grant select on public.pay_rules to authenticated;

-- @chunk
create or replace function public.pay_rule_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path to 'public' as $function$
declare r pay_rules; b jsonb; last numeric := -1; out_id uuid;
begin
  if not may_pay(p_company) then raise exception 'Your role cannot change the pay rules.'; end if;
  if p_id is not null then
    select * into r from pay_rules where id = p_id and company_id = p_company for update;
    if r.id is null then raise exception 'This rule no longer exists.'; end if;
    if r.is_on then raise exception 'This rule is on. Switch it off first, or end it and add the new rate as a new rule, so old payslips stay explained.'; end if;
  end if;
  if jsonb_typeof(p->'bands') = 'array' and jsonb_array_length(p->'bands') > 0 then
    for b in select * from jsonb_array_elements(p->'bands') loop
      if (b->>'over')::numeric <= last or (b->>'rate')::numeric not between 0 and 100 then raise exception 'The steps must go up, each with a rate between 0 and 100.'; end if;
      last := (b->>'over')::numeric;
    end loop;
  end if;
  insert into pay_rules as t (id, company_id, name, side, rate, bands, ceiling, less_pct, less_amount, after_social, starts_on, ends_on, note)
  values (coalesce(p_id, gen_random_uuid()), p_company, btrim(p->>'name'), p->>'side', case when last < 0 then (p->>'rate')::numeric end, case when last >= 0 then p->'bands' end, (p->>'ceiling')::numeric,
          coalesce((p->>'less_pct')::numeric, 0), coalesce((p->>'less_amount')::numeric, 0), coalesce((p->>'after_social')::boolean, false),
          coalesce((p->>'starts_on')::date, date_trunc('month', current_date)::date), (p->>'ends_on')::date, nullif(btrim(p->>'note'), ''))
  on conflict (id) do update set name = excluded.name, side = excluded.side, rate = excluded.rate, bands = excluded.bands, ceiling = excluded.ceiling, less_pct = excluded.less_pct,
    less_amount = excluded.less_amount, after_social = excluded.after_social, starts_on = excluded.starts_on, ends_on = excluded.ends_on, note = excluded.note, confirmed_by = null, confirmed_on = null
  returning t.id into out_id;
  return out_id;
end $function$;
revoke all on function public.pay_rule_save(uuid, uuid, jsonb) from public, anon;
grant execute on function public.pay_rule_save(uuid, uuid, jsonb) to authenticated;

-- @chunk
create or replace function public.pay_rule_switch(p_id uuid, p_on boolean, p_accountant text default null, p_confirmed date default null) returns void
language plpgsql security definer set search_path to 'public' as $function$
declare r pay_rules;
begin
  select * into r from pay_rules where id = p_id for update;
  if r.id is null or not may_pay(r.company_id) or not can_manage_app(r.company_id, '{employees,accounting}'::text[]) then raise exception 'Your role cannot switch the pay rules.'; end if;
  if p_on then
    if length(btrim(coalesce(p_accountant, ''))) < 3 then raise exception 'Write the name of the accountant who confirmed this rule.'; end if;
    if p_confirmed is null or p_confirmed > current_date + 1 then raise exception 'Give the day the accountant confirmed it.'; end if;
    if not exists (select 1 from companies c join accounts a on a.id = c.payroll_deductions_account_id and a.is_active where c.id = r.company_id) then
      raise exception 'Choose the payroll deductions account in Settings, Companies first. That is where the money kept back waits until it is paid to the state.';
    end if;
  end if;
  update pay_rules set is_on = p_on, confirmed_by = case when p_on then btrim(p_accountant) else confirmed_by end, confirmed_on = case when p_on then p_confirmed else confirmed_on end, switched_by = auth.uid(), switched_at = now() where id = p_id;
  -- open periods are worked out again when they are next opened
  update hr_payslip_runs x set times_at = null where x.company_id = r.company_id and x.attendance_closed_at is null and not exists (select 1 from hr_payslips s where s.run_id = x.id and s.state <> 'draft');
end $function$;
revoke all on function public.pay_rule_switch(uuid, boolean, text, date) from public, anon;
grant execute on function public.pay_rule_switch(uuid, boolean, text, date) to authenticated;

-- @chunk
create or replace function public.pay_rule_delete(p_id uuid) returns void
language plpgsql security definer set search_path to 'public' as $function$
declare r pay_rules;
begin
  select * into r from pay_rules where id = p_id;
  if r.id is null or not may_pay(r.company_id) then raise exception 'Your role cannot change the pay rules.'; end if;
  if r.is_on or r.confirmed_by is not null then raise exception 'This rule has been in use, so it stays. Switch it off instead.'; end if;
  delete from pay_rules where id = p_id;
end $function$;
revoke all on function public.pay_rule_delete(uuid) from public, anon;
grant execute on function public.pay_rule_delete(uuid) to authenticated;

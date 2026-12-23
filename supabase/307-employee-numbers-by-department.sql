-- 307: employee numbers by department
--
-- Many companies number staff by where they work: the first digits say the country and the
-- team, the last ones count people (1012020, then 1012021). 304 knew only one run for the
-- whole company. Now a department can hold the last number used in its run, and a new
-- employee of that department gets the next one. Two departments may share a run: a number
-- anyone in the group already holds is passed over.

alter table public.hr_departments add column if not exists employee_no_last text;
alter table public.hr_departments drop constraint if exists hr_departments_employee_no_last_check;
alter table public.hr_departments add constraint hr_departments_employee_no_last_check
  check (employee_no_last is null or (length(employee_no_last) <= 30 and employee_no_last ~ '\d$'));

alter table public.companies drop constraint if exists companies_employee_no_from_check;
alter table public.companies add constraint companies_employee_no_from_check check (employee_no_from in ('own','aux','dept'));

create or replace function public.employee_auto_no() returns trigger
language plpgsql security definer set search_path = public as $$
declare co public.companies; acct uuid; pid uuid; nxt bigint; aux text; no text; last text; digits text;
begin
  new.employee_no := nullif(btrim(coalesce(new.employee_no, '')), '');
  if new.employee_no is not null or new.company_id is null then return new; end if;
  select * into co from companies where id = new.company_id;

  -- the department's own run comes first, whatever the company does for the others
  select nullif(btrim(d.employee_no_last), '') into last from hr_departments d
   where d.id = new.department_id and d.company_id = new.company_id for update;
  if last is not null then
    perform pg_advisory_xact_lock(hashtext('employee_no_dept:' || co.org_id::text));
    digits := right(substring(last from '\d+$'), 15);
    no := last;
    loop
      nxt := right(no, length(digits))::bigint + 1;
      if length(nxt::text) > length(digits) then raise exception 'The employee numbers of this department are used up after %. Set a new last number on the department.', last; end if;
      no := left(last, length(last) - length(digits)) || lpad(nxt::text, length(digits), '0');
      exit when not exists (select 1 from hr_employees e join companies c on c.id = e.company_id where c.org_id = co.org_id and e.employee_no = no);
    end loop;
    update hr_departments set employee_no_last = no where id = new.department_id;
  elsif co.employee_no_from = 'dept' then
    return new;      -- no run on the department: left empty for someone to type, not guessed
  end if;

  -- the person's auxiliary in the ledger, where the accountant numbers staff there
  if co.employee_no_from in ('aux', 'dept') then
    select a.id into acct from accounts a where a.id = co.salary_payable_account_id and a.aux_kind = 'contacts'
       and (co.employee_no_from = 'aux' or exists (select 1 from partner_account_aux x where x.account_id = a.id));
  end if;
  if acct is not null then
    perform pg_advisory_xact_lock(hashtext('aux_no:' || new.company_id::text));   -- the lock 299 takes
    -- someone the accountant numbered before HR created them keeps that auxiliary
    if person_key(new.name) <> '' then
      select x.partner_id, x.aux_no into pid, aux
        from partner_account_aux x join partners p on p.id = x.partner_id
       where x.account_id = acct and person_key(p.name) = person_key(new.name)
         and not exists (select 1 from hr_employees e where e.company_id = new.company_id and (e.partner_id = x.partner_id or e.employee_no = x.aux_no))
       order by x.created_at limit 1;
    end if;
    if pid is null then
      select coalesce(max(x.aux_no::int), 0) + 1 into nxt from partner_account_aux x where x.company_id = new.company_id and x.aux_no ~ '^\d{1,9}$';
      while no is null and exists (select 1 from hr_employees e where e.company_id = new.company_id and e.employee_no = nxt::text) loop nxt := nxt + 1; end loop;
      aux := nxt::text;
      insert into partners(org_id, company_id, name, is_customer, is_vendor) values (co.org_id, new.company_id, new.name, false, false) returning id into pid;
      insert into partner_account_aux(company_id, account_id, partner_id, aux_no) values (new.company_id, acct, pid, aux);
    end if;
    new.partner_id := pid; new.employee_no := coalesce(no, aux);
    return new;
  end if;
  if no is not null then new.employee_no := no; return new; end if;

  perform pg_advisory_xact_lock(hashtext('employee_no:' || new.company_id::text));
  select coalesce(max(substr(e.employee_no, length(co.employee_no_prefix) + 1)::int), 0) + 1 into nxt
    from hr_employees e
   where e.company_id = new.company_id and left(e.employee_no, length(co.employee_no_prefix)) = co.employee_no_prefix
     and substr(e.employee_no, length(co.employee_no_prefix) + 1) ~ '^\d{1,9}$';
  new.employee_no := co.employee_no_prefix || lpad(nxt::text, greatest(co.employee_no_padding, length(nxt::text)), '0');
  return new;
end $$;

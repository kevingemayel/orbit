-- 334: ID and passport numbers are for the people who keep the employee records
--
-- hr_employees is read by Projects, Site, Service, Kitchen and others, because they need
-- the names. The ID number sat on the same row, so anybody with one of those apps could
-- read it through the API although no screen of theirs shows it.
-- 1. hr_employee_ids holds the number. It is read with the Employees app, or by the
--    person it belongs to. A role that sees only its own records sees only its own.
-- 2. hr_employees.identification_no stays but is always empty: a trigger moves what is
--    written there. Null says nothing about the number, an empty text removes it, so a
--    screen that could not read the number never wipes it.
-- Nothing else about who sees or changes employees moves. Safe to re-run.

create table if not exists public.hr_employee_ids (
  employee_id uuid primary key references public.hr_employees(id) on delete cascade deferrable initially deferred,
  company_id uuid not null references public.companies(id) on delete cascade,
  identification_no text not null,
  updated_at timestamptz not null default now()
);
create index if not exists idx_hr_employee_ids_company on public.hr_employee_ids(company_id);
alter table public.hr_employee_ids enable row level security;
revoke all on public.hr_employee_ids from anon, authenticated;
grant select on public.hr_employee_ids to authenticated;   -- written by the trigger only

drop policy if exists hr_employee_ids_r on public.hr_employee_ids;
create policy hr_employee_ids_r on public.hr_employee_ids for select to authenticated
  using (company_id in (select public.my_company_ids())
    and (employee_id = any((select public.my_employee_ids())::uuid[])
      or (public.can_view_app(company_id, '{employees}'::text[]) and not (select public.my_own_only('employees')))));

create or replace function public.employee_id_move()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v text := new.identification_no;
begin
  new.identification_no := null;
  if tg_op = 'UPDATE' and new.company_id is distinct from old.company_id then
    update public.hr_employee_ids set company_id = new.company_id where employee_id = new.id;
  end if;
  if v is null then return new; end if;
  v := btrim(v);
  if v = '' then
    delete from public.hr_employee_ids where employee_id = new.id;
  else
    insert into public.hr_employee_ids(employee_id, company_id, identification_no) values (new.id, new.company_id, v)
    on conflict (employee_id) do update set identification_no = excluded.identification_no, company_id = excluded.company_id, updated_at = now();
  end if;
  return new;
end $$;
revoke all on function public.employee_id_move() from public, anon, authenticated;

alter table public.hr_employees alter column identification_no drop default;
insert into public.hr_employee_ids(employee_id, company_id, identification_no)
  select id, company_id, btrim(identification_no) from public.hr_employees where nullif(btrim(identification_no), '') is not null
  on conflict (employee_id) do nothing;
update public.hr_employees set identification_no = null where identification_no is not null;

drop trigger if exists trg_employee_id_move on public.hr_employees;
create trigger trg_employee_id_move before insert or update on public.hr_employees
  for each row execute function public.employee_id_move();

notify pgrst, 'reload schema';

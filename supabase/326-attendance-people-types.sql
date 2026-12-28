-- 326: one attendance record per person per day, for every kind of worker.
--
-- The clock knew 110 people and Orbit knew the 34 on its own payroll. This adds:
--   1. a worker type: staff (monthly), day (paid by the day) or agency (supplied and paid by
--      another company), with the agency, the usual hours and the usual project;
--   2. the project a day was worked on, where the punch was made, and who entered it;
--   3. the clock's own staff number on every punch. A punch is matched by name as before,
--      and by that number when the name is spelled differently or shared by two people;
--   4. the people on the clock who are not in Orbit, and adding them in one go;
--   5. a foreman marking a crew where there is no clock, without opening payroll.
-- Additive, safe to run again.

-- @chunk
alter table public.hr_employees
  add column if not exists worker_type text not null default 'staff',
  add column if not exists agency_id uuid references public.partners(id) on delete set null,
  add column if not exists shift_id uuid references public.hr_shifts(id) on delete set null,
  add column if not exists project_id uuid references public.projects(id) on delete set null;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'hr_employees_worker_type_check') then
    alter table public.hr_employees add constraint hr_employees_worker_type_check check (worker_type in ('staff', 'day', 'agency'));
    -- the first time only: whoever is paid by the day today is a day worker
    update public.hr_employees e set worker_type = 'day'
     where exists (select 1 from public.hr_contracts c where c.employee_id = e.id and c.state = 'running' and c.pay_by = 'time' and c.wage_basis = 'daily');
  end if;
end $$;
create index if not exists idx_employees_agency on public.hr_employees(agency_id) where agency_id is not null;
create index if not exists idx_employees_project on public.hr_employees(project_id) where project_id is not null;
create index if not exists idx_employees_shift on public.hr_employees(shift_id) where shift_id is not null;

alter table public.hr_time_days
  add column if not exists project_id uuid references public.projects(id) on delete set null,
  add column if not exists place text,
  add column if not exists source text;      -- clock, crew (a foreman) or hand
create index if not exists idx_time_days_project on public.hr_time_days(project_id, work_date) where project_id is not null;

alter table public.hr_clock_punches add column if not exists person_code text;
create index if not exists idx_clock_punches_code on public.hr_clock_punches(source_id, person_code) where person_code is not null;

-- @chunk
create or replace function public.clock_ingest(p_secret text, p_source uuid, p_rows jsonb, p_error text default null, p_sample jsonb default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare n int := 0; days int := 0; d0 date;
begin
  if not clock_secret_ok(p_secret) then raise exception 'not allowed'; end if;
  if not exists (select 1 from hr_clock_sources where id = p_source) then return '{}'::jsonb; end if;
  with put as (
    insert into hr_clock_punches as t (source_id, person_key, person_name, punched_at, device, person_code)
    select distinct on (person_key(r->>'name'), (r->>'at')::timestamp) p_source, person_key(r->>'name'), left(btrim(r->>'name'), 200), (r->>'at')::timestamp, left(r->>'device', 200), nullif(left(btrim(r->>'code'), 60), '')
      from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) r
     where person_key(r->>'name') <> '' and r->>'at' ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$'
     order by person_key(r->>'name'), (r->>'at')::timestamp, r->>'code' nulls last
    on conflict (source_id, person_key, punched_at) do update set person_code = excluded.person_code
      where excluded.person_code is not null and t.person_code is distinct from excluded.person_code
    returning (xmax = 0) as is_new
  ) select count(*) filter (where is_new) into n from put;
  select min((r->>'at')::timestamp)::date into d0 from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) r where r->>'at' ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$';
  if d0 is not null then days := clock_apply(p_source, d0); end if;
  update hr_clock_sources set last_run_at = now(), last_error = left(p_error, 500), last_count = case when p_error is null then n else last_count end,
      last_ok_at = case when p_error is null then now() else last_ok_at end, last_sample = coalesce(p_sample, last_sample)
   where id = p_source;
  return jsonb_build_object('punches', n, 'days', days);
end $function$;

-- Which employee each name on the clock is. By name first; the staff number decides when the
-- name is unknown, or when two people of one company share it.
create or replace function public.clock_who(p_source uuid)
returns table(person_key text, person_code text, company_id uuid, employee_id uuid)
language sql stable security definer set search_path to 'public' as $function$
  with src as (select * from hr_clock_sources where id = p_source
  ), emp as (
    select e.id, e.company_id, nullif(btrim(e.employee_no), '') as no, k.key
      from src s join hr_employees e on e.company_id = any(s.company_ids) and coalesce(e.is_active, true)
      cross join lateral (select distinct person_key(x) as key from unnest(string_to_array(coalesce(e.clock_name, ''), ';') || e.name) x) k
  ), one as (
    select key, company_id, (array_agg(id))[1] as id from emp where key <> '' group by key, company_id having count(distinct id) = 1
  ), num as (
    select no, (array_agg(company_id))[1] as company_id, (array_agg(id))[1] as id from emp where no is not null group by no having count(distinct id) = 1
  ), ppl as (
    select distinct p.person_key, p.person_code from hr_clock_punches p where p.source_id = p_source)
  select p.person_key, p.person_code, o.company_id, o.id from ppl p join one o on o.key = p.person_key
  union all
  select p.person_key, p.person_code, m.company_id, m.id from ppl p join num m on m.no = p.person_code
   where not exists (select 1 from one o where o.key = p.person_key)
$function$;
revoke all on function public.clock_who(uuid) from public, anon, authenticated;

create or replace function public.clock_apply(p_source uuid, p_from date)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare n int;
begin
  with who as (select * from clock_who(p_source)
  ), mine as (     -- both clock names of a person count as one person, from two days back so a night is seen whole
    select w.company_id, w.employee_id, p.punched_at, p.device,
           min(p.punched_at) over (partition by w.company_id, w.employee_id order by p.punched_at range between interval '14 hours' preceding and current row) as near
      from hr_clock_punches p join who w on w.person_key = p.person_key and w.person_code is not distinct from p.person_code
     where p.source_id = p_source and p.punched_at >= p_from - 2
  ), dated as (
    select company_id, employee_id, punched_at, device,
           case when punched_at::time < time '04:00' and near::date < punched_at::date then punched_at::date - 1 else punched_at::date end as work_date
      from mine
  ), d as (
    select company_id, employee_id, work_date, min(punched_at)::time as tin,
           case when max(punched_at) - min(punched_at) >= interval '10 minutes' then max(punched_at)::time end as tout,
           (array_agg(device order by punched_at))[1] as place
      from dated where work_date >= p_from - 1
     group by 1, 2, 3
  )
  insert into hr_time_days as t (company_id, employee_id, work_date, clock_in, clock_out, time_in, time_out, place, source)
  select company_id, employee_id, work_date, tin, tout, tin, tout, place, 'clock' from d
  on conflict (company_id, employee_id, work_date) do update
    set clock_in = excluded.clock_in, clock_out = excluded.clock_out, place = excluded.place,
        time_in = case when t.edited then t.time_in else excluded.time_in end,
        time_out = case when t.edited then t.time_out else excluded.time_out end,
        kind = case when t.edited then t.kind else 'work' end,
        source = case when t.edited then t.source else 'clock' end
    where t.clock_in is distinct from excluded.clock_in or t.clock_out is distinct from excluded.clock_out;
  get diagnostics n = row_count;
  return n;
end $function$;
-- where the days already here were punched, without touching anything pay is worked out from
alter table public.hr_time_days disable trigger trg_touch_time_day;
update public.hr_time_days t set place = q.device, source = coalesce(t.source, case when t.edited then 'hand' else 'clock' end)
  from (select distinct on (w.employee_id, p.punched_at::date) w.employee_id, p.punched_at::date as d, p.device
          from public.hr_clock_sources s cross join lateral public.clock_who(s.id) w
          join public.hr_clock_punches p on p.source_id = s.id and p.person_key = w.person_key and p.person_code is not distinct from w.person_code
         order by w.employee_id, p.punched_at::date, p.punched_at) q
 where q.employee_id = t.employee_id and q.d = t.work_date and t.place is null;
alter table public.hr_time_days enable trigger trg_touch_time_day;

-- @chunk
-- The time clock screen lists who is not matched yet: the same question, asked the same way.
create or replace function public.clock_sources(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if not clock_may(array[p_company]) then raise exception 'Your role cannot manage the time clock.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'name', s.name, 'base_url', s.base_url, 'app_key', s.app_key, 'time_zone', s.time_zone, 'company_ids', s.company_ids,
      'is_active', s.is_active, 'last_run_at', s.last_run_at, 'last_ok_at', s.last_ok_at, 'last_error', s.last_error, 'last_count', s.last_count,
      'unmatched', coalesce((select jsonb_agg(u order by u->>'name') from (
          select jsonb_build_object('name', max(p.person_name), 'last', max(p.punched_at)) u
            from hr_clock_punches p
           where p.source_id = s.id and p.punched_at > now() - interval '45 days'
             and not exists (select 1 from clock_who(s.id) w where w.person_key = p.person_key)
           group by p.person_key) q), '[]'::jsonb)) order by s.created_at)
    from hr_clock_sources s where p_company = any(s.company_ids)), '[]'::jsonb);
end $function$;

-- People on the clocks who are not in Orbit: one line per person, two spellings of one
-- staff number together.
create or replace function public.clock_new_people(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if auth.uid() is null or p_company not in (select my_company_ids()) or not can_write_app(p_company, '{employees}'::text[]) then
    raise exception 'Your role cannot add people.';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(q) order by q.place, q.name) from (
    select s.id as source, max(p.person_code) as code, (array_agg(p.person_name order by p.punched_at desc))[1] as name,
           (array_agg(p.device order by p.punched_at desc))[1] as place,
           count(distinct p.punched_at::date)::int as days, min(p.punched_at)::date as first, max(p.punched_at) as last,
           (select h.name from hr_employees h where h.company_id = any(s.company_ids) and not coalesce(h.is_active, true)
              and (person_key(h.name) = max(p.person_key) or h.employee_no = max(p.person_code)) limit 1) as archived,
           (select h.name from hr_employees h where h.company_id = any(s.company_ids) and h.employee_no = max(p.person_code) limit 1) as number_of
      from hr_clock_sources s join hr_clock_punches p on p.source_id = s.id and p.punched_at > now() - interval '45 days'
     where p_company = any(s.company_ids)
       and not exists (select 1 from clock_who(s.id) w where w.person_key = p.person_key)
     group by s.id, s.company_ids, coalesce(p.person_code, p.person_key)) q), '[]'::jsonb);
end $function$;
revoke all on function public.clock_new_people(uuid) from public, anon;
grant execute on function public.clock_new_people(uuid) to authenticated;

-- Adding them. p_rows: [{name, code}], the rest is the same for everyone chosen.
create or replace function public.people_from_clock(p_company uuid, p_rows jsonb, p_type text, p_agency uuid default null, p_shift uuid default null, p_project uuid default null, p_department uuid default null)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare r jsonb; n int := 0; c text; src record;
begin
  if auth.uid() is null or p_company not in (select my_company_ids()) or not (can_write_company(p_company) and can_write_app(p_company, '{employees}'::text[])) then
    raise exception 'Your role cannot add people.';
  end if;
  if p_type not in ('staff', 'day', 'agency') then raise exception 'Choose what kind of worker they are.'; end if;
  if p_type = 'agency' and p_agency is null then raise exception 'Choose the agency that supplies them.'; end if;
  if p_agency is not null and not exists (select 1 from partners p where p.id = p_agency and (p.company_id = p_company or p.company_id is null)) then raise exception 'That agency is not in this company''s contacts.'; end if;
  if p_shift is not null and not exists (select 1 from hr_shifts x where x.id = p_shift and x.company_id = p_company) then raise exception 'Those working hours belong to another company.'; end if;
  if p_project is not null and not exists (select 1 from projects x where x.id = p_project and x.company_id = p_company) then raise exception 'That project belongs to another company.'; end if;
  if p_department is not null and not exists (select 1 from hr_departments x where x.id = p_department and x.company_id = p_company) then raise exception 'That department belongs to another company.'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    if person_key(r->>'name') = '' then continue; end if;
    c := nullif(btrim(r->>'code'), '');
    if c is not null and exists (select 1 from hr_employees e join companies k on k.id = e.company_id where e.employee_no = c and k.org_id = (select org_id from companies where id = p_company)) then
      raise exception 'Staff number % (%) already belongs to someone else in Orbit. Correct it on the clock or on that person first.', c, r->>'name';
    end if;
    insert into hr_employees(company_id, name, clock_name, employee_no, worker_type, agency_id, shift_id, project_id, department_id, is_active)
    values (p_company, btrim(r->>'name'), btrim(replace(r->>'name', ';', ' ')), c, p_type, case when p_type = 'agency' then p_agency end, p_shift, p_project, p_department, true);
    n := n + 1;
  end loop;
  for src in select id from hr_clock_sources where p_company = any(company_ids) loop
    perform clock_apply(src.id, (date_trunc('month', now()) - interval '1 month')::date);
  end loop;
  return n;
end $function$;
revoke all on function public.people_from_clock(uuid, jsonb, text, uuid, uuid, uuid, uuid) from public, anon;
grant execute on function public.people_from_clock(uuid, jsonb, text, uuid, uuid, uuid, uuid) to authenticated;

-- @chunk
-- Pay already posted is worked out from these days, so nobody changes them after it.
create or replace function public.guard_time_day_posted()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare d public.hr_time_days;
begin
  if tg_op = 'DELETE' then d := old; else d := new; end if;
  if tg_op = 'UPDATE' and (new.time_in, new.time_out, new.kind, new.excused) is not distinct from (old.time_in, old.time_out, old.kind, old.excused) then return new; end if;
  if auth.uid() is not null and exists (select 1 from public.hr_payslips s where s.employee_id = d.employee_id and s.company_id = d.company_id
        and s.pay_by = 'time' and s.state in ('confirmed', 'paid') and d.work_date between s.date_from and s.date_to) then
    raise exception 'The pay for % is already posted, so that day can no longer be changed.', to_char(d.work_date, 'DD Mon YYYY');
  end if;
  return d;
end $function$;
drop trigger if exists trg_guard_time_day_posted on public.hr_time_days;
create trigger trg_guard_time_day_posted before insert or update or delete on public.hr_time_days for each row execute function public.guard_time_day_posted();

-- @chunk
-- A foreman's crew. No pay in it, so it needs Work in Employees, Site Ops or Projects, not
-- the Salaries switch.
create or replace function public.crew_may(p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select auth.uid() is not null and p_company in (select my_company_ids()) and can_write_company(p_company)
     and can_write_app(p_company, '{employees,site,projects}'::text[])
$function$;
revoke all on function public.crew_may(uuid) from public, anon;
grant execute on function public.crew_may(uuid) to authenticated;

create or replace function public.crew_list(p_company uuid, p_date date, p_project uuid default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if not crew_may(p_company) then raise exception 'Your role cannot mark a crew.'; end if;
  return coalesce((select jsonb_agg(to_jsonb(q) order by q.mine desc, q.name) from (
    select e.id, e.name, e.employee_no as no, e.worker_type as type, a.name as agency,
           case when p_project is null then false else
             e.project_id is not distinct from p_project
             or exists (select 1 from hr_time_days x where x.employee_id = e.id and x.project_id = p_project and x.work_date between p_date - 14 and p_date) end as mine,
           sh.start_time as start_at, case when extract(isodow from p_date) = 6 then coalesce(nullif(sh.sat_end_time, ''), sh.end_time) else sh.end_time end as end_at,
           t.kind, to_char(t.time_in, 'HH24:MI') as time_in, to_char(t.time_out, 'HH24:MI') as time_out, t.clock_in is not null as clocked, t.source, t.project_id, pr.name as project
      from hr_employees e
      left join partners a on a.id = e.agency_id
      left join lateral (select c.shift_id from hr_contracts c where c.employee_id = e.id and c.state = 'running'
             and (c.date_start is null or c.date_start <= p_date) and (c.date_end is null or c.date_end >= p_date) order by c.date_start desc nulls last limit 1) c on true
      left join hr_shifts sh on sh.id = coalesce(c.shift_id, e.shift_id)
      left join hr_time_days t on t.employee_id = e.id and t.company_id = e.company_id and t.work_date = p_date
      left join projects pr on pr.id = t.project_id
     where e.company_id = p_company and coalesce(e.is_active, true)
       and (e.worker_type in ('day', 'agency') or e.project_id is not null or t.project_id is not null)) q), '[]'::jsonb);
end $function$;
revoke all on function public.crew_list(uuid, date, uuid) from public, anon;
grant execute on function public.crew_list(uuid, date, uuid) to authenticated;

-- p_rows: [{id, state: present | absent | clear, in: "07:00", out: "16:00"}]
create or replace function public.crew_mark(p_company uuid, p_date date, p_project uuid, p_rows jsonb)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare r jsonb; e hr_employees; t hr_time_days; st text; i time; o time; n int := 0;
begin
  if not crew_may(p_company) then raise exception 'Your role cannot mark a crew.'; end if;
  if p_date is null or p_date > current_date + 1 then raise exception 'That day has not come yet.'; end if;
  if p_date < current_date - 7 and not can_write_app(p_company, '{employees}'::text[]) then raise exception 'A crew can be marked up to a week back. Ask whoever prepares payroll to correct an older day.'; end if;
  if p_project is not null and not exists (select 1 from projects x where x.id = p_project and x.company_id = p_company) then raise exception 'That project belongs to another company.'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    select * into e from hr_employees where id = (r->>'id')::uuid and company_id = p_company;
    if e.id is null then raise exception 'Someone in this list is not in this company any more. Open the screen again.'; end if;
    st := r->>'state';
    select * into t from hr_time_days where company_id = p_company and employee_id = e.id and work_date = p_date for update;
    if st = 'clear' then
      if t.id is null then continue; end if;
      if t.clock_in is null then delete from hr_time_days where id = t.id;
      else update hr_time_days set time_in = clock_in, time_out = clock_out, kind = 'work', edited = false, source = 'clock', project_id = null where id = t.id; end if;
    elsif st = 'absent' then
      insert into hr_time_days(company_id, employee_id, work_date, kind, edited, source, project_id) values (p_company, e.id, p_date, 'absent', true, 'crew', p_project)
      on conflict (company_id, employee_id, work_date) do update set kind = 'absent', time_in = null, time_out = null, edited = true, source = 'crew', project_id = excluded.project_id;
    elsif st = 'present' then
      -- both punches are already there: the clock's times stand and only the project is added
      if t.clock_in is not null and t.clock_out is not null and not coalesce(t.edited, false) then
        update hr_time_days set project_id = p_project where id = t.id;
      else
        if coalesce(r->>'in', '') !~ '^([01]\d|2[0-3]):[0-5]\d$' or coalesce(r->>'out', '') !~ '^([01]\d|2[0-3]):[0-5]\d$' then raise exception 'Give the start and finish time for %.', e.name; end if;
        i := (r->>'in')::time; o := (r->>'out')::time;
        insert into hr_time_days(company_id, employee_id, work_date, kind, time_in, time_out, edited, source, project_id) values (p_company, e.id, p_date, 'work', i, o, true, 'crew', p_project)
        on conflict (company_id, employee_id, work_date) do update set kind = 'work', time_in = excluded.time_in, time_out = excluded.time_out, edited = true, source = 'crew', project_id = excluded.project_id;
      end if;
    else raise exception 'Unknown mark.'; end if;
    n := n + 1;
  end loop;
  return n;
end $function$;
revoke all on function public.crew_mark(uuid, date, uuid, jsonb) from public, anon;
grant execute on function public.crew_mark(uuid, date, uuid, jsonb) to authenticated;
notify pgrst, 'reload schema';

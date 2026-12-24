-- 315: night shifts on the time sheet.
--   * hr_time_days.kind gains 'night' (the night instead of the day, one full day's pay)
--     and 'daynight' (the day, and the night on top).
--   * clock_apply: a punch before 04:00 closes the evening before instead of opening a new
--     day, when the same person punched that evening, at most 14 hours earlier.
-- Safe to run again.
alter table public.hr_time_days drop constraint if exists hr_time_days_kind_check;
alter table public.hr_time_days add constraint hr_time_days_kind_check check (kind in ('work','night','daynight','holiday','leave','absent'));

create or replace function public.clock_apply(p_source uuid, p_from date) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  with emp as (
    select e.id, e.company_id, k.key
      from hr_clock_sources s
      join hr_employees e on e.company_id = any(s.company_ids) and coalesce(e.is_active, true)
      cross join lateral (select distinct person_key(x) as key from unnest(string_to_array(coalesce(e.clock_name, ''), ';') || e.name) x) k
     where s.id = p_source and k.key <> ''
  ), one as (      -- a name two employees of one company share belongs to nobody until a person says
    select key, company_id, (array_agg(id))[1] as id from emp group by key, company_id having count(distinct id) = 1
  ), mine as (     -- both clock names of a person count as one person, from two days back so a night is seen whole
    select o.company_id, o.id as employee_id, p.punched_at,
           min(p.punched_at) over (partition by o.company_id, o.id order by p.punched_at range between interval '14 hours' preceding and current row) as near
      from hr_clock_punches p join one o on o.key = p.person_key
     where p.source_id = p_source and p.punched_at >= p_from - 2
  ), dated as (
    select company_id, employee_id, punched_at,
           case when punched_at::time < time '04:00' and near::date < punched_at::date then punched_at::date - 1 else punched_at::date end as work_date
      from mine
  ), d as (
    select company_id, employee_id, work_date, min(punched_at)::time as tin,
           case when max(punched_at) - min(punched_at) >= interval '10 minutes' then max(punched_at)::time end as tout
      from dated where work_date >= p_from - 1
     group by 1, 2, 3
  )
  insert into hr_time_days as t (company_id, employee_id, work_date, clock_in, clock_out, time_in, time_out)
  select company_id, employee_id, work_date, tin, tout, tin, tout from d
  on conflict (company_id, employee_id, work_date) do update
    set clock_in = excluded.clock_in, clock_out = excluded.clock_out,
        time_in = case when t.edited then t.time_in else excluded.time_in end,
        time_out = case when t.edited then t.time_out else excluded.time_out end,
        kind = case when t.edited then t.kind else 'work' end
    where t.clock_in is distinct from excluded.clock_in or t.clock_out is distinct from excluded.clock_out;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.clock_apply(uuid, date) from public, anon, authenticated;

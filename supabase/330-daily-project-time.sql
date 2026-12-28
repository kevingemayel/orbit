-- Project hours of the day, said by the person before they leave.
--   1. Who fills in their day, and how long before the end of their hours Orbit asks.
--   2. What they save is ordinary timesheets: hours on projects, and the rest on no project (Office).
--   3. A reminder on the bell and the phone when the day is still empty, and on Monday the days
--      of last week that stayed empty, to whoever follows them.
-- This never touches pay. The clock is only read, to propose how long the day was.
-- Safe to run again.

create table if not exists public.time_loggers (
  employee_id uuid primary key references public.hr_employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  minutes_before integer not null default 30 check (minutes_before between 0 and 240),
  ends_at time not null default '17:00',
  tz text not null default 'UTC',
  since date not null default current_date,
  report_to uuid default auth.uid(),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
comment on table public.time_loggers is 'People Orbit asks, before they leave, which projects their day went to. ends_at is used when they have no working hours set.';
create index if not exists time_loggers_company on public.time_loggers(company_id);
alter table public.time_loggers enable row level security;
drop policy if exists time_loggers_r on public.time_loggers;
create policy time_loggers_r on public.time_loggers for select to authenticated
  using (company_id in (select my_company_ids()) and (can_manage_app(company_id, '{projects,employees}'::text[]) or employee_id = any (my_employee_ids())));
revoke all on public.time_loggers from anon, authenticated;
grant select on public.time_loggers to authenticated;

-- What an hour of a person costs a project. Typed by hand, on its own: it is not their pay.
create table if not exists public.time_costs (
  employee_id uuid primary key references public.hr_employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  hour_cost numeric(18,4) not null check (hour_cost >= 0),
  updated_at timestamptz not null default now()
);
comment on table public.time_costs is 'Cost of one logged hour, for project costs only. Never read by pay.';
alter table public.time_costs enable row level security;
drop policy if exists time_costs_r on public.time_costs;
create policy time_costs_r on public.time_costs for select to authenticated
  using (company_id in (select my_company_ids()) and can_see(company_id, 'salaries') and can_see(company_id, 'costs'));
revoke all on public.time_costs from anon, authenticated;
grant select on public.time_costs to authenticated;

create index if not exists timesheets_person_day on public.timesheets(employee_id, work_date);

-- The end of a person's hours on a date, or null on a day off.
create or replace function public.time_day_end(p_employee uuid, p_date date)
returns time language sql stable security definer set search_path to 'public' as $function$
  select case when s.id is null then case when extract(isodow from p_date) < 6 then l.ends_at end
              when position(extract(isodow from p_date)::int::text in coalesce(nullif(s.work_days, ''), '12345')) = 0 then null
              when extract(isodow from p_date) = 6 and nullif(s.sat_end_time, '') is not null then s.sat_end_time::time
              else coalesce(nullif(s.end_time, '')::time, l.ends_at) end
    from time_loggers l join hr_employees e on e.id = l.employee_id
    left join lateral (select k.shift_id from hr_contracts k where k.employee_id = e.id and k.state = 'running' and k.shift_id is not null
        and (k.date_start is null or k.date_start <= p_date) and (k.date_end is null or k.date_end >= p_date) order by k.date_start desc nulls last limit 1) c on true
    left join hr_shifts s on s.id = coalesce(c.shift_id, e.shift_id)
   where l.employee_id = p_employee
$function$;
revoke all on function public.time_day_end(uuid, date) from public, anon, authenticated;

-- Each day of a person: logged, missing (they clocked in and said nothing), blank (a working
-- day with no clock-in and no hours), away, off. Today is never missing before its time.
create or replace function public.time_day_state(p_employee uuid, p_date date)
returns text language sql stable security definer set search_path to 'public' as $function$
  select case when exists (select 1 from timesheets t where t.employee_id = p_employee and t.work_date = p_date and t.hours > 0) then 'done'
              when d.kind in ('leave', 'absent', 'holiday') then 'away'
              when d.time_in is not null or d.time_out is not null or d.kind in ('night', 'daynight') then 'missing'
              when time_day_end(p_employee, p_date) is null then 'off' else 'blank' end
    from (select 1) one left join hr_time_days d on d.employee_id = p_employee and d.work_date = p_date
$function$;
revoke all on function public.time_day_state(uuid, date) from public, anon, authenticated;

-- What the signed-in person needs to fill in a day.
create or replace function public.time_day(p_company uuid, p_date date default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare me uuid; l time_loggers; nowl timestamp; d date; fin time; c hr_time_days; h numeric; prev date;
begin
  if p_company is null or p_company not in (select my_company_ids()) then return jsonb_build_object('on', false); end if;
  me := my_employee_id(p_company);
  select * into l from time_loggers where employee_id = me and is_active;
  if l.employee_id is null then return jsonb_build_object('on', false); end if;
  nowl := now() at time zone l.tz; d := coalesce(p_date, nowl::date);
  if d > nowl::date or d < nowl::date - 31 then raise exception 'Choose a day of the last month.'; end if;
  fin := time_day_end(me, d);
  select * into c from hr_time_days where employee_id = me and work_date = d;
  h := round((extract(epoch from (coalesce(greatest(c.time_out::time, case when d = nowl::date then fin end), fin) - c.time_in::time)) / 900)::numeric) / 4;
  select max(t.work_date) into prev from timesheets t where t.employee_id = me and t.work_date < d and t.work_date > d - 31 and t.hours > 0;
  return jsonb_build_object('on', true, 'date', d, 'today', nowl::date, 'state', time_day_state(me, d),
    'due_in', case when fin is null then null else round(extract(epoch from (nowl::date + fin - make_interval(mins => l.minutes_before) - nowl)) / 60) end,
    'time_in', to_char(c.time_in::time, 'HH24:MI'), 'hours', case when h > 0 and h <= 16 then h end,
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'project_id', t.project_id, 'hours', t.hours, 'name', t.name, 'locked', t.approved or coalesce(t.is_invoiced, false)) order by t.project_id nulls last)
                        from timesheets t where t.employee_id = me and t.work_date = d), '[]'::jsonb),
    'last', coalesce((select jsonb_agg(x) from (select t.project_id, sum(t.hours) as hours from timesheets t where t.employee_id = me and t.work_date = prev group by 1) x), '[]'::jsonb),
    'projects', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'mine', p.user_id = auth.uid()
                             or exists (select 1 from timesheets t where t.employee_id = me and t.project_id = p.id and t.work_date > d - 21)
                             or exists (select 1 from project_tasks k where k.project_id = p.id and k.assignee_id = me and k.completed_at is null and coalesce(k.board_stage, '') <> 'done')) order by p.name)
                        from projects p where p.company_id = p_company and (not my_own_only('projects') or p.user_id is null or p.user_id = auth.uid()) and (p.is_active or exists (select 1 from timesheets t where t.employee_id = me and t.work_date = d and t.project_id = p.id))), '[]'::jsonb),
    'missing', coalesce((select jsonb_agg(g::date order by g) from generate_series(greatest(l.since, nowl::date - 14), nowl::date - 1, interval '1 day') g where time_day_state(me, g::date) = 'missing'), '[]'::jsonb));
end $function$;
revoke all on function public.time_day(uuid, date) from public, anon;
grant execute on function public.time_day(uuid, date) to authenticated;

-- The whole day at once: what is not in the list any more is taken away, except hours already
-- approved or billed. A row with no project is time at the office.
create or replace function public.time_day_save(p_company uuid, p_date date, p_rows jsonb)
returns numeric language plpgsql security definer set search_path to 'public' as $function$
declare me uuid; l time_loggers; r jsonb; tot numeric := 0; keep uuid[] := '{}'; pid uuid; h numeric; rid uuid;
begin
  if p_company is null or p_company not in (select my_company_ids()) then raise exception 'You do not work in this company.'; end if;
  me := my_employee_id(p_company);
  select * into l from time_loggers where employee_id = me and is_active;
  if l.employee_id is null then raise exception 'Your day is not followed here. Log time from Timesheets.'; end if;
  if p_date is null or p_date > (now() at time zone l.tz)::date or p_date < (now() at time zone l.tz)::date - 31 then raise exception 'Choose a day of the last month.'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    h := round((r ->> 'hours')::numeric, 2); pid := nullif(r ->> 'project_id', '')::uuid; rid := nullif(r ->> 'id', '')::uuid;
    if h is null or h <= 0 then continue; end if;
    if pid is not null and not exists (select 1 from projects where id = pid and company_id = p_company) then raise exception 'This project is not in this company.'; end if;
    if rid is not null then
      update timesheets set hours = case when approved or coalesce(is_invoiced, false) then hours else h end,
                            name = case when approved or coalesce(is_invoiced, false) then name else coalesce(nullif(left(btrim(r ->> 'name'), 250), ''), name) end
       where id = rid and employee_id = me and work_date = p_date returning id into rid;
      if rid is null then raise exception 'This line changed in the meantime. Open the day again.'; end if;
    else
      insert into timesheets(company_id, project_id, employee_id, user_id, work_date, hours, name)
      values (p_company, pid, me, auth.uid(), p_date, h, coalesce(nullif(left(btrim(r ->> 'name'), 250), ''), case when pid is null then 'Office' else 'Daily hours' end)) returning id into rid;
    end if;
    keep := keep || rid;
  end loop;
  delete from timesheets where employee_id = me and work_date = p_date and not approved and not coalesce(is_invoiced, false) and id <> all (keep);
  select coalesce(sum(hours), 0) into tot from timesheets where employee_id = me and work_date = p_date;
  if tot > 24 then raise exception 'That is more than 24 hours in one day.'; end if;
  if tot > 0 then update notifications set is_read = true where company_id = p_company and dedupe_key = 'timeday:' || me || ':' || p_date; end if;
  return tot;
end $function$;
revoke all on function public.time_day_save(uuid, date, jsonb) from public, anon;
grant execute on function public.time_day_save(uuid, date, jsonb) to authenticated;

-- Everybody who fills in their day, day by day. Hours and projects only, no pay and no times.
create or replace function public.time_days(p_company uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
begin
  if p_company not in (select my_company_ids()) or not can_manage_app(p_company, '{projects,employees}'::text[]) then raise exception 'Only a manager can see everybody''s days.'; end if;
  if p_to - p_from > 62 then raise exception 'Choose two months at most.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'since', l.since, 'minutes_before', l.minutes_before,
      'days', (select jsonb_object_agg(g::date, jsonb_build_object('s', case when g::date > (now() at time zone l.tz)::date then 'soon' else time_day_state(e.id, g::date) end,
                 'rows', (select jsonb_agg(jsonb_build_object('p', x.project_id, 'h', x.h)) from (select t.project_id, sum(t.hours) h from timesheets t where t.employee_id = e.id and t.work_date = g::date group by 1) x)))
               from generate_series(p_from, p_to, interval '1 day') g)) order by e.name)
    from time_loggers l join hr_employees e on e.id = l.employee_id where l.company_id = p_company and l.is_active), '[]'::jsonb);
end $function$;
revoke all on function public.time_days(uuid, date, date) from public, anon;
grant execute on function public.time_days(uuid, date, date) to authenticated;

-- Who fills in their day: the whole list at once.
create or replace function public.time_loggers_set(p_company uuid, p_people uuid[], p_minutes integer default 30, p_tz text default null)
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare n int;
begin
  if p_company not in (select my_company_ids()) or not can_write_company(p_company) or not can_manage_app(p_company, '{projects,employees}'::text[]) then raise exception 'Your role cannot choose who fills in their day.'; end if;
  if p_tz is not null and not exists (select 1 from pg_timezone_names where name = p_tz) then p_tz := null; end if;
  update time_loggers set is_active = false where company_id = p_company and is_active and employee_id <> all (coalesce(p_people, '{}'));
  insert into time_loggers(employee_id, company_id, minutes_before, tz)
  select e.id, p_company, coalesce(p_minutes, 30), coalesce(p_tz, 'UTC') from hr_employees e where e.company_id = p_company and e.user_id is not null and e.id = any (coalesce(p_people, '{}'))
  on conflict (employee_id) do update set minutes_before = excluded.minutes_before, tz = coalesce(p_tz, time_loggers.tz),
     since = case when time_loggers.is_active then time_loggers.since else current_date end, is_active = true;
  select count(*) into n from time_loggers where company_id = p_company and is_active;
  return n;
end $function$;
revoke all on function public.time_loggers_set(uuid, uuid[], integer, text) from public, anon;
grant execute on function public.time_loggers_set(uuid, uuid[], integer, text) to authenticated;

create or replace function public.time_cost_set(p_company uuid, p_employee uuid, p_cost numeric)
returns void language plpgsql security definer set search_path to 'public' as $function$
begin
  if p_company not in (select my_company_ids()) or not can_write_company(p_company) or not can_see(p_company, 'salaries') or not can_see(p_company, 'costs') then raise exception 'Your role cannot set what an hour costs.'; end if;
  if not exists (select 1 from hr_employees where id = p_employee and company_id = p_company) then raise exception 'This person is not in this company.'; end if;
  if p_cost is null then delete from time_costs where employee_id = p_employee; return; end if;
  insert into time_costs(employee_id, company_id, hour_cost) values (p_employee, p_company, p_cost)
  on conflict (employee_id) do update set hour_cost = excluded.hour_cost, updated_at = now();
end $function$;
revoke all on function public.time_cost_set(uuid, uuid, numeric) from public, anon;
grant execute on function public.time_cost_set(uuid, uuid, numeric) to authenticated;

-- Logged hours in money, per project and never per person. Hours of a period where the person's
-- payslip was already split over projects are left out, so nothing is counted twice.
create or replace function public.project_time_cost(p_company uuid, p_project uuid default null)
returns table(project_id uuid, amount numeric) language sql stable security definer set search_path to 'public' as $function$
  select t.project_id, sum(t.hours * k.hour_cost) from timesheets t join time_costs k on k.employee_id = t.employee_id
   where t.company_id = p_company and t.project_id is not null and (p_project is null or t.project_id = p_project)
     and p_company in (select my_company_ids()) and p_company not in (select my_cost_closed_ids()) and can_see(p_company, 'costs')
     and not exists (select 1 from hr_payslips s join hr_payslip_projects x on x.payslip_id = s.id
                      where s.employee_id = t.employee_id and s.state in ('confirmed', 'paid') and t.work_date between s.date_from and s.date_to)
   group by 1
$function$;
revoke all on function public.project_time_cost(uuid, uuid) from public, anon;
grant execute on function public.project_time_cost(uuid, uuid) to authenticated;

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
  )
  select z.project_id, z.kind, z.cost_code_id, z.cur, round(sum(z.amt), 2) from z
   group by 1, 2, 3, 4 having abs(sum(z.amt)) >= 0.05
$function$;

-- Every ten minutes: ask whoever is about to leave, and on Monday morning say who left days empty.
create or replace function public.time_day_tick()
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare l record; nowl timestamp; fin time; n int := 0; m int;
begin
  for l in select t.*, e.user_id, e.name from time_loggers t join hr_employees e on e.id = t.employee_id where t.is_active and e.is_active and e.user_id is not null loop
    nowl := now() at time zone l.tz; fin := time_day_end(l.employee_id, nowl::date);
    if fin is null or nowl::date < l.since or nowl::time < fin - make_interval(mins => l.minutes_before) or nowl::time > fin + interval '1 hour' then continue; end if;
    if time_day_state(l.employee_id, nowl::date) not in ('missing', 'blank') then continue; end if;
    insert into notifications(company_id, user_id, employee_id, kind, title, body, link_action, actor_name, dedupe_key)
    values (l.company_id, l.user_id, l.employee_id, 'reminder', 'Before you leave: your hours by project', 'Say which projects today went to. It takes a minute.', 'time.day', 'Orbit', 'timeday:' || l.employee_id || ':' || nowl::date)
    on conflict (company_id, dedupe_key) where dedupe_key is not null do nothing;
    get diagnostics m = row_count; n := n + m;
  end loop;
  insert into notifications(company_id, user_id, kind, title, body, link_action, actor_name, dedupe_key)
  select z.company_id, z.report_to, 'reminder',
         case when sum(z.miss) = 0 then 'Project hours last week: everybody filled in' else 'Project hours last week: ' || sum(z.miss) || case when sum(z.miss) = 1 then ' day' else ' days' end || ' not filled in' end,
         left(string_agg(z.name || ': ' || case when z.miss = 0 then 'complete' else z.list end, '. ' order by z.miss desc, z.name), 400), 'ts.daily', 'Orbit',
         'timeweek:' || z.report_to || ':' || z.wk
    from (select t.company_id, t.report_to, e.name, date_trunc('week', now() at time zone t.tz)::date as wk, count(g) filter (where s.st = 'missing') as miss,
                 string_agg(to_char(g, 'Dy DD Mon'), ', ' order by g) filter (where s.st = 'missing') as list
            from time_loggers t join hr_employees e on e.id = t.employee_id
            cross join lateral generate_series(greatest(t.since, date_trunc('week', now() at time zone t.tz)::date - 7), date_trunc('week', now() at time zone t.tz)::date - 1, interval '1 day') g
            cross join lateral (select time_day_state(t.employee_id, g::date) as st) s
           where t.is_active and e.is_active and t.report_to is not null
             and extract(isodow from now() at time zone t.tz) = 1 and (now() at time zone t.tz)::time between '08:00' and '09:00'
           group by 1, 2, 3, 4) z
   group by z.company_id, z.report_to, z.wk
  on conflict (company_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics m = row_count;
  return n + m;
end $function$;
revoke all on function public.time_day_tick() from public, anon, authenticated;

select cron.schedule('time-day-ask', '*/10 * * * *', 'select public.time_day_tick()');

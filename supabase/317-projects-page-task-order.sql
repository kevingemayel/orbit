-- ============================================================================
--  317  Projects page figures, and the order of tasks in a list
--
--  proj_overview   one row per project with its task counts, late tasks, hours
--                  and last activity, so the Projects page asks one question
--                  instead of reading every task and timesheet in the company.
--  task_reorder    saves the order of the tasks a person dragged, and the list
--                  the dragged task landed in, in one step: either all of it is
--                  saved or none of it.
--
--  Both run as the signed-in person (security invoker), so row-level security
--  decides what is counted and what may be moved. Adds two functions
--  and nothing else; no data is touched. Safe to run again.
-- ============================================================================
create or replace function public.proj_overview(p_company uuid)
returns table (project_id uuid, tasks integer, done integer, late integer, hours numeric, last_at timestamptz)
language sql stable security invoker set search_path to 'public' as $$
  with t as (
    select k.project_id,
           count(*)::int as tasks,
           (count(*) filter (where k.board_stage = 'done' or k.completed_at is not null))::int as done,
           (count(*) filter (where k.board_stage is distinct from 'done' and k.completed_at is null
                               and k.date_deadline < current_date))::int as late
      from project_tasks k
     where k.company_id = p_company and k.project_id is not null and k.parent_task_id is null
     group by 1
  ), h as (
    select s.project_id, sum(s.hours) as hours, max(s.work_date)::timestamptz as at
      from timesheets s where s.company_id = p_company and s.project_id is not null group by 1
  ), a as (
    select x.project_id, max(x.at) as at from (
      select k.project_id, greatest(k.created_at, k.completed_at) as at from project_tasks k where k.company_id = p_company
      union all
      select c.project_id, c.created_at from task_comments c where c.company_id = p_company
      union all
      select v.project_id, v.created_at from task_activity v where v.company_id = p_company
    ) x where x.project_id is not null group by 1
  )
  select p.id, coalesce(t.tasks, 0), coalesce(t.done, 0), coalesce(t.late, 0), coalesce(h.hours, 0), greatest(a.at, h.at)
    from projects p
    left join t on t.project_id = p.id
    left join h on h.project_id = p.id
    left join a on a.project_id = p.id
   where p.company_id = p_company
$$;

-- p_ids and p_orders run in step: the task and its new place. p_moved is the task
-- that changed list, p_stage the list it is now in (null = no list).
create or replace function public.task_reorder(p_ids uuid[], p_orders integer[], p_moved uuid default null, p_stage uuid default null)
returns integer language plpgsql security invoker set search_path to 'public' as $$
declare
  n integer := 0;
  m integer := 0;
begin
  if coalesce(array_length(p_ids, 1), 0) <> coalesce(array_length(p_orders, 1), 0) then
    raise exception 'The tasks and their places do not match';
  end if;
  if coalesce(array_length(p_ids, 1), 0) > 5000 then
    raise exception 'Too many tasks to put in order at once';
  end if;
  if p_moved is not null and p_stage is not null and not exists (
       select 1 from project_tasks t join task_stages s on s.id = p_stage and s.project_id = t.project_id where t.id = p_moved) then
    raise exception 'That list belongs to another project';
  end if;
  update project_tasks t
     set sort_order = x.o,
         stage_id = case when t.id = p_moved then p_stage else t.stage_id end
    from unnest(p_ids, p_orders) as x(id, o)
   where t.id = x.id
     and (t.sort_order is distinct from x.o or (t.id = p_moved and t.stage_id is distinct from p_stage));
  get diagnostics n = row_count;
  -- a move the person has no right to make changes nothing: say so instead of looking saved
  select count(*) into m from project_tasks t join unnest(p_ids, p_orders) as x(id, o) on x.id = t.id and t.sort_order = x.o;
  if m < coalesce(array_length(p_ids, 1), 0) then
    raise exception 'You do not have permission to move this task' using errcode = '42501';
  end if;
  return n;
end $$;

revoke all on function public.proj_overview(uuid) from public, anon;
revoke all on function public.task_reorder(uuid[], integer[], uuid, uuid) from public, anon;
grant execute on function public.proj_overview(uuid) to authenticated, service_role;
grant execute on function public.task_reorder(uuid[], integer[], uuid, uuid) to authenticated, service_role;

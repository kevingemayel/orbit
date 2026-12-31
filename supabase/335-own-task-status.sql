-- 335: people who can only view Projects may change the status of a task assigned to them.
--
-- Migration 300 let them comment. Changing anything else on a task, or the status of
-- somebody else's task, still needs Own or more. The row policies on project_tasks stay
-- as they are: this function is the only way in, and it writes the status and nothing else.

create or replace function public.task_set_status(p_task uuid, p_stage text)
returns uuid language plpgsql security definer set search_path to 'public' as $$
declare t public.project_tasks;
begin
  if p_stage is null or p_stage not in ('backlog', 'todo', 'in_progress', 'review', 'done') then
    raise exception 'Unknown task status';
  end if;
  select * into t from public.project_tasks where id = p_task for update;
  if t.id is null
     or not (t.company_id in (select public.my_view_company_ids('{projects}'::text[])))
     or not (public.can_write_app(t.company_id, '{projects}'::text[])
             or coalesce(t.assignee_id = any(public.my_employee_ids()), false)) then
    raise exception 'You can change the status only of tasks assigned to you' using errcode = '42501';
  end if;
  update public.project_tasks
     set board_stage = p_stage,
         completed_at = case when p_stage = 'done' then coalesce(t.completed_at, now()) end
   where id = p_task;
  return p_task;
end $$;
revoke all on function public.task_set_status(uuid, text) from public, anon;
grant execute on function public.task_set_status(uuid, text) to authenticated;

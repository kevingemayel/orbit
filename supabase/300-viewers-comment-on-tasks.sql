-- 300: people who can only view Projects may comment on its tasks (Kevin, 2026-12-22).
--
-- A comment does not change the task, so View on Projects is now enough to add one,
-- on a task of that company and only under the person's own login. Creating or
-- changing tasks, and editing or deleting comments, still need Own or more.
-- If the role gates are generated again, run this file after them: it widens rg_ins.

create or replace function public.can_comment_task(p_company uuid, p_task uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select p_company in (select public.my_view_company_ids('{projects}'::text[]))
     and exists (select 1 from public.project_tasks t where t.id = p_task and t.company_id = p_company)
$$;
revoke all on function public.can_comment_task(uuid, uuid) from public, anon;
grant execute on function public.can_comment_task(uuid, uuid) to authenticated;

drop policy if exists rg_ins on public.task_comments;
create policy rg_ins on public.task_comments as restrictive for insert to authenticated
  with check (
    public.can_write_app(company_id, '{projects,site,service,employees,crm,documents,plot}'::text[])
    or (author_id = auth.uid() and public.can_comment_task(company_id, task_id))
  );

-- a role that writes nowhere at all has no other permissive rule to pass
drop policy if exists task_comments_view on public.task_comments;
create policy task_comments_view on public.task_comments for insert to authenticated
  with check (author_id = auth.uid() and public.can_comment_task(company_id, task_id));

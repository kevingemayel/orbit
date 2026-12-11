-- 259: task history, recorded by the database.
-- Every change to a project task (status, task list, assignee, dates, priority, estimate, sprint,
-- blocked by, labels, name, description) and every file attached to or removed from a
-- task is written to task_activity, whichever screen made it (task page, board drag,
-- Gantt, list inline edit, auto-reschedule). The task page shows these lines mixed with
-- comments in one stream, ActiveCollab style.
-- Who: profiles.full_name, else the signed-in email, else 'System'.

alter table public.task_activity add column if not exists field text;
alter table public.task_activity add column if not exists old_value text;
alter table public.task_activity add column if not exists new_value text;
create index if not exists idx_task_activity_task on public.task_activity(task_id, created_at);

create or replace function public.task_actor_name()
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select nullif(btrim(p.full_name), '') from public.profiles p where p.id = auth.uid()),
    nullif(nullif(current_setting('request.jwt.claims', true), '')::json->>'email', ''),
    'System');
$$;

create or replace function public.task_history_row()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text;
begin
  begin
    who := public.task_actor_name();
    if TG_OP = 'INSERT' then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field)
      values (new.company_id, new.id, new.project_id, who, 'created', coalesce(new.name, ''), 'created');
      return new;
    end if;

    if new.name is distinct from old.name then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'renamed', '', 'name', old.name, new.name);
    end if;
    if coalesce(new.description, '') is distinct from coalesce(old.description, '') then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field)
      values (new.company_id, new.id, new.project_id, who, 'edited the description', '', 'description');
    end if;
    if coalesce(new.board_stage, '') is distinct from coalesce(old.board_stage, '') then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who,
              case when new.board_stage = 'done' then 'completed'
                   when old.board_stage = 'done' then 'reopened' else 'moved' end,
              '', 'status', old.board_stage, new.board_stage);
    end if;
    if new.stage_id is distinct from old.stage_id then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'moved it to another list', '', 'list',
              (select s.name from task_stages s where s.id = old.stage_id),
              (select s.name from task_stages s where s.id = new.stage_id));
    end if;
    if new.assignee_id is distinct from old.assignee_id then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the assignee', '', 'assignee',
              (select e.name from hr_employees e where e.id = old.assignee_id),
              (select e.name from hr_employees e where e.id = new.assignee_id));
    end if;
    if new.priority is distinct from old.priority then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the priority', '', 'priority', old.priority, new.priority);
    end if;
    if new.date_start is distinct from old.date_start then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the start date', '', 'date_start', old.date_start::text, new.date_start::text);
    end if;
    if new.date_deadline is distinct from old.date_deadline then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the due date', '', 'date_deadline', old.date_deadline::text, new.date_deadline::text);
    end if;
    if new.planned_hours is distinct from old.planned_hours then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the estimate', '', 'planned_hours', old.planned_hours::text, new.planned_hours::text);
    end if;
    if coalesce(new.points, 0) is distinct from coalesce(old.points, 0) then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the points', '', 'points', old.points::text, new.points::text);
    end if;
    if new.sprint_id is distinct from old.sprint_id then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the sprint', '', 'sprint',
              (select s.name from sprints s where s.id = old.sprint_id),
              (select s.name from sprints s where s.id = new.sprint_id));
    end if;
    if new.blocked_by is distinct from old.blocked_by then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed what blocks it', '', 'blocked_by',
              (select b.name from project_tasks b where b.id = old.blocked_by),
              (select b.name from project_tasks b where b.id = new.blocked_by));
    end if;
    if coalesce(new.labels, '{}') is distinct from coalesce(old.labels, '{}') then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'changed the labels', '', 'labels',
              array_to_string(old.labels, ', '), array_to_string(new.labels, ', '));
    end if;
    if new.project_id is distinct from old.project_id then
      insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, old_value, new_value)
      values (new.company_id, new.id, new.project_id, who, 'moved it to another project', '', 'project',
              (select p.name from projects p where p.id = old.project_id),
              (select p.name from projects p where p.id = new.project_id));
    end if;
  exception when others then
    -- history must never block the edit itself
    null;
  end;
  return new;
end; $$;

drop trigger if exists trg_task_history on public.project_tasks;
create trigger trg_task_history after insert or update on public.project_tasks
  for each row execute function public.task_history_row();

-- Files attached to / removed from a task (entity 'task'; comment files are shown on the comment).
create or replace function public.task_media_history()
returns trigger language plpgsql security definer set search_path = public as $$
declare r record; fname text; v_task uuid;
begin
  begin
    if TG_OP = 'DELETE' then r := old; else r := new; end if;
    if r.entity <> 'task' or r.entity_id is null then return null; end if;
    -- an update only counts when a draft file is attached to its saved task
    if TG_OP = 'UPDATE' and old.entity_id is not distinct from new.entity_id then return null; end if;
    select t.id into v_task from project_tasks t where t.id = r.entity_id;
    if v_task is null then return null; end if;
    fname := coalesce(nullif(btrim(r.caption), ''), regexp_replace(r.path, '^.*/', ''));
    insert into task_activity(company_id, task_id, project_id, actor_name, verb, detail, field, new_value, old_value)
    select t.company_id, t.id, t.project_id, public.task_actor_name(),
           case when TG_OP = 'DELETE' then 'removed a file' else 'attached a file' end, '', 'attachment',
           case when TG_OP = 'DELETE' then null else fname end,
           case when TG_OP = 'DELETE' then fname else null end
      from project_tasks t where t.id = v_task;
  exception when others then null;
  end;
  return null;
end; $$;

drop trigger if exists trg_task_media_history on public.media;
create trigger trg_task_media_history after insert or update of entity_id or delete on public.media
  for each row execute function public.task_media_history();

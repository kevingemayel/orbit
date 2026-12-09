-- 256: project collaboration - personal notifications, live updates, favourite projects
-- ---------------------------------------------------------------------------
-- 1. Notifications aimed at one person (assignment, @mention, comment on a task
--    you follow) were stored with employee_id only. The bell showed every row
--    with user_id null to EVERYONE in the company, so a mention of one person
--    reached all staff, and "Mark all read" cleared it for all of them.
--    Fix: an employee-targeted row gets that employee's login (user_id) on
--    insert, and a row aimed at an employee with no login stays out of the
--    shared feed (the app reads user_id = me OR a true broadcast).
-- 2. Read and update are restricted to your own rows plus broadcasts.
-- 3. notifications joins the realtime publication so the bell updates live.
-- 4. project_favorites: per-login starred projects (Projects page "Favourites").
-- ---------------------------------------------------------------------------

create or replace function public.notif_fill_user()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if new.user_id is null and new.employee_id is not null then
    select e.user_id into new.user_id
      from public.hr_employees e
     where e.id = new.employee_id and e.company_id = new.company_id;
  end if;
  return new;
end;
$function$;
revoke all on function public.notif_fill_user() from public, anon;

drop trigger if exists trg_notif_fill_user on public.notifications;
create trigger trg_notif_fill_user before insert on public.notifications
  for each row execute function public.notif_fill_user();

-- backfill rows already written for a linked employee
update public.notifications n
   set user_id = e.user_id
  from public.hr_employees e
 where n.user_id is null and n.employee_id = e.id and e.user_id is not null;

-- your own rows, or a broadcast (no person named at all)
drop policy if exists notifications_mine_r on public.notifications;
create policy notifications_mine_r on public.notifications as restrictive for select
  using (user_id = auth.uid() or (user_id is null and employee_id is null));
drop policy if exists notifications_mine_u on public.notifications;
create policy notifications_mine_u on public.notifications as restrictive for update
  using (user_id = auth.uid() or (user_id is null and employee_id is null));

do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'notifications') then
    execute 'alter publication supabase_realtime add table public.notifications';
  end if;
end $$;

create table if not exists public.project_favorites (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  unique (user_id, project_id)
);
create index if not exists project_favorites_company on public.project_favorites(company_id, user_id);
alter table public.project_favorites enable row level security;
drop policy if exists project_favorites_own on public.project_favorites;
create policy project_favorites_own on public.project_favorites for all
  using (user_id = auth.uid() and company_id in (select public.my_company_ids()))
  with check (user_id = auth.uid() and company_id in (select public.my_company_ids()));
grant select, insert, delete on public.project_favorites to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Auto rescheduling: when a task's due date moves, every open task that is
--    blocked by it moves by the same number of days (start and due), and that
--    cascades down the chain. Runs as the caller, so RLS still decides which
--    rows may change. Completed tasks never move. Depth guard stops a loop.
-- ---------------------------------------------------------------------------
create or replace function public.task_auto_reschedule()
returns trigger
language plpgsql
set search_path to 'public'
as $function$
declare
  delta int;
begin
  if pg_trigger_depth() > 40 then return new; end if;
  if new.date_deadline is null or old.date_deadline is null or new.date_deadline = old.date_deadline then
    return new;
  end if;
  delta := new.date_deadline - old.date_deadline;
  update public.project_tasks d
     set date_start    = case when d.date_start    is null then null else d.date_start    + delta end,
         date_deadline = case when d.date_deadline is null then null else d.date_deadline + delta end
   where d.blocked_by = new.id
     and d.id <> new.id
     and coalesce(d.board_stage, '') <> 'done'
     and (d.date_start is not null or d.date_deadline is not null);
  return new;
end;
$function$;

drop trigger if exists trg_task_auto_reschedule on public.project_tasks;
create trigger trg_task_auto_reschedule after update of date_deadline on public.project_tasks
  for each row execute function public.task_auto_reschedule();

-- 6. Weekly capacity per person, for the Workload view (hours per week).
alter table public.hr_employees add column if not exists capacity_hours numeric;
comment on column public.hr_employees.capacity_hours is 'Hours per week this person can be planned for; empty = 40';

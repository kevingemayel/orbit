-- 257: Ask inbox - staff ask the organisation's administrators for help
-- ---------------------------------------------------------------------------
-- Anyone in a company can post a request ("enter this PO", "how do I ...").
-- Each person sees only their own requests. The organisation's administrators
-- (owner / admin / a full-access or role-managing role, not limited to some
-- companies) see every request in the companies they belong to, reply, and
-- mark requests done. An administrator may also post a reply labelled as
-- their assistant, which is how a Claude session working for the owner
-- answers: nothing here calls an AI, and no background job exists. A person
-- reads the queue and answers on their own schedule.
--
-- Isolation: every row carries company_id, read through my_company_ids();
-- requester rows are private to the requester. Platform admins get no extra
-- view: the inbox belongs to the organisation's own administrators.
-- All writes go through SECURITY DEFINER functions that stamp the author from
-- the token, so a client cannot post as someone else or set a status it may
-- not. Both tables carry the audit_row trigger, and every status change also
-- leaves a line in the conversation saying who did it.
-- ---------------------------------------------------------------------------

create table if not exists public.ask_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  requester_id uuid not null,
  requester_name text not null default '',
  subject text not null default '',
  kind text not null default 'data_entry' check (kind in ('data_entry', 'how_to', 'other')),
  status text not null default 'open' check (status in ('open', 'answered', 'done')),
  last_message_at timestamptz not null default now(),
  last_author_kind text not null default 'requester',
  closed_by uuid,
  closed_by_name text,
  closed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists ask_requests_company on public.ask_requests(company_id, status, last_message_at desc);
create index if not exists ask_requests_requester on public.ask_requests(requester_id, last_message_at desc);

create table if not exists public.ask_messages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  request_id uuid not null references public.ask_requests(id) on delete cascade,
  author_id uuid,
  author_name text not null default '',
  -- requester: the person who asked; admin: an administrator replying;
  -- assistant: a reply an administrator's assistant (Claude) posted for them;
  -- event: a status change, written by the functions below
  author_kind text not null check (author_kind in ('requester', 'admin', 'assistant', 'event')),
  body text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists ask_messages_request on public.ask_messages(request_id, created_at);

-- ---- helpers (definer: they read org_members / roles, which carry their own RLS)
create or replace function public.ask_manager_ids(p_company uuid)
returns setof uuid
language sql
stable
security definer
set search_path to 'public'
as $function$
  select distinct m.user_id
    from public.companies c
    join public.org_members m on m.org_id = c.org_id
   where c.id = p_company
     and m.user_id is not null
     and coalesce(m.status, 'active') = 'active'
     and (m.expires_at is null or m.expires_at > now())
     and (m.company_ids is null or array_length(m.company_ids, 1) is null)
     and (m.role in ('owner', 'admin') or coalesce((
           select r.full_access or r.can_manage_roles from public.roles r
            where r.slug = m.role and (r.org_id = m.org_id or r.org_id is null)
            order by (r.org_id is not null) desc limit 1), false))
$function$;
revoke all on function public.ask_manager_ids(uuid) from public, anon, authenticated;

create or replace function public.ask_is_manager(p_company uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select auth.uid() is not null
     and p_company in (select public.my_company_ids())
     and auth.uid() in (select public.ask_manager_ids(p_company))
$function$;
revoke all on function public.ask_is_manager(uuid) from public, anon;
grant execute on function public.ask_is_manager(uuid) to authenticated;

create or replace function public.ask_can_see(p_request uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select exists (select 1 from public.ask_requests r
                  where r.id = p_request
                    and r.company_id in (select public.my_company_ids())
                    and (r.requester_id = auth.uid() or public.ask_is_manager(r.company_id)))
$function$;
revoke all on function public.ask_can_see(uuid) from public, anon;
grant execute on function public.ask_can_see(uuid) to authenticated;

create or replace function public.ask_person_name(p_user uuid, p_company uuid)
returns text
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce(
    (select nullif(trim(e.name), '') from public.hr_employees e where e.user_id = p_user and e.company_id = p_company limit 1),
    (select nullif(trim(p.full_name), '') from public.profiles p where p.id = p_user),
    (select u.email from auth.users u where u.id = p_user),
    'Someone')
$function$;
revoke all on function public.ask_person_name(uuid, uuid) from public, anon, authenticated;

-- ---- row level security: read only; every write goes through the functions
alter table public.ask_requests enable row level security;
alter table public.ask_messages enable row level security;
drop policy if exists ask_requests_r on public.ask_requests;
create policy ask_requests_r on public.ask_requests for select
  using (company_id in (select public.my_company_ids())
         and (requester_id = auth.uid() or public.ask_is_manager(company_id)));
drop policy if exists ask_messages_r on public.ask_messages;
create policy ask_messages_r on public.ask_messages for select
  using (company_id in (select public.my_company_ids()) and public.ask_can_see(request_id));
revoke insert, update, delete on public.ask_requests from anon, authenticated;
revoke insert, update, delete on public.ask_messages from anon, authenticated;
grant select on public.ask_requests to authenticated;
grant select on public.ask_messages to authenticated;

-- attachments on a request (media entity 'ask') are as private as the request:
-- the row and the file behind it
drop policy if exists media_ask_private on public.media;
create policy media_ask_private on public.media as restrictive for all
  using (entity is distinct from 'ask' or public.ask_can_see(entity_id))
  with check (entity is distinct from 'ask' or public.ask_can_see(entity_id));

create or replace function public.media_visible(p_path text)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select exists (select 1 from public.media m
                  where m.path = p_path
                    and m.company_id is not null
                    and m.company_id in (select public.my_company_ids())
                    and (m.entity is distinct from 'ask' or public.ask_can_see(m.entity_id)));
$function$;

-- ---- audit trail
drop trigger if exists trg_audit on public.ask_requests;
create trigger trg_audit after insert or update or delete on public.ask_requests for each row execute function public.audit_row();
drop trigger if exists trg_audit on public.ask_messages;
create trigger trg_audit after insert or update or delete on public.ask_messages for each row execute function public.audit_row();

-- ---- notify: a bell alert for one person
create or replace function public.ask_notify(p_company uuid, p_user uuid, p_request uuid, p_title text, p_body text, p_actor text)
returns void
language sql
security definer
set search_path to 'public'
as $function$
  insert into public.notifications(company_id, user_id, kind, title, body, link_action, link_id, actor_name)
  select p_company, p_user, 'ask', left(p_title, 200), left(coalesce(p_body, ''), 160), 'ask.inbox', p_request, coalesce(p_actor, '')
   where p_user is not null and p_user is distinct from auth.uid()
$function$;
revoke all on function public.ask_notify(uuid, uuid, uuid, text, text, text) from public, anon, authenticated;

-- ---- create a request
create or replace function public.ask_create(p_company uuid, p_subject text, p_kind text, p_body text)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  uid uuid := auth.uid();
  nm text;
  rid uuid;
  subj text := left(trim(coalesce(p_subject, '')), 200);
  txt text := left(trim(coalesce(p_body, '')), 20000);
  mgr uuid;
begin
  if uid is null then raise exception 'Sign in to ask for help.'; end if;
  if p_company is null or p_company not in (select public.my_company_ids()) then
    raise exception 'You are not a member of this company.';
  end if;
  if subj = '' then raise exception 'Give the request a short title.'; end if;
  if p_kind not in ('data_entry', 'how_to', 'other') then raise exception 'Unknown kind of request.'; end if;
  nm := public.ask_person_name(uid, p_company);
  insert into public.ask_requests(company_id, requester_id, requester_name, subject, kind)
  values (p_company, uid, nm, subj, p_kind) returning id into rid;
  if txt <> '' then
    insert into public.ask_messages(company_id, request_id, author_id, author_name, author_kind, body)
    values (p_company, rid, uid, nm, 'requester', txt);
  end if;
  for mgr in select public.ask_manager_ids(p_company) loop
    perform public.ask_notify(p_company, mgr, rid, 'New request from ' || nm, subj, nm);
  end loop;
  return rid;
end;
$function$;
revoke all on function public.ask_create(uuid, text, text, text) from public, anon;
grant execute on function public.ask_create(uuid, text, text, text) to authenticated;

-- ---- post a message in a request
-- The requester's message reopens it. An administrator's reply marks it
-- answered and alerts the requester. p_as_assistant labels the reply as one
-- the administrator's assistant posted for them; only an administrator may.
create or replace function public.ask_post(p_request uuid, p_body text, p_as_assistant boolean default false)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  uid uuid := auth.uid();
  r public.ask_requests;
  mgr boolean;
  v_kind text;
  nm text;
  txt text := left(trim(coalesce(p_body, '')), 20000);
  mid uuid;
  m uuid;
begin
  if uid is null then raise exception 'Sign in to reply.'; end if;
  select * into r from public.ask_requests where id = p_request for update;
  if r.id is null or not public.ask_can_see(r.id) then raise exception 'Request not found.'; end if;
  if txt = '' then raise exception 'Write something first.'; end if;
  mgr := public.ask_is_manager(r.company_id);
  if coalesce(p_as_assistant, false) and not mgr then
    raise exception 'Only an administrator can post an assistant reply.';
  end if;
  nm := public.ask_person_name(uid, r.company_id);
  if coalesce(p_as_assistant, false) then v_kind := 'assistant';
  elsif r.requester_id = uid then v_kind := 'requester';
  else v_kind := 'admin';
  end if;
  insert into public.ask_messages(company_id, request_id, author_id, author_name, author_kind, body)
  values (r.company_id, r.id, uid, nm, v_kind, txt) returning id into mid;
  update public.ask_requests
     set status = case when v_kind = 'requester' then 'open' else 'answered' end,
         last_message_at = now(), last_author_kind = v_kind,
         closed_by = null, closed_by_name = null, closed_at = null
   where id = r.id;
  if v_kind = 'requester' then
    for m in select public.ask_manager_ids(r.company_id) loop
      perform public.ask_notify(r.company_id, m, r.id, nm || ' replied: ' || r.subject, txt, nm);
    end loop;
  else
    perform public.ask_notify(r.company_id, r.requester_id, r.id,
      case when v_kind = 'assistant' then 'Assistant reply: ' else 'Reply: ' end || r.subject, txt,
      case when v_kind = 'assistant' then 'Assistant for ' || nm else nm end);
  end if;
  return mid;
end;
$function$;
revoke all on function public.ask_post(uuid, text, boolean) from public, anon;
grant execute on function public.ask_post(uuid, text, boolean) to authenticated;

-- ---- change status: done, or reopen
-- An administrator may set any status; the requester may close their own
-- request or reopen it.
create or replace function public.ask_set_status(p_request uuid, p_status text)
returns text
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  uid uuid := auth.uid();
  r public.ask_requests;
  mgr boolean;
  nm text;
begin
  if uid is null then raise exception 'Sign in first.'; end if;
  if p_status not in ('open', 'done') then raise exception 'Unknown status.'; end if;
  select * into r from public.ask_requests where id = p_request for update;
  if r.id is null or not public.ask_can_see(r.id) then raise exception 'Request not found.'; end if;
  if r.status = p_status then return r.status; end if;
  mgr := public.ask_is_manager(r.company_id);
  if not mgr and r.requester_id <> uid then raise exception 'Not yours to change.'; end if;
  nm := public.ask_person_name(uid, r.company_id);
  update public.ask_requests
     set status = p_status,
         closed_by = case when p_status = 'done' then uid end,
         closed_by_name = case when p_status = 'done' then nm end,
         closed_at = case when p_status = 'done' then now() end,
         last_message_at = now()
   where id = r.id;
  insert into public.ask_messages(company_id, request_id, author_id, author_name, author_kind, body)
  values (r.company_id, r.id, uid, nm, 'event', case when p_status = 'done' then 'Marked done' else 'Reopened' end);
  if p_status = 'done' and r.requester_id <> uid then
    perform public.ask_notify(r.company_id, r.requester_id, r.id, 'Done: ' || r.subject, 'Marked done by ' || nm, nm);
  end if;
  return p_status;
end;
$function$;
revoke all on function public.ask_set_status(uuid, text) from public, anon;
grant execute on function public.ask_set_status(uuid, text) to authenticated;

-- ---- the queue, for an administrator (or their assistant) working the inbox
-- Every request the caller manages that is waiting on an administrator
-- (status open), or all statuses when p_all, newest activity first, with the
-- whole conversation and the names of any attached files.
create or replace function public.ask_queue(p_all boolean default false)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(x order by x->>'last_message_at'), '[]'::jsonb) from (
    select jsonb_build_object(
      'id', r.id, 'company', c.name, 'company_id', r.company_id,
      'requester', r.requester_name, 'subject', r.subject, 'kind', r.kind,
      'status', r.status, 'created_at', r.created_at, 'last_message_at', r.last_message_at,
      'messages', coalesce((select jsonb_agg(jsonb_build_object('at', m.created_at, 'by', m.author_name, 'as', m.author_kind, 'text', m.body) order by m.created_at)
                              from public.ask_messages m where m.request_id = r.id), '[]'::jsonb),
      'files', coalesce((select jsonb_agg(jsonb_build_object('name', md.caption, 'kind', md.kind, 'path', md.path))
                           from public.media md where md.entity = 'ask' and md.entity_id = r.id), '[]'::jsonb)) x
      from public.ask_requests r
      join public.companies c on c.id = r.company_id
     where public.ask_is_manager(r.company_id)
       and (p_all or r.status = 'open')
  ) q
$function$;
revoke all on function public.ask_queue(boolean) from public, anon;
grant execute on function public.ask_queue(boolean) to authenticated;

-- the bell updates live; so does an open conversation
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ask_messages') then
      execute 'alter publication supabase_realtime add table public.ask_messages';
    end if;
  end if;
end $$;

select 'ask inbox ready' as done;

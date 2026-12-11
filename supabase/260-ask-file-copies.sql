-- 260: Ask inbox - a readable copy of every attached file
-- ---------------------------------------------------------------------------
-- Ask attachments live in Storage, which the administrator's assistant (a
-- Claude session working the queue through the database) cannot read. So each
-- file attached to an Ask request is also kept here as bytes, and the queue
-- can hand it back. Only Ask files, at most 15 MB each.
--
-- Writes: ask_file_keep, by someone who can see the request (the requester when
-- they attach, or an administrator's browser filling in a missing copy).
-- Reads: ask_file_get, by an administrator of that company only. The table has
-- RLS on and no policies, so nothing reaches it except these two functions.
-- Deleting the media row (the file) deletes the copy.
-- ---------------------------------------------------------------------------

create table if not exists public.ask_file_copies (
  media_id uuid primary key references public.media(id) on delete cascade,
  request_id uuid not null references public.ask_requests(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null default '',
  mime text,
  bytes integer not null,
  content bytea not null,
  created_by uuid,
  created_at timestamptz not null default now()
);
alter table public.ask_file_copies enable row level security;
revoke all on public.ask_file_copies from anon, authenticated;

create or replace function public.ask_file_keep(p_media uuid, p_b64 text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare md record; r record; bin bytea;
begin
  select * into md from public.media where id = p_media and entity = 'ask';
  if not found then raise exception 'Not an Ask attachment'; end if;
  select * into r from public.ask_requests where id = md.entity_id;
  if not found or not public.ask_can_see(r.id) then raise exception 'Not allowed'; end if;
  bin := decode(p_b64, 'base64');
  if length(bin) > 15 * 1024 * 1024 then raise exception 'File too large to keep a copy (15 MB max)'; end if;
  insert into public.ask_file_copies (media_id, request_id, company_id, name, mime, bytes, content, created_by)
  values (md.id, r.id, r.company_id, coalesce(md.caption, ''), md.mime, length(bin), bin, auth.uid())
  on conflict (media_id) do nothing;
  return true;
end;
$function$;
revoke all on function public.ask_file_keep(uuid, text) from public, anon;
grant execute on function public.ask_file_keep(uuid, text) to authenticated;

-- files of a request that have no copy yet (an administrator's browser fills them in)
create or replace function public.ask_files_missing(p_request uuid)
returns setof uuid
language sql
stable
security definer
set search_path to 'public'
as $function$
  select md.id from public.media md
   where md.entity = 'ask' and md.entity_id = p_request and public.ask_can_see(p_request)
     and not exists (select 1 from public.ask_file_copies c where c.media_id = md.id)
$function$;
revoke all on function public.ask_files_missing(uuid) from public, anon;
grant execute on function public.ask_files_missing(uuid) to authenticated;

create or replace function public.ask_file_get(p_media uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  select jsonb_build_object('name', c.name, 'mime', c.mime, 'bytes', c.bytes, 'b64', encode(c.content, 'base64'))
    from public.ask_file_copies c
   where c.media_id = p_media and public.ask_is_manager(c.company_id)
$function$;
revoke all on function public.ask_file_get(uuid) from public, anon;
grant execute on function public.ask_file_get(uuid) to authenticated;

-- the queue now says, per file, its id and whether a readable copy exists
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
      'files', coalesce((select jsonb_agg(jsonb_build_object('media_id', md.id, 'name', md.caption, 'kind', md.kind, 'path', md.path,
                                                             'copy', exists (select 1 from public.ask_file_copies fc where fc.media_id = md.id)))
                           from public.media md where md.entity = 'ask' and md.entity_id = r.id), '[]'::jsonb)) x
      from public.ask_requests r
      join public.companies c on c.id = r.company_id
     where public.ask_is_manager(r.company_id)
       and (p_all or r.status = 'open')
  ) q
$function$;
revoke all on function public.ask_queue(boolean) from public, anon;
grant execute on function public.ask_queue(boolean) to authenticated;

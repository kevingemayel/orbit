-- ============================================================================
-- 323-storage-cleanup.sql  -  remove stored files that Orbit no longer needs.
--
-- Files can only be removed through the Storage API, so a list is filled here and
-- the Supabase function storage-cleanup works through it with the service key.
-- A path is listed by hand, for a reason a person agreed to. Each path is checked
-- again at the moment it is handed out, and dropped from the run if it is needed:
--   'email copy'      every attachment using it was found in Outlook, and no record
--                     other than an email uses it
--   'unused picture'  nothing in public.media points to it
-- storage_cleanup_done() removes the media rows of a deleted email copy; the
-- attachment itself stays, and opens from Outlook (321).
-- This migration deletes nothing.
-- ============================================================================
create table if not exists public.storage_cleanup (
  path text primary key,
  reason text not null check (reason in ('email copy', 'unused picture')),
  bytes bigint not null default 0,
  state text not null default 'waiting' check (state in ('waiting', 'sent', 'deleted', 'kept')),
  note text,
  created_at timestamptz not null default now(),
  done_at timestamptz
);
alter table public.storage_cleanup enable row level security;
revoke all on public.storage_cleanup from public, anon, authenticated;

create or replace function public._storage_cleanup_ok(p_path text, p_reason text) returns boolean
  language sql stable security definer set search_path = public as $fn$
  select case p_reason
    when 'unused picture' then not exists (select 1 from public.media m where m.path = p_path)
    when 'email copy' then
      not exists (select 1 from public.media m where m.path = p_path and m.entity is distinct from 'email')
      and exists (select 1 from public.media m where m.path = p_path)
      and not exists (select 1 from public.media m left join public.email_attachments a on a.media_id = m.id
                       where m.path = p_path and a.outlook_found is not true)
    else false end
$fn$;
revoke all on function public._storage_cleanup_ok(text, text) from public, anon, authenticated;

create or replace function public.storage_cleanup_next(p_secret text, p_limit int default 200) returns jsonb
  language plpgsql security definer set search_path = public as $fn$
declare v jsonb;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  with c as (select path, reason, public._storage_cleanup_ok(path, reason) ok from public.storage_cleanup
              where state in ('waiting', 'sent') order by created_at, path limit greatest(1, least(coalesce(p_limit, 200), 500))),
  u as (update public.storage_cleanup s set state = case when c.ok then 'sent' else 'kept' end,
               note = case when c.ok then null else 'still needed when checked again' end, done_at = case when c.ok then null else now() end
          from c where s.path = c.path returning s.path, s.state)
  select jsonb_agg(path) into v from u where state = 'sent';
  return coalesce(v, '[]'::jsonb);
end $fn$;
revoke all on function public.storage_cleanup_next(text, int) from public, anon, authenticated;
grant execute on function public.storage_cleanup_next(text, int) to service_role;

-- only paths that are really gone from storage are marked deleted
create or replace function public.storage_cleanup_done(p_secret text, p_paths text[]) returns int
  language plpgsql security definer set search_path = public as $fn$
declare n int;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  create temp table _gone on commit drop as
    select s.path, s.reason from public.storage_cleanup s
     where s.path = any(p_paths) and s.state = 'sent'
       and not exists (select 1 from storage.objects o where o.bucket_id = 'attachments' and o.name = s.path);
  delete from public.media m using _gone g where m.path = g.path and g.reason = 'email copy' and m.entity = 'email';
  update public.storage_cleanup s set state = 'deleted', done_at = now() from _gone g where s.path = g.path;
  get diagnostics n = row_count;
  return n;
end $fn$;
revoke all on function public.storage_cleanup_done(text, text[]) from public, anon, authenticated;
grant execute on function public.storage_cleanup_done(text, text[]) to service_role;

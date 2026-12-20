-- ============================================================================
-- 289-email-attachment-files.sql  -  keep the files of each email in Orbit.
--
-- Until now an email kept only the names and sizes of its attachments; the PDFs
-- themselves (proformas, invoices, certificates, letters) stayed in Outlook. Now
-- /api/mail-sync, after reading new mail, downloads a few attachments per run
-- from Microsoft Graph and stores each one in the private 'attachments' bucket
-- as a media row on the email (entity 'email'), so it opens in Orbit with the
-- usual viewer and is backed up with everything else.
--
-- Upload path: the Supabase Edge Function email-attachment-url checks the cron
-- secret through email_attachment_target() and returns a signed upload URL (the
-- service key never leaves Supabase); mail-sync PUTs the bytes there and calls
-- email_attachment_stored().
--
-- Who sees a stored file: whoever may see the email (email_visible, 287).
-- Inline images (signatures, logos) are not stored. Files over 25 MB are skipped.
-- Safe to re-run.
-- ============================================================================

alter table public.email_attachments add column if not exists stored_at timestamptz;
alter table public.email_attachments add column if not exists store_error text;
alter table public.email_attachments add column if not exists store_tries int not null default 0;

create or replace function public._email_cron_ok(p_secret text) returns boolean
  language sql stable security definer set search_path = public as $fn$
  select p_secret is not null and p_secret <> ''
     and p_secret = (select value from public.app_secrets where key = 'reminder_cron_secret')
$fn$;
revoke all on function public._email_cron_ok(text) from public, anon, authenticated;

-- the next attachments to fetch: real files, not yet stored, fewer than 3 failed tries
create or replace function public.email_attachments_pending(p_secret text, p_limit int default 8)
returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'mailbox', lower(e.mailbox), 'message', e.graph_id,
            'att', a.graph_att_id, 'name', a.name, 'mime', a.mime, 'bytes', a.bytes))
    from (select a.* from public.email_attachments a join public.email_messages e on e.id = a.email_id
           where a.media_id is null and not coalesce(a.is_inline, false) and a.graph_att_id is not null
             and coalesce(a.bytes, 0) <= 26214400 and a.store_tries < 3 and e.graph_id is not null
             and not e.restricted
           order by e.sent_at desc limit greatest(1, least(coalesce(p_limit, 8), 25))) a
    join public.email_messages e on e.id = a.email_id), '[]'::jsonb);
end $fn$;
revoke all on function public.email_attachments_pending(text, int) from public;
grant execute on function public.email_attachments_pending(text, int) to anon, authenticated;

-- where one attachment goes: {org}/email/{email}/{attachment}-{clean name}
create or replace function public.email_attachment_target(p_secret text, p_att uuid)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare a public.email_attachments; e public.email_messages; oid uuid; nm text;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  select * into a from public.email_attachments where id = p_att;
  if not found or a.media_id is not null then return null; end if;
  select * into e from public.email_messages where id = a.email_id;
  select org_id into oid from public.companies where id = e.company_id;
  nm := regexp_replace(coalesce(nullif(a.name, ''), 'file'), '[^A-Za-z0-9._-]+', '_', 'g');
  nm := right(nm, 120);
  return jsonb_build_object('path', oid::text || '/email/' || e.id::text || '/' || a.id::text || '-' || nm,
                            'mime', coalesce(nullif(a.mime, ''), 'application/octet-stream'));
end $fn$;
revoke all on function public.email_attachment_target(text, uuid) from public;
grant execute on function public.email_attachment_target(text, uuid) to anon, authenticated, service_role;

-- the file is in Storage (or the try failed): record it as a media row on the email
create or replace function public.email_attachment_stored(p_secret text, p_att uuid, p_path text, p_bytes bigint, p_error text default null)
returns uuid language plpgsql security definer set search_path = public as $fn$
declare a public.email_attachments; e public.email_messages; oid uuid; mid uuid; k text;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  select * into a from public.email_attachments where id = p_att;
  if not found then return null; end if;
  if coalesce(p_error, '') <> '' or coalesce(p_path, '') = '' then
    update public.email_attachments set store_tries = store_tries + 1, store_error = left(coalesce(p_error, 'no path'), 500) where id = p_att;
    return null;
  end if;
  if a.media_id is not null then return a.media_id; end if;
  select * into e from public.email_messages where id = a.email_id;
  select org_id into oid from public.companies where id = e.company_id;
  if p_path not like oid::text || '/email/' || e.id::text || '/%' then raise exception 'path does not belong to this email'; end if;
  k := case when a.mime ilike 'image/%' then 'image' when a.mime ilike '%pdf%' or a.name ilike '%.pdf' then 'pdf' else 'file' end;
  insert into public.media(org_id, company_id, entity, entity_id, path, kind, mime, caption, bytes, sort)
  values (oid, e.company_id, 'email', e.id, p_path, k, nullif(a.mime, ''), a.name, coalesce(p_bytes, a.bytes), 0)
  returning id into mid;
  update public.email_attachments set media_id = mid, stored_at = now(), store_error = null where id = p_att;
  return mid;
end $fn$;
revoke all on function public.email_attachment_stored(text, uuid, text, bigint, text) from public;
grant execute on function public.email_attachment_stored(text, uuid, text, bigint, text) to anon, authenticated;

-- an email's files are as private as the email
drop policy if exists media_email_private on public.media;
create policy media_email_private on public.media as restrictive for all to authenticated
  using (entity is distinct from 'email' or public.email_visible(entity_id))
  with check (entity is distinct from 'email' or public.email_visible(entity_id));

create or replace function public.media_visible(p_path text)
 returns boolean language sql stable security definer set search_path = public as $fn$
  select exists (select 1 from public.media m
                  where m.path = p_path
                    and m.company_id is not null
                    and m.company_id in (select public.my_company_ids())
                    and (m.entity is distinct from 'ask' or public.ask_can_see(m.entity_id))
                    and (m.entity is distinct from 'email' or public.email_visible(m.entity_id)));
$fn$;

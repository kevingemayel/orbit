-- ============================================================================
-- 321-email-files-from-outlook.sql  -  email attachments open from Outlook.
--
-- Since 289 every attachment was copied into Orbit's storage. By 27 Dec 2026 the
-- copies were 6 GB of the 6.9 GB stored, against a plan of 1 GB, and new mail
-- added about 0.5 GB a month. The originals are in Outlook, so:
--
--   * /api/mail-file fetches one attachment from Outlook when a person opens it
--     and passes it on. Nothing is stored. email_attachment_source() decides who
--     may: the signed-in person must be allowed to see the email (email_visible),
--     and the caller must be Orbit's own server (web_intake_secret), because the
--     answer carries the mailbox key and that must never reach a browser.
--   * the copy job keeps only what a machine still has to read: offer PDFs whose
--     total has not been read yet.
--   * every copy already stored is looked up in Outlook (email_files_verify_*),
--     and the result is kept on the attachment. No copy is deleted here.
-- Safe to re-run.
-- ============================================================================
alter table public.email_attachments add column if not exists outlook_checked_at timestamptz;
alter table public.email_attachments add column if not exists outlook_found boolean;

create or replace function public.email_attachment_source(p_secret text, p_att uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare a public.email_attachments; e public.email_messages; rt text;
begin
  if coalesce(p_secret, '') = '' or p_secret is distinct from (select value from public.app_secrets where key = 'web_intake_secret') then
    raise exception 'unauthorized';
  end if;
  if auth.uid() is null then return jsonb_build_object('error', 'Sign in to open this file.'); end if;
  select * into a from public.email_attachments where id = p_att;
  if not found or not coalesce(public.email_visible(a.email_id), false) then
    return jsonb_build_object('error', 'This file is not available to you.');
  end if;
  select * into e from public.email_messages where id = a.email_id;
  select refresh_token into rt from public.email_mailbox_tokens where lower(mailbox) = lower(e.mailbox);
  return jsonb_build_object('mailbox', lower(e.mailbox), 'message', e.graph_id, 'internet_id', e.internet_id,
    'att', a.graph_att_id, 'name', a.name, 'mime', a.mime, 'bytes', a.bytes, 'refresh_token', rt);
end $fn$;
revoke all on function public.email_attachment_source(text, uuid) from public, anon;
grant execute on function public.email_attachment_source(text, uuid) to authenticated;

-- the copy queue: only offer PDFs still to be read by the offer-totals job
create or replace function public.email_files_to_copy() returns setof uuid
  language sql stable security definer set search_path = public as $fn$
  select a.id from public.email_attachments a join public.email_messages e on e.id = a.email_id
   where a.media_id is null and not coalesce(a.is_inline, false) and a.graph_att_id is not null
     and a.name ~* '\.pdf$' and a.offer_read_at is null
     and exists (select 1 from public.tender_revisions r where r.email_id = a.email_id)
     and coalesce(a.bytes, 0) <= 26214400 and a.store_tries < 3 and e.graph_id is not null and not e.restricted
$fn$;
revoke all on function public.email_files_to_copy() from public, anon, authenticated;

create or replace function public.email_attachments_pending(p_secret text, p_limit integer default 8)
 returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'mailbox', lower(e.mailbox), 'message', e.graph_id,
            'att', a.graph_att_id, 'name', a.name, 'mime', a.mime, 'bytes', a.bytes))
    from (select x.* from public.email_attachments x where x.id in (select public.email_files_to_copy())
           order by x.created_at desc limit greatest(1, least(coalesce(p_limit, 8), 25))) a
    join public.email_messages e on e.id = a.email_id), '[]'::jsonb);
end $fn$;

-- emails with stored copies not yet looked up in Outlook (4 tries' worth of patience is not
-- needed: a mailbox that is busy leaves the email unchecked and it comes up again)
create or replace function public.email_files_verify_next(p_secret text, p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'mailbox', lower(e.mailbox), 'message', e.graph_id, 'internet_id', e.internet_id))
    from (select m.* from public.email_messages m
           where m.graph_id is not null and exists (select 1 from public.email_attachments a
                  where a.email_id = m.id and a.media_id is not null and a.outlook_checked_at is null)
           order by m.sent_at desc limit greatest(1, least(coalesce(p_limit, 100), 200))) e), '[]'::jsonb);
end $fn$;
revoke all on function public.email_files_verify_next(text, int) from public;
grant execute on function public.email_files_verify_next(text, int) to anon;

-- p_rows: [{ id, message, files: [{ id, name, size }] }]; files is empty when the email is gone.
-- A copy counts as found when Outlook lists a file of the same name and size on that email.
create or replace function public.email_files_verified(p_secret text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare r jsonb; ok int := 0; gone int := 0; n int;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    -- the email was filed in another folder: Outlook gave it a new id
    if coalesce(r->>'message', '') <> '' then
      update public.email_messages set graph_id = r->>'message' where id = (r->>'id')::uuid and graph_id is distinct from r->>'message';
    end if;
    update public.email_attachments a set outlook_checked_at = now(), outlook_found = true, graph_att_id = f.fid
      from (select distinct on (x->>'name', (x->>'size')::bigint) x->>'id' fid, x->>'name' nm, (x->>'size')::bigint sz
              from jsonb_array_elements(coalesce(r->'files', '[]'::jsonb)) x) f
     where a.email_id = (r->>'id')::uuid and a.media_id is not null and a.name = f.nm and a.bytes = f.sz;
    get diagnostics n = row_count; ok := ok + n;
    update public.email_attachments a set outlook_checked_at = now(), outlook_found = false
     where a.email_id = (r->>'id')::uuid and a.media_id is not null and a.outlook_checked_at is null;
    get diagnostics n = row_count; gone := gone + n;
  end loop;
  return jsonb_build_object('found', ok, 'missing', gone);
end $fn$;
revoke all on function public.email_files_verified(text, jsonb) from public;
grant execute on function public.email_files_verified(text, jsonb) to anon;

-- the files job rings only when there is something to copy or list
do $do$
declare j record;
begin
  for j in select jobid from cron.job where jobname = 'email-files' loop
    perform cron.alter_job(j.jobid, command := $cmd$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/mail-sync',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{"mode":"files"}'::jsonb,
    timeout_milliseconds := 60000)
  where exists (select 1 from public.email_files_to_copy())
     or exists (select 1 from public.email_messages e where e.has_attachments and e.files_listed_at is null and e.files_list_tries < 3);
$cmd$);
  end loop;
end $do$;

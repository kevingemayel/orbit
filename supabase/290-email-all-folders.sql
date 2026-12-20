-- ============================================================================
-- 290-email-all-folders.sql  -  read every mail folder, not only Inbox and Sent.
--
-- Outlook rules file most business mail into folders (Bidding, Shipping, one per
-- supplier or client). Orbit read only Inbox and Sent Items, so on 2026-12-20 it
-- held about 1,900 of the ~8,300 emails of 2026: no AV offer sent by info@ was in.
--
-- Now /api/mail-sync lists a connected mailbox's folders once a day and hands
-- them to email_folders_register(), which adds each one as a source (same company
-- and start date as the mailbox's Inbox). System folders (Deleted, Junk, Drafts,
-- Outbox, Conversation History, sync logs) are never read. A folder that is
-- removed in Outlook is switched off here, not deleted. The ignore and restrict
-- rules still apply to every email. One email in two folders is still stored once.
-- Safe to re-run.
-- ============================================================================

alter table public.email_sources add column if not exists folder_name text;
alter table public.email_sources add column if not exists auto boolean not null default false;
alter table public.email_mailbox_tokens add column if not exists folders_checked_at timestamptz;
-- a source's folder is now any Graph folder id, not only inbox / sentitems
alter table public.email_sources drop constraint if exists email_sources_folder_check;
alter table public.email_sources add constraint email_sources_folder_check check (length(folder) between 3 and 300);

-- folders that are never business mail
create or replace function public.email_folder_skipped(p_name text) returns boolean
  language sql immutable set search_path = public as $fn$
  select lower(trim(coalesce(p_name, ''))) = any (array[
    'inbox', 'sent items', 'deleted items', 'junk email', 'junk e-mail', 'drafts', 'outbox',
    'conversation history', 'sync issues', 'conflicts', 'local failures', 'server failures',
    'rss feeds', 'rss subscriptions', 'clutter', 'scheduled', 'archive_deleted', 'recoverable items',
    'bulk mail', 'useless'])
$fn$;

-- the mailboxes whose folder list is due (not checked in the last 24 hours)
create or replace function public.email_folders_due(p_secret text) returns jsonb
  language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(t.mailbox) from public.email_mailbox_tokens t
                    where t.refresh_token is not null
                      and (t.folders_checked_at is null or t.folders_checked_at < now() - interval '24 hours')), '[]'::jsonb);
end $fn$;
revoke all on function public.email_folders_due(text) from public;
grant execute on function public.email_folders_due(text) to anon, authenticated;

-- p_folders: [{ "id": "...", "name": "Bidding", "path": "Bidding" }, ...]
create or replace function public.email_folders_register(p_secret text, p_mailbox text, p_folders jsonb)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare base public.email_sources; f jsonb; added int := 0; kept int := 0; off int := 0;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  select * into base from public.email_sources where lower(mailbox) = lower(p_mailbox) and folder = 'inbox' order by created_at limit 1;
  if not found then return jsonb_build_object('error', 'no inbox source for this mailbox'); end if;
  for f in select * from jsonb_array_elements(coalesce(p_folders, '[]'::jsonb)) loop
    if coalesce(f->>'id', '') = '' or public.email_folder_skipped(f->>'name') then continue; end if;
    insert into public.email_sources(company_id, mailbox, folder, label, folder_name, since, enabled, auto)
    values (base.company_id, lower(p_mailbox), f->>'id', base.label, coalesce(nullif(f->>'path', ''), f->>'name'), base.since, true, true)
    on conflict (company_id, mailbox, folder) do update set folder_name = excluded.folder_name,
      enabled = case when public.email_sources.auto then true else public.email_sources.enabled end;
    if found then added := added + 1; end if;
  end loop;
  -- folders gone from Outlook: stop reading them (their mail stays)
  update public.email_sources s set enabled = false
   where s.auto and lower(s.mailbox) = lower(p_mailbox) and s.enabled
     and not exists (select 1 from jsonb_array_elements(coalesce(p_folders, '[]'::jsonb)) j(v) where j.v->>'id' = s.folder);
  get diagnostics off = row_count;
  update public.email_mailbox_tokens set folders_checked_at = now() where mailbox = lower(p_mailbox);
  return jsonb_build_object('folders', added, 'switched_off', off);
end $fn$;
revoke all on function public.email_folders_register(text, text, jsonb) from public;
grant execute on function public.email_folders_register(text, text, jsonb) to anon, authenticated;

-- the sync reads folders still backfilling first, then the least recently read, so
-- a run that runs out of budget picks up the rest next time
create or replace function public.email_sources_for_sync(p_secret text)
 returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'mailbox', s.mailbox,
            'folder', s.folder, 'since', s.since, 'delta_link', s.delta_link, 'refresh_token', t.refresh_token)
            -- folders still backfilling first; caught-up folders at least every 30 minutes
            order by (coalesce(s.delta_link, '') ilike '%deltatoken%' and s.last_sync_at > now() - interval '30 minutes'), s.last_sync_at nulls first)
           from public.email_sources s left join public.email_mailbox_tokens t on t.mailbox = lower(s.mailbox)
           where s.enabled), '[]'::jsonb);
end $fn$;

-- attachment files get their own run (5 minutes after each mail run), so the two
-- never share one run's 50-subrequest cap
select cron.unschedule('email-files') where exists (select 1 from cron.job where jobname = 'email-files');
select cron.schedule('email-files', '5-59/10 * * * *', $cron$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/mail-sync',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{"mode":"files"}'::jsonb,
    timeout_milliseconds := 60000)
  where exists (select 1 from public.email_attachments a where a.media_id is null and not coalesce(a.is_inline, false) and coalesce(a.store_tries, 0) < 3);
$cron$);

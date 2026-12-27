-- 322: the list of stored email files still to look up in Outlook (321) scanned every
-- email and hit the 3 second limit. It now starts from the files that are left.
create index if not exists email_attachments_unchecked_idx on public.email_attachments (email_id)
  where media_id is not null and outlook_checked_at is null;
create or replace function public.email_files_verify_next(p_secret text, p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'mailbox', lower(e.mailbox), 'message', e.graph_id, 'internet_id', e.internet_id))
    from (select distinct a.email_id from public.email_attachments a
           where a.media_id is not null and a.outlook_checked_at is null
           limit greatest(1, least(coalesce(p_limit, 100), 200))) x
    join public.email_messages e on e.id = x.email_id and e.graph_id is not null), '[]'::jsonb);
end $fn$;

-- 315: list the files of every email that has some.
-- The mail reader could look up only 20 file lists per run, so during the first
-- load most emails with files were saved without their list: the files were
-- never copied, could not be searched, and the rule that hides emails carrying
-- a cost sheet (trigger on email_attachments) never saw them.
-- The files job now asks for the missing lists, 20 emails per request.

alter table public.email_messages add column if not exists files_listed_at timestamptz;
alter table public.email_messages add column if not exists files_list_tries int not null default 0;

update public.email_messages e set files_listed_at = now()
 where e.files_listed_at is null
   and (not e.has_attachments or exists (select 1 from public.email_attachments a where a.email_id = e.id));

create index if not exists email_messages_files_missing_idx on public.email_messages (sent_at desc)
 where has_attachments and files_listed_at is null;

-- a list that came with the email is complete: mark it, so it is not asked again
create or replace function public.trg_email_files_listed() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.email_messages set files_listed_at = now() where id = new.email_id and files_listed_at is null;
  return null;
end $$;
revoke all on function public.trg_email_files_listed() from public, anon, authenticated;
drop trigger if exists trg_email_files_listed on public.email_attachments;
create trigger trg_email_files_listed after insert on public.email_attachments
  for each row execute function public.trg_email_files_listed();

create or replace function public.email_files_missing(p_secret text, p_limit int default 100) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'mailbox', lower(m.mailbox), 'message', m.graph_id)
                                    order by m.files_list_tries, m.sent_at desc)
    from (select id, mailbox, graph_id, files_list_tries, sent_at from public.email_messages
           where has_attachments and files_listed_at is null and files_list_tries < 3 and graph_id is not null
           order by files_list_tries, sent_at desc
           limit greatest(1, least(coalesce(p_limit, 100), 400))) m), '[]'::jsonb);
end $$;
revoke all on function public.email_files_missing(text, int) from public;
grant execute on function public.email_files_missing(text, int) to anon, authenticated, service_role;

-- p_rows: [{id, files:[{id,name,contentType,size,isInline}]}] or [{id, failed:true}]
create or replace function public.email_files_listed(p_secret text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; a jsonb; m record; listed int := 0; files int := 0; failed int := 0;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  for x in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    select id, company_id into m from public.email_messages
     where id = (x->>'id')::uuid and files_listed_at is null for update;
    if not found then continue; end if;
    if coalesce((x->>'failed')::boolean, false) then
      update public.email_messages set files_list_tries = files_list_tries + 1 where id = m.id;
      failed := failed + 1; continue;
    end if;
    update public.email_messages set files_listed_at = now() where id = m.id;
    listed := listed + 1;
    for a in select * from jsonb_array_elements(coalesce(x->'files', '[]'::jsonb)) loop
      insert into public.email_attachments(company_id, email_id, name, mime, bytes, graph_att_id, is_inline)
      values (m.company_id, m.id, left(coalesce(a->>'name', ''), 300), coalesce(a->>'contentType', ''),
              nullif(a->>'size', '')::bigint, a->>'id', coalesce((a->>'isInline')::boolean, false));
      files := files + 1;
    end loop;
  end loop;
  return jsonb_build_object('listed', listed, 'files', files, 'failed', failed);
end $$;
revoke all on function public.email_files_listed(text, jsonb) from public;
grant execute on function public.email_files_listed(text, jsonb) to anon, authenticated, service_role;

-- the files job also runs while lists are missing
do $$
declare j bigint;
begin
  select jobid into j from cron.job where jobname = 'email-files';
  if j is not null then
    perform cron.alter_job(j, command => $c$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/mail-sync',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{"mode":"files"}'::jsonb,
    timeout_milliseconds := 60000)
  where exists (select 1 from public.email_attachments a where a.media_id is null and not coalesce(a.is_inline, false) and coalesce(a.store_tries, 0) < 3)
     or exists (select 1 from public.email_messages e where e.has_attachments and e.files_listed_at is null and e.files_list_tries < 3);
$c$);
  end if;
end $$;

-- ============================================================================
-- 295-attachment-reuse.sql  -  a file sent around in a thread is stored once.
--
-- Replies and forwards carry the same attachment again and again (the drawing
-- in every "RE: RE: FW:"), and since every folder is read (290) the same email
-- can bring it from Bidding, Inbox and Sent. Each copy was downloaded from
-- Outlook and stored again.
--
-- Now, before the copy queue is handed to /api/mail-sync, an attachment whose
-- twin is already stored gets its own media row pointing at the twin's file:
-- no download, no second copy in storage. A twin is the same file name and the
-- same size in the same conversation, or from the same sender domain (two
-- different files with the same name and the exact same byte count in one
-- thread are not realistic; across unrelated senders they could be, so those
-- are still copied). Each email keeps its own media row, so who may open the
-- file still follows who may see that email (media_visible checks any row of
-- the path). Safe to re-run.
-- ============================================================================

create or replace function public.email_attachments_reuse(p_limit int default 500) returns int
  language plpgsql security definer set search_path = public as $fn$
declare r record; mid uuid; n int := 0;
begin
  for r in
    select a.id att, a.name, a.mime, a.bytes, e.id email_id, e.company_id, co.org_id, tw.path
      from public.email_attachments a
      join public.email_messages e on e.id = a.email_id
      join public.companies co on co.id = e.company_id
      cross join lateral (
        select m.path from public.email_attachments b
          join public.email_messages eb on eb.id = b.email_id
          join public.media m on m.id = b.media_id
         where b.id <> a.id and b.media_id is not null and b.name = a.name and b.bytes = a.bytes
           and eb.company_id in (select c2.id from public.companies c2 where c2.org_id = co.org_id)
           and ((coalesce(e.conversation_id, '') <> '' and eb.conversation_id = e.conversation_id)
             or lower(split_part(eb.from_email, '@', 2)) = lower(split_part(e.from_email, '@', 2)))
         limit 1) tw
     where a.media_id is null and not coalesce(a.is_inline, false) and coalesce(a.bytes, 0) > 0
       and not e.restricted
     limit greatest(1, coalesce(p_limit, 500))
  loop
    insert into public.media(org_id, company_id, entity, entity_id, path, kind, mime, caption, bytes, sort)
    values (r.org_id, r.company_id, 'email', r.email_id, r.path,
            case when r.mime ilike 'image/%' then 'image' when r.mime ilike '%pdf%' or r.name ilike '%.pdf' then 'pdf' else 'file' end,
            nullif(r.mime, ''), r.name, r.bytes, 0)
    returning id into mid;
    update public.email_attachments set media_id = mid, stored_at = now(), store_error = 'same file as an earlier email, stored once' where id = r.att;
    n := n + 1;
  end loop;
  return n;
end $fn$;
revoke all on function public.email_attachments_reuse(int) from public, anon, authenticated;

-- the copy queue reuses twins first (offer PDFs still first, as in 291)
create or replace function public.email_attachments_pending(p_secret text, p_limit integer default 8)
 returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  perform public.email_attachments_reuse(200);
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'mailbox', lower(e.mailbox), 'message', e.graph_id,
            'att', a.graph_att_id, 'name', a.name, 'mime', a.mime, 'bytes', a.bytes))
    from (select a.* from public.email_attachments a join public.email_messages e on e.id = a.email_id
           where a.media_id is null and not coalesce(a.is_inline, false) and a.graph_att_id is not null
             and coalesce(a.bytes, 0) <= 26214400 and a.store_tries < 3 and e.graph_id is not null
             and not e.restricted
           order by (a.name ~* '\.pdf$' and exists (select 1 from public.tender_revisions r where r.email_id = a.email_id)) desc,
                    e.sent_at desc
           limit greatest(1, least(coalesce(p_limit, 8), 25))) a
    join public.email_messages e on e.id = a.email_id), '[]'::jsonb);
end $fn$;

-- @chunk
select public.email_attachments_reuse(5000);

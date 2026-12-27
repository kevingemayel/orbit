-- 320: an offer PDF that cannot be read is given up after three tries.
-- The 'offer-totals' job downloads up to six offer PDFs every 10 minutes and
-- marks each one read when it is done. A PDF too heavy for the function stopped
-- the run before it was marked, so the same 9.7 MB file was downloaded again
-- every 10 minutes: 1.3 GB a day of data transfer (December 2026).
-- Now a try is counted when the file is handed out, not when it is finished.
-- Files with the fewest tries go first, and the lightest first, so a heavy file
-- can no longer hold up the others.
alter table public.email_attachments add column if not exists offer_tries integer not null default 0;

create or replace function public.tender_offer_pdfs_pending(p_secret text, p_limit integer default 6)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v jsonb; gone uuid; rid uuid;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;

  for gone in
    update public.email_attachments a
       set offer_read_at = now(), offer_error = 'the PDF is too heavy to read automatically'
     where a.offer_read_at is null and a.offer_tries >= 3 and a.media_id is not null and a.name ~* '\.pdf$'
       and exists (select 1 from public.tender_revisions r where r.email_id = a.email_id)
    returning a.id
  loop
    for rid in select r.id from public.tender_revisions r join public.email_attachments a on a.email_id = r.email_id where a.id = gone loop
      perform public.tender_revision_from_pdfs(rid);
    end loop;
  end loop;

  with x as (
    select a.id, m.path, a.name, a.offer_tries, coalesce(m.bytes, 0) as bytes
      from public.email_attachments a
      join public.media m on m.id = a.media_id
     where a.offer_read_at is null and a.name ~* '\.pdf$'
       and exists (select 1 from public.tender_revisions r where r.email_id = a.email_id)
     order by a.offer_tries, coalesce(m.bytes, 0), a.created_at desc
     limit greatest(1, least(coalesce(p_limit, 6), 20))
  ), t as (
    update public.email_attachments a set offer_tries = a.offer_tries + 1 from x where a.id = x.id returning a.id
  )
  select jsonb_agg(jsonb_build_object('att', x.id, 'path', x.path, 'name', x.name) order by x.offer_tries, x.bytes)
    into v from x join t on t.id = x.id;
  return coalesce(v, '[]'::jsonb);
end $function$;

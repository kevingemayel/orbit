-- ============================================================================
-- 291-offer-totals.sql  -  read the price out of each AV offer PDF.
--
-- Every offer sent from info@ / bidding@ carries one PDF per system option
-- ("AV.3682.26 Tilal views-Gutman.pdf", "...-Fx.pdf"), and the price sits in the
-- PDF only ("The total price ... amounts to $ 144,747.17 / +VAT"). Orbit had the
-- revisions but almost no amounts.
--
-- Now the Supabase function offer-totals (cron 'offer-totals', every 10 minutes)
-- takes the stored offer PDFs, reads their text, and saves each total on the
-- attachment. The revision then gets:
--   options : one entry per PDF {name, option, total, currency}
--   amount  : the only total, or the lowest when there are several options
--             (the note lists them all)
-- An amount typed by hand is never overwritten. PDFs of offers are copied from
-- Outlook before any other attachment, so prices arrive first.
-- Safe to re-run.
-- ============================================================================

alter table public.email_attachments add column if not exists offer_total numeric;
alter table public.email_attachments add column if not exists offer_currency text;
alter table public.email_attachments add column if not exists offer_read_at timestamptz;
alter table public.email_attachments add column if not exists offer_error text;
alter table public.tender_revisions add column if not exists options jsonb;
alter table public.tender_revisions add column if not exists amount_source text;

-- offer PDFs first in the attachment copy queue
create or replace function public.email_attachments_pending(p_secret text, p_limit integer default 8)
 returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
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

-- stored offer PDFs not read yet
create or replace function public.tender_offer_pdfs_pending(p_secret text, p_limit integer default 6)
 returns jsonb language plpgsql security definer set search_path = public as $fn$
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('att', x.id, 'path', x.path, 'name', x.name))
    from (select a.id, m.path, a.name from public.email_attachments a
            join public.media m on m.id = a.media_id
           where a.offer_read_at is null and a.name ~* '\.pdf$'
             and exists (select 1 from public.tender_revisions r where r.email_id = a.email_id)
           order by a.created_at desc limit greatest(1, least(coalesce(p_limit, 6), 20))) x), '[]'::jsonb);
end $fn$;
revoke all on function public.tender_offer_pdfs_pending(text, integer) from public;
grant execute on function public.tender_offer_pdfs_pending(text, integer) to anon, authenticated, service_role;

-- words that name an aluminium or glazing system in an offer PDF's name
create or replace function public.tender_system_words() returns text language sql immutable as $fn$
  select '(gutman|gutmann|technal|schuco|schueco|alumil|raico|hydro|reynaers|aluk|kawneer|wicona|sapa|cortizo|' ||
         'eurocon|gulf ?ex|tvitec|\m[fgsx][x]\M|\mgx\M|\mfx\M|thermal|non.?thermal|tb\M|ntb\M|option|alt(ernative)?\M|system|series|' ||
         'casement|sliding|curtain ?wall|structural|semi|unitized|stick)'
$fn$;

-- recompute a revision's options and amount from its read PDFs
create or replace function public.tender_revision_from_pdfs(p_revision uuid)
 returns void language plpgsql security definer set search_path = public as $fn$
declare r public.tender_revisions; opts jsonb; n int; lo numeric; tot numeric; cur text; ccys int; alt boolean; val numeric;
begin
  select * into r from public.tender_revisions where id = p_revision;
  if not found or r.email_id is null then return; end if;
  select jsonb_agg(jsonb_build_object('name', a.name,
           'option', (select case when o ~* '^(r|rev)\s*\d+$' or o = '' then null else o end
                        from (select case when position('-' in x) > 0 then trim(regexp_replace(x, '^.*-', '')) else '' end o
                                from (select regexp_replace(a.name, '\.pdf$', '', 'i') x) q1) q2),
           'total', a.offer_total, 'currency', a.offer_currency) order by a.offer_total nulls last, a.name),
         count(a.offer_total), min(a.offer_total), sum(a.offer_total), min(a.offer_currency), count(distinct a.offer_currency)
    into opts, n, lo, tot, cur, ccys
    from public.email_attachments a
   where a.email_id = r.email_id and a.name ~* '\.pdf$' and a.offer_read_at is not null;
  if opts is null then return; end if;
  -- PDFs named after a system (-Gutman, -Fx, -Schuco) are alternatives: keep the
  -- lowest. PDFs named after places or parts (-Ehmej, -Burj Hammoud) add up.
  alt := n > 1 and not exists (select 1 from jsonb_array_elements(opts) o
           where o->>'total' is not null and coalesce(o->>'option', '') !~* public.tender_system_words());
  val := case when n > 1 and not alt then tot else lo end;
  update public.tender_revisions set options = opts,
    amount = case when (amount is null or amount_source = 'offer pdf') and n > 0 and ccys = 1 then val else amount end,
    currency = case when (amount is null or amount_source = 'offer pdf') and n > 0 and ccys = 1 then cur else currency end,
    amount_source = case when (amount is null or amount_source = 'offer pdf') and n > 0 and ccys = 1 then 'offer pdf' else amount_source end,
    note = case when n > 1 then trim(both E'\n' from regexp_replace(coalesce(note, ''), E'(^|\n)(Options|Parts)[ :][^\n]*', '', 'g') || E'\n' ||
             case when alt then 'Options (lowest kept): ' else 'Parts (added up): ' end || (select string_agg(coalesce(o->>'option', o->>'name') || ' ' || coalesce(o->>'currency', '') || ' ' ||
                      to_char((o->>'total')::numeric, 'FM999,999,999,990.00'), ', ')
                     from jsonb_array_elements(opts) o where o->>'total' is not null))
           else note end
   where id = r.id;
end $fn$;

-- the function offer-totals reports what it read in one PDF
create or replace function public.tender_offer_total_set(p_secret text, p_att uuid, p_total numeric, p_currency text, p_error text)
 returns jsonb language plpgsql security definer set search_path = public as $fn$
declare rid uuid;
begin
  if not public._email_cron_ok(p_secret) then raise exception 'unauthorized'; end if;
  update public.email_attachments set offer_total = p_total, offer_currency = nullif(upper(p_currency), ''),
         offer_error = nullif(p_error, ''), offer_read_at = now()
   where id = p_att;
  for rid in select r.id from public.tender_revisions r join public.email_attachments a on a.email_id = r.email_id where a.id = p_att loop
    perform public.tender_revision_from_pdfs(rid);
  end loop;
  return jsonb_build_object('ok', true);
end $fn$;
revoke all on function public.tender_offer_total_set(text, uuid, numeric, text, text) from public;
grant execute on function public.tender_offer_total_set(text, uuid, numeric, text, text) to anon, authenticated, service_role;

-- an email attached to a revision later (Bidding folder backfill) re-reads its PDFs
create or replace function public.tender_revision_email_changed() returns trigger
 language plpgsql security definer set search_path = public as $fn$
begin
  if new.email_id is not null and new.email_id is distinct from old.email_id then
    perform public.tender_revision_from_pdfs(new.id);
  end if;
  return new;
end $fn$;
drop trigger if exists tender_revision_email_changed on public.tender_revisions;
create trigger tender_revision_email_changed after update of email_id on public.tender_revisions
  for each row execute function public.tender_revision_email_changed();

select cron.unschedule('offer-totals') where exists (select 1 from cron.job where jobname = 'offer-totals');
select cron.schedule('offer-totals', '7-59/10 * * * *', $cron$
  select net.http_post(
    url     := 'https://hlkwzbkgkwywomuvilwe.supabase.co/functions/v1/offer-totals',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{}'::jsonb,
    timeout_milliseconds := 60000)
  where exists (select 1 from public.email_attachments a join public.tender_revisions r on r.email_id = a.email_id
                 where a.media_id is not null and a.offer_read_at is null and a.name ~* '\.pdf$');
$cron$);

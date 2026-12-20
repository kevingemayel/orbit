-- ============================================================================
-- 293-shipment-refs-docs.sql  -  shipments found in the mail, and their papers.
--
-- Forwarders and suppliers write about a shipment by its tracking number (TN,
-- AWB, the supplier's TR), the forwarder's booking (S2600426900), the supplier's
-- invoice or packing list (SINV060481, PSL082745), the container or the BL.
-- Orbit only matched container and BL, in the same company as the mailbox, so
-- 1 email out of 2,300 was linked to a shipment (most shipments sit in ALGECO
-- BENIN or CAMEROON, the mail in ALGECO S.A.R.L).
--
-- Now:
--   * shipments.tracking_no, booking_ref, supplier_refs (free text, comma
--     separated) and ref_keys (every reference as a token, kept by a trigger)
--   * email_capture_shipment = autolink step 19: a token of the subject or body
--     equal to a shipment's reference links the email, across sister companies
--     (two shipments at most, so a shared number links nothing)
--   * shipment_documents(id): the six import papers (BL or AWB, commercial
--     invoice, packing list, certificate of origin, insurance, customs
--     declaration), each found in an attachment of the shipment's emails, or
--     ticked by hand in shipments.docs. The shipment form shows the checklist.
-- Existing shipments get their references from their notes. Safe to re-run.
-- ============================================================================

alter table public.shipments add column if not exists tracking_no text;
alter table public.shipments add column if not exists booking_ref text;
alter table public.shipments add column if not exists supplier_refs text;
alter table public.shipments add column if not exists ref_keys text[] not null default '{}';
alter table public.shipments add column if not exists docs jsonb not null default '{}'::jsonb;
create index if not exists shipments_ref_keys_gin on public.shipments using gin (ref_keys);

-- every reference of a shipment as tokens: whole values and their parts
create or replace function public.shipment_keys(s public.shipments) returns text[]
  language sql stable set search_path = public as $fn$
  select coalesce(array_agg(distinct k), '{}') from (
    select unnest(public.email_ref_tokens(concat_ws(' ', s.container_no, s.bl_no, s.tracking_no, s.booking_ref, s.supplier_refs, s.customs_dec_no))) k
    union
    -- container numbers (4 letters + 7 digits) even when written with a space
    select upper(m[1] || m[2]) from regexp_matches(concat_ws(' ', s.container_no, s.notes), '\m([A-Z]{4})\s?([0-9]{7})\M', 'g') m
  ) x
  where k is not null
    -- a PO number is a purchase order's, not a shipment's
    and k !~ '^PO/' and k !~ '^[0-9]{4}$'
$fn$;

create or replace function public.shipments_keys_trg() returns trigger
  language plpgsql set search_path = public as $fn$
begin
  new.ref_keys := public.shipment_keys(new);
  return new;
end $fn$;
drop trigger if exists shipments_keys on public.shipments;
create trigger shipments_keys before insert or update of container_no, bl_no, tracking_no, booking_ref, supplier_refs, customs_dec_no, notes
  on public.shipments for each row execute function public.shipments_keys_trg();

-- step 19: a shipment reference in the subject or the body
create or replace function public.email_capture_shipment(p_email uuid) returns int
  language plpgsql security definer set search_path = public as $fn$
declare e public.email_messages; toks text[]; n int := 0; cnt int;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;
  toks := public.email_ref_tokens(coalesce(e.subject, '') || ' ' || left(coalesce(e.body_text, ''), 20000));
  -- container numbers written with a space ("ECMU 6132866")
  toks := toks || coalesce((select array_agg(distinct upper(m[1] || m[2])) from regexp_matches(coalesce(e.subject, '') || ' ' || left(coalesce(e.body_text, ''), 20000), '\m([A-Za-z]{4})\s([0-9]{7})\M', 'g') m), '{}');
  if coalesce(array_length(toks, 1), 0) = 0 then return 0; end if;
  select count(*) into cnt from public.shipments s
   where s.company_id in (select public.email_sister_companies(e.company_id)) and s.ref_keys && toks;
  if cnt = 0 or cnt > 2 then return 0; end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  select e.id, e.company_id, 'shipment', s.id,
         'Shipment reference ' || (select string_agg(k, ', ') from (select unnest(s.ref_keys) k intersect select unnest(toks)) q)
    from public.shipments s
   where s.company_id in (select public.email_sister_companies(e.company_id)) and s.ref_keys && toks
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $fn$;

-- hook step 19 into the autolink rules, before the conversation step (18) so the
-- rest of the thread inherits the shipment
do $patch$
declare src text;
begin
  src := pg_get_functiondef('public.email_autolink_more(uuid)'::regprocedure);
  if position('email_capture_shipment' in src) = 0 then
    src := replace(src, '  -- 18. the conversation', '  -- 19. shipment references: tracking, booking, supplier invoice, container, BL (293)
  perform public.email_capture_shipment(e.id);

  -- 18. the conversation');
    execute src;
  end if;
end $patch$;

-- the import papers of a shipment: found in its emails' attachments, or ticked by hand
create or replace function public.shipment_documents(p_shipment uuid) returns jsonb
  language plpgsql stable security invoker set search_path = public as $fn$
declare s public.shipments; res jsonb := '[]'::jsonb; d record; hit record; toks text[];
begin
  select * into s from public.shipments where id = p_shipment;
  if not found then return null; end if;
  for d in select * from (values
      (1, 'bl', 'Bill of lading / air waybill', '(\mB[ /.-]?L\M|bill.?of.?lading|\mHBL|\mOBL|\mMBL|\mAWB|air.?way.?bill|\mLTA\M|connaissement)'),
      (2, 'invoice', 'Commercial invoice', '(commercial.?invoice|\mCI\M|invoice|facture|\mSINV|\mINV[-_ ]?[0-9])'),
      (3, 'packing', 'Packing list', '(packing|\mPL\M|\mPSL[0-9]|colisage)'),
      (4, 'origin', 'Certificate of origin', '(\morigine?\M|\mCOO\M|\mC\.O\.|\mEUR\.?1\M|cert.{0,6}orig)'),
      (5, 'insurance', 'Insurance certificate', '(insurance|assurance|\mpolicy\M)'),
      (6, 'customs', 'Customs declaration', '(customs|declaration|d[eé]claration|\mDAU\M|d[eé]douanement|clearance)')
    ) v(n, key, label, pat) order by n loop
    -- the shipment's own numbers in a file name also tell the paper: the BL number,
    -- the supplier's invoice (SINV, REF, INV) or packing list (PSL) number
    toks := case d.key
      when 'bl' then public.email_ref_tokens(s.bl_no)
      when 'invoice' then array(select t from unnest(public.email_ref_tokens(s.supplier_refs)) t where t ~ '^(SINV|REF|INV|CI)')
      when 'packing' then array(select t from unnest(public.email_ref_tokens(s.supplier_refs)) t where t ~ '^(PSL|PL)')
      else '{}'::text[] end;
    select a.name, a.media_id, m.id email_id, m.sent_at into hit
      from public.email_links l
      join public.email_messages m on m.id = l.email_id
      join public.email_attachments a on a.email_id = m.id and not coalesce(a.is_inline, false)
     where l.entity = 'shipment' and l.entity_id = s.id
       and (a.name ~* d.pat or exists (select 1 from unnest(toks) t where upper(a.name) like '%' || t || '%'))
       -- an invoice-looking file name that is clearly another paper does not count as the invoice
       and not (d.key = 'invoice' and a.name ~* '(packing|\mPL\M|origin|insurance|proforma|\mPI\M)')
     order by m.sent_at desc limit 1;
    res := res || jsonb_build_object('key', d.key, 'label', d.label,
      'found', hit.name is not null, 'file', hit.name, 'media_id', hit.media_id, 'email_id', hit.email_id, 'on', hit.sent_at,
      'ticked', coalesce((s.docs->>d.key)::boolean, false));
    hit := null;
  end loop;
  return res;
end $fn$;
grant execute on function public.shipment_documents(uuid) to authenticated;

-- @chunk
-- references of the shipments already in Orbit, read from their notes
update public.shipments s set
  tracking_no = coalesce(s.tracking_no, nullif(concat_ws(', ',
      (select string_agg(distinct m[1], ', ') from regexp_matches(coalesce(s.notes, '') || ' ' || coalesce(s.bl_no, ''), '\m(TN\s?[0-9]{6,}|TR\s?[0-9]{6,})', 'g') m),
      (select string_agg(distinct m[1], ', ') from regexp_matches(coalesce(s.bl_no, ''), '\m(?:AWB\s*)([0-9]{3}-[0-9]{8})', 'g') m)), '')),
  booking_ref = coalesce(s.booking_ref, nullif(
      (select string_agg(distinct m[1], ', ') from regexp_matches(coalesce(s.notes, '') || ' ' || coalesce(s.carrier, ''), '\m(S[0-9]{10}|LGN[A-Z]{3}[0-9]{5,}|AC[0-9]{6})\M', 'g') m), '')),
  supplier_refs = coalesce(s.supplier_refs, nullif(
      (select string_agg(distinct m[1], ', ') from regexp_matches(coalesce(s.notes, ''), '\m(SINV[0-9]{5,}|REF[0-9]{5,}|PSL[0-9]{5,}|INV-[A-Z]{2}[0-9]{6,}|PI[0-9][0-9-]{6,}|SO [0-9]{6,}|S\.?O\.? [0-9]{6,})\M', 'g') m), ''));
update public.shipments s set ref_keys = public.shipment_keys(s);

-- @chunk
-- the mail already in Orbit
select count(public.email_capture_shipment(e.id)) from public.email_messages e
 where e.kind = 'shipment' or e.subject ~* '(\mTN\M|\mTR\s?[0-9]|AWB|\mBL\M|B/L|container|ECMU|TRLU|SINV|booking|S2600)';

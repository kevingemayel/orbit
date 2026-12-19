-- ============================================================================
-- 288-email-linking.sql  -  link more of the stored mail, correctly.
--
-- A review of the first 604 emails (2026-12-20) found three gaps:
--   * Supplier mail rarely reached its purchase order: the order's supplier
--     reference (PI, SO, OC, quotation number, kept in the PO's Reference field)
--     was only looked for in the subject, and most suppliers have no email on file.
--   * Project mail stayed in the company that holds the mailbox, but CAD and BEAC
--     live in ALGECO BENIN and ALGECO CAMEROON; and only codes or all-caps names
--     were recognised ("Warehouse and Loft", "District S" were not).
--   * A reply did not inherit what its conversation was already linked to.
--
-- Sister companies: companies of the same organisation whose name starts with the
-- same first word (ALGECO S.A.R.L, ALGECO BENIN, ALGECO CAMEROON). A group with one
-- mailbox for several entities files mail into the right one. Matches stay exact
-- and unique: an ambiguous reference or name links nothing.
-- Safe to re-run.
-- ============================================================================

create or replace function public.email_sister_companies(p_company uuid) returns setof uuid
  language sql stable security definer set search_path = public as $fn$
  select c2.id from public.companies c join public.companies c2 on c2.org_id = c.org_id
   where c.id = p_company
     and lower(split_part(trim(c2.name), ' ', 1)) = lower(split_part(trim(c.name), ' ', 1))
$fn$;
revoke all on function public.email_sister_companies(uuid) from public, anon;

-- reference numbers in a free-text field: tokens of 6+ characters with 4+ digits
-- ("P4321842", "2000124544", "SDPX20261016", "EU/PI/25/06/267", "PRO/ALG-26-02176-0");
-- runs like "4412204-4412209" also give each side.
create or replace function public.email_ref_tokens(p_text text) returns text[]
  language sql immutable set search_path = public as $fn$
  select coalesce(array_agg(distinct t), '{}') from (
    select upper(m[1]) t from regexp_matches(coalesce(p_text, ''), '([A-Za-z0-9][A-Za-z0-9/._-]*[0-9][A-Za-z0-9/._-]*)', 'g') m
    union all
    select upper(s) from regexp_matches(coalesce(p_text, ''), '([A-Za-z0-9][A-Za-z0-9/._-]*[0-9][A-Za-z0-9/._-]*)', 'g') m,
           regexp_split_to_table(m[1], '[-/,]') s
  ) x
  where length(t) >= 6 and length(regexp_replace(t, '[^0-9]', '', 'g')) >= 4
    and t !~ '^[0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}$' and t !~ '^[0-9]{1,2}[-/.][0-9]{1,2}[-/.][0-9]{2,4}$'
$fn$;

create or replace function public.email_autolink_more(p_email uuid) returns void
  language plpgsql security definer set search_path = public as $fn$
declare e public.email_messages; hay text; dom text; r record; cnt int; rid uuid; rco uuid; rpart uuid; v text;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return; end if;
  hay := upper(coalesce(e.subject, '') || ' ' || left(coalesce(e.body_text, ''), 30000));
  dom := lower(split_part(case when e.direction = 'in' then e.from_email else coalesce(e.to_emails[1], '') end, '@', 2));

  -- 16. purchase orders by the supplier reference kept on the order, found anywhere in the mail
  cnt := 0;
  for r in select po.id, po.company_id, po.partner_id, t
             from public.purchase_orders po, unnest(public.email_ref_tokens(po.note)) t
            where po.company_id in (select public.email_sister_companies(e.company_id))
              and coalesce(po.state, '') <> 'cancel'
              and position(t in hay) > 0 loop
    insert into public.email_links(email_id, company_id, entity, entity_id, reason)
    values (e.id, e.company_id, 'purchase_order', r.id, 'Supplier reference ' || r.t) on conflict do nothing;
    if rid is distinct from r.id then cnt := cnt + 1; rid := r.id; rco := r.company_id; rpart := r.partner_id; end if;
  end loop;
  -- one order matched and the sender is the supplier: learn the supplier's domain
  if cnt = 1 and e.direction = 'in' and dom <> '' and dom not in (select x from public.email_public_domains() x)
     and dom <> lower(split_part(e.mailbox, '@', 2))
     and not exists (select 1 from public.email_domains d where d.domain = dom and d.company_id in (select public.email_sister_companies(e.company_id)))
     -- only when the domain carries the supplier's name (saint-gobain.com for Saint Gobain): a bank,
     -- a forwarder or a consultant quoting the order number must not become the supplier
     and exists (select 1 from public.partners p where p.id = rpart
                  and length(regexp_replace(lower(split_part(trim(p.name), ' ', 1)), '[^a-z0-9]', '', 'g')) >= 4
                  and position(regexp_replace(lower(split_part(trim(p.name), ' ', 1)), '[^a-z0-9]', '', 'g')
                               in regexp_replace(dom, '[^a-z0-9]', '', 'g')) > 0) then
    insert into public.email_domains(company_id, domain, partner_id) values (rco, dom, rpart) on conflict do nothing;
    insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'partner', rpart, 'Supplier of the order') on conflict do nothing;
  end if;

  -- 17. projects in sister companies: code (3+ characters, any case) or a distinctive part of the name
  select count(distinct p.id), min(p.id::text)::uuid into cnt, rid
    from public.projects p
   where p.company_id in (select public.email_sister_companies(e.company_id)) and coalesce(p.is_active, true)
     and exists (
       select 1 from (
         select upper(p.code) k where length(coalesce(p.code, '')) >= 3
         union all
         select upper(trim(s)) from regexp_split_to_table(coalesce(p.name, ''), '\s+[-/]\s+') s where length(trim(s)) >= 5
       ) keys
       where coalesce(e.subject, '') ~* ('\m' || regexp_replace(keys.k, '([.\\+*?\[^\]$(){}=!<>|:-])', '\\\1', 'g') || '\M')
         -- a key shared by two projects ("Warehouse") identifies neither
         and (select count(*) from public.projects p2
               where p2.company_id in (select public.email_sister_companies(e.company_id)) and coalesce(p2.is_active, true)
                 and (upper(coalesce(p2.code, '')) = keys.k or upper(p2.name) ~ ('\m' || regexp_replace(keys.k, '([.\\+*?\[^\]$(){}=!<>|:-])', '\\\1', 'g') || '\M'))) = 1);
  if cnt = 1 and not exists (select 1 from public.email_links where email_id = e.id and entity = 'project') then
    insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'project', rid, 'Project in subject') on conflict do nothing;
  end if;

  -- 17b. tenders (bids not yet won) by a distinctive part of their name ("Tilal views")
  select count(distinct t.id), min(t.id::text)::uuid into cnt, rid
    from public.tenders t
   where t.company_id in (select public.email_sister_companies(e.company_id))
     and exists (
       select 1 from (
         select upper(trim(s)) k from regexp_split_to_table(coalesce(t.name, ''), '\s+[-/]\s+') s where length(trim(s)) >= 5
         union select upper(trim(t.name)) where length(trim(coalesce(t.name, ''))) >= 5
       ) keys
       where coalesce(e.subject, '') ~* ('\m' || regexp_replace(keys.k, '([.\\+*?\[^\]$(){}=!<>|:-])', '\\\1', 'g') || '\M')
         and (select count(*) from public.tenders t2
               where t2.company_id in (select public.email_sister_companies(e.company_id))
                 and upper(t2.name) ~ ('\m' || regexp_replace(keys.k, '([.\\+*?\[^\]$(){}=!<>|:-])', '\\\1', 'g') || '\M')) = 1);
  if cnt = 1 and not exists (select 1 from public.email_links where email_id = e.id and entity in ('tender', 'project')) then
    insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'tender', rid, 'Tender name in subject') on conflict do nothing;
  end if;

  -- 18. the conversation: what earlier mail of the same thread is linked to (not people)
  if coalesce(e.conversation_id, '') <> '' then
    insert into public.email_links(email_id, company_id, entity, entity_id, reason)
    select distinct on (l.entity, l.entity_id) e.id, e.company_id, l.entity, l.entity_id, 'Same conversation'
      from public.email_messages o join public.email_links l on l.email_id = o.id
     where o.company_id = e.company_id and o.conversation_id = e.conversation_id and o.id <> e.id
       and l.entity not in ('applicant', 'employee', 'trip', 'transfer')
    on conflict do nothing;
  end if;
end $fn$;
revoke all on function public.email_autolink_more(uuid) from public, anon;

create or replace function public.email_autolink(p_email uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e public.email_messages; n int := 0; v text; dom text; pid uuid; cnt int; rid uuid;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;

  -- 1. purchase order numbers
  for v in select jsonb_array_elements_text(e.refs->'po') loop
    insert into public.email_links(email_id, company_id, entity, entity_id, reason)
    select e.id, e.company_id, 'purchase_order', po.id, 'PO number ' || v
      from public.purchase_orders po where po.company_id = e.company_id and upper(po.number) = v
    on conflict do nothing;
  end loop;

  -- 2. supplier references kept on the PO (PI / SO / offer numbers in the Reference field)
  for v in select jsonb_array_elements_text(e.refs->'nums') loop
    select count(*), min(po.id::text)::uuid into cnt, rid from public.purchase_orders po
     where po.company_id = e.company_id and length(v) >= 6 and (po.note ilike '%' || v || '%' or po.narration ilike '%' || v || '%');
    if cnt = 1 then
      insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'purchase_order', rid, 'Supplier reference ' || v) on conflict do nothing;
    end if;
    select count(*), min(s.id::text)::uuid into cnt, rid from public.shipments s
     where s.company_id = e.company_id and length(v) >= 6 and (s.bl_no ilike '%' || v || '%' or s.container_no ilike '%' || v || '%' or s.notes ilike '%' || v || '%');
    if cnt = 1 then
      insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'shipment', rid, 'Shipment reference ' || v) on conflict do nothing;
    end if;
  end loop;

  -- 3. container numbers
  for v in select jsonb_array_elements_text(e.refs->'container') loop
    insert into public.email_links(email_id, company_id, entity, entity_id, reason)
    select e.id, e.company_id, 'shipment', s.id, 'Container ' || v
      from public.shipments s where s.company_id = e.company_id and upper(coalesce(s.container_no, '')) like '%' || v || '%'
    on conflict do nothing;
  end loop;

  -- 4. projects: AV number in the code or name, else the project code / short name as a whole word
  for v in select jsonb_array_elements_text(e.refs->'av') loop
    select count(*), min(p.id::text)::uuid into cnt, rid from public.projects p
     where p.company_id = e.company_id and (upper(coalesce(p.code, '')) = upper(v) or p.name ilike '%' || v || '%');
    if cnt = 1 then
      insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'project', rid, 'Quotation ' || v) on conflict do nothing;
    end if;
  end loop;
  select count(*), min(p.id::text)::uuid into cnt, rid from public.projects p
   where p.company_id = e.company_id and coalesce(p.is_active, true)
     and (   (length(coalesce(p.code, '')) >= 3 and e.subject ~ ('\m' || regexp_replace(p.code, '([.\\+*?\[^\]$(){}=!<>|:-])', '\\\1', 'g') || '\M'))
          or (p.name ~ '^[A-Z]{3,6}$' and e.subject ~ ('\m' || p.name || '\M')));
  if cnt = 1 then
    insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'project', rid, 'Project name in subject') on conflict do nothing;
  end if;

  -- 5. partner: learned domain first, then a partner whose email or website carries the domain
  dom := lower(split_part(case when e.direction = 'in' then e.from_email else coalesce(e.to_emails[1], '') end, '@', 2));
  if dom <> '' and dom not in (select x from public.email_public_domains() x)
     and dom <> lower(split_part(e.mailbox, '@', 2)) then
    select d.partner_id into pid from public.email_domains d where d.company_id = e.company_id and d.domain = dom;
    if pid is null then
      -- learned in a sister company (an order placed by ALGECO CAMEROON, the mail read in ALGECO S.A.R.L)
      select count(*), min(d.partner_id::text)::uuid into cnt, rid from public.email_domains d
       where d.domain = dom and d.company_id in (select public.email_sister_companies(e.company_id));
      if cnt = 1 then pid := rid; end if;
    end if;
    if pid is null then
      select count(*), min(p.id::text)::uuid into cnt, rid from public.partners p join public.companies co on co.id = e.company_id
       where p.org_id = co.org_id and coalesce(p.is_active, true)
         and (lower(split_part(coalesce(p.email, ''), '@', 2)) = dom or lower(coalesce(p.website, '')) like '%' || dom || '%');
      if cnt = 1 then pid := rid; end if;
    end if;
    if pid is not null then
      insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'partner', pid, 'Sender domain ' || dom) on conflict do nothing;
    end if;
  end if;

  -- 6. applicants by exact address
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  select e.id, e.company_id, 'applicant', a.id, 'Applicant address'
    from public.applicants a
   where a.company_id = e.company_id and e.direction = 'in' and e.from_email <> '' and lower(a.email) = lower(e.from_email)
  on conflict do nothing;

  -- 7. quotations: an offer sent becomes a tender revision (273)
  perform public.email_capture_tender(e.id);

  -- 8. NCRs by the client's reference in the subject (275)
  perform public.email_capture_ncr(e.id);

  -- 9. letters and notices by their printed reference (276)
  perform public.email_capture_letter(e.id);

  -- 10. guarantees and letters of credit by bank reference (277)
  perform public.email_capture_guarantee(e.id);

  -- 11. bank transfers: a SWIFT MT103 copy in the body (279)
  perform public.email_capture_transfer(e.id);

  -- 12. submittals: our ref or the consultant's number in the subject; a reply sets the code (281)
  perform public.email_capture_submittal(e.id);

  -- 13. statements of account received from a known partner (282)
  perform public.email_capture_statement(e.id);

  -- 14. a new person at a known company: contact from the sender and their signature (283)
  perform public.email_capture_contact(e.id);

  -- 15. airline ticket: a booked business trip (284)
  perform public.email_capture_trip(e.id);

  -- 16-18. supplier references in the body, project names, the rest of the conversation (288)
  perform public.email_autolink_more(e.id);

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $function$

;

-- 2026-12-20 first run learnt two wrong domains before the name check existed: undo them
delete from public.email_links l using public.email_domains d
 where d.domain in ('bankaudi.com.lb', 'josephgroup.ae') and l.entity = 'partner' and l.entity_id = d.partner_id
   and l.reason in ('Supplier of the order', 'Sender domain ' || d.domain);
delete from public.email_domains where domain in ('bankaudi.com.lb', 'josephgroup.ae');

-- re-read every stored email with the new rules (links only; nothing else changes)
do $$ declare x record; begin
  for x in select id from public.email_messages order by sent_at loop perform public.email_autolink(x.id); end loop;
end $$;

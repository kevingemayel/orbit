-- ============================================================================
--  283  Contacts from email signatures (email capture step G6)
--
--  An inbound email from someone Orbit does not know yet, at a company it does
--  know (email_domains, or a company contact whose own email is on that domain),
--  becomes a person under that company: name and address from the sender, job
--  title and phone numbers read from their signature (the lines under their name
--  in the newest part of the mail, before any quoted reply).
--  Free mail domains never map to a company. Nothing is overwritten: a person
--  who already exists (same email in the company) only gets empty fields filled.
--  email_capture_contact = autolink step 14.
-- ============================================================================

-- @chunk
create or replace function public.email_free_domain(d text)
returns boolean language sql immutable as $$
  select lower(coalesce(d, '')) in ('gmail.com','googlemail.com','hotmail.com','outlook.com','live.com','yahoo.com',
    'yahoo.fr','icloud.com','me.com','msn.com','aol.com','proton.me','protonmail.com','gmx.com','hotmail.fr','idm.net.lb','terra.net.lb')
$$;

-- The newest part of a mail body: everything before the first quoted header.
create or replace function public.email_top_text(b text)
returns text language sql immutable as $$
  select (regexp_split_to_array(coalesce(b, ''),
    '(\n\s*From:\s|\n\s*De\s*:\s|\n\s*-----\s*Original Message|\nOn [^\n]{5,120} wrote:|\nLe [^\n]{5,120} a .crit\s*:)', 'i'))[1]
$$;

-- Title and phones from the signature block under the sender's name.
create or replace function public.email_signature(p_body text, p_name text)
returns jsonb language plpgsql immutable as $$
declare top text; lines text[]; i int; j int; ln text; first text; title text; phone text; mobile text; nm text; started boolean := false; n int := 0;
begin
  top := public.email_top_text(p_body);
  lines := regexp_split_to_array(top, '\s*\n\s*');
  nm := lower(btrim(regexp_replace(coalesce(p_name, ''), '\s*\(.*\)\s*', '', 'g')));
  first := split_part(nm, ' ', 1);
  if length(first) < 3 then return '{}'::jsonb; end if;
  -- the last line that carries the sender's name starts the signature
  for i in reverse coalesce(array_length(lines, 1), 0) .. 1 loop
    ln := lower(btrim(lines[i]));
    if length(ln) between 3 and 60 and strpos(ln, first) > 0 and ln !~ '(dear|regards|hello|hi |thank)' then
      j := i; started := true; exit;
    end if;
  end loop;
  if not started then return '{}'::jsonb; end if;
  for i in j + 1 .. least(j + 9, coalesce(array_length(lines, 1), 0)) loop
    ln := btrim(regexp_replace(lines[i], '[_*|]+', ' ', 'g'));
    if ln = '' then continue; end if;
    n := n + 1;
    if mobile is null and ln ~* '(mob|mobile|cell|gsm|m\s*[:.])' and ln ~ '\+?\d[\d\s().-]{6,}' then
      mobile := btrim(substring(ln from '(\+?\d[\d\s().-]{6,}\d)'));
    elsif phone is null and ln ~* '(tel|phone|direct|office|t\s*[:.]|d\s*[:.])' and ln ~ '\+?\d[\d\s().-]{6,}' then
      phone := btrim(substring(ln from '(\+?\d[\d\s().-]{6,}\d)'));
    elsif title is null and n <= 2 and ln !~ '[@\d]' and length(ln) between 3 and 60 and ln !~* '(www\.|http|s\.?a\.?l|sarl|llc|ltd|limited|inc\.?$|gmbh|group|company)' then
      title := ln;
    elsif phone is null and mobile is null and ln ~ '^\+?\d[\d\s().-]{6,}\d$' then
      phone := ln;
    end if;
  end loop;
  return jsonb_strip_nulls(jsonb_build_object('title', title, 'phone', phone, 'mobile', mobile));
end $$;

-- @chunk
create or replace function public.email_capture_contact(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; dom text; emp uuid; sig jsonb; pid uuid; nm text; oid uuid;
begin
  select * into e from public.email_messages where id = p_email;
  if not found or e.direction <> 'in' or coalesce(e.from_email, '') !~ '@' then return 0; end if;
  dom := lower(split_part(e.from_email, '@', 2));
  if dom = lower(split_part(coalesce(e.mailbox, ''), '@', 2)) or public.email_free_domain(dom) then return 0; end if;
  -- automated senders are not people
  if lower(e.from_email) ~ '^(no-?reply|do-?not-?reply|notification|mailer|info|admin|support|accounts?|billing|newsletter|marketing|all_)' then return 0; end if;
  select d.partner_id into emp from public.email_domains d where d.company_id = e.company_id and lower(d.domain) = dom limit 1;
  if emp is null then
    select p.id into emp from public.partners p
     where p.company_id = e.company_id and coalesce(p.contact_kind, 'company') = 'company'
       and lower(split_part(coalesce(p.email, ''), '@', 2)) = dom
     order by p.created_at limit 1;
  end if;
  if emp is null then return 0; end if;
  nm := btrim(regexp_replace(coalesce(nullif(e.from_name, ''), split_part(e.from_email, '@', 1)), '\s*\((.*)\)\s*$', ''));
  if nm ~ '^.+,\s*.+$' then nm := btrim(split_part(nm, ',', 2)) || ' ' || btrim(split_part(nm, ',', 1)); end if;  -- "Last, First"
  sig := public.email_signature(e.body_text, nm);
  select p.id into pid from public.partners p where p.company_id = e.company_id and lower(p.email) = lower(e.from_email) limit 1;
  if pid is null then
    insert into public.partners(org_id, company_id, name, is_company, contact_kind, employer_id, email, role_title, phone, mobile, notes)
    select c.org_id, e.company_id, nm, false, 'employee', emp, lower(e.from_email), sig->>'title', sig->>'phone', sig->>'mobile',
           'Added from an email of ' || to_char(e.sent_at, 'DD Mon YYYY') || ' (signature).'
      from public.companies c where c.id = e.company_id
    returning id into pid;
  else
    update public.partners p set role_title = coalesce(p.role_title, sig->>'title'), phone = coalesce(p.phone, sig->>'phone'),
           mobile = coalesce(p.mobile, sig->>'mobile'), employer_id = coalesce(p.employer_id, emp)
     where p.id = pid;
  end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'partner', pid, 'Sender') on conflict do nothing;
  return 1;
end $$;
revoke all on function public.email_capture_contact(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 282, plus step 14 (contacts from signatures)
CREATE OR REPLACE FUNCTION public.email_autolink(p_email uuid)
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $function$;

select 'signature contacts ready' as done;

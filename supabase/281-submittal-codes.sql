-- ============================================================================
--  281  Submittal response codes (email capture step G4)
--
--  submittals gets the consultant's answer as a code:
--    A Approved, B Approved as noted, C Revise and resubmit, D Not approved.
--  Setting the code sets the status (C = new status revise_resubmit), the
--  response date and, for C and D, a resubmit due date (+7 days).
--  client_ref = the number the main contractor or consultant gave it
--  (e.g. LAULAB-PMRC-SDS-A-079). email_capture_submittal = autolink step 12:
--  links mail that names our ref or client_ref; an inbound reply on a submitted
--  item sets the code from the returned file name (...-A.pdf) or a clear phrase.
-- ============================================================================

-- @chunk
alter table public.submittals
  add column if not exists response_code text,
  add column if not exists client_ref text,
  add column if not exists response_ref text,
  add column if not exists response_comments text,
  add column if not exists reviewer text,
  add column if not exists resubmit_due date,
  add column if not exists email_id uuid references public.email_messages(id) on delete set null,
  add column if not exists updated_at timestamptz default now();

do $$ begin
  alter table public.submittals add constraint submittals_code_chk check (response_code in ('A','B','C','D'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.submittals add constraint submittals_status_chk
    check (status in ('draft','submitted','approved','approved_comments','revise_resubmit','rejected','superseded'));
exception when duplicate_object then null; end $$;

-- codes for answers already given
update public.submittals set response_code = case status when 'approved' then 'A' when 'approved_comments' then 'B' when 'rejected' then 'D' end
 where response_code is null and status in ('approved','approved_comments','rejected');

create or replace function public.submittal_before()
returns trigger language plpgsql as $$
begin
  new.response_code := upper(nullif(btrim(new.response_code), ''));
  new.client_ref := nullif(btrim(new.client_ref), '');
  if new.response_code is not null and (tg_op = 'INSERT' or new.response_code is distinct from old.response_code) then
    if new.status is distinct from 'superseded' then
      new.status := case new.response_code when 'A' then 'approved' when 'B' then 'approved_comments'
                                           when 'C' then 'revise_resubmit' else 'rejected' end;
    end if;
    new.response_date := coalesce(new.response_date, current_date);
    if new.response_code in ('C','D') then new.resubmit_due := coalesce(new.resubmit_due, new.response_date + 7); end if;
  end if;
  -- a status button without a code still records the matching code
  if new.response_code is null or (tg_op = 'UPDATE' and new.response_code is not distinct from old.response_code
                                   and new.status is distinct from old.status
                                   and new.status in ('approved','approved_comments','revise_resubmit','rejected')) then
    new.response_code := case new.status when 'approved' then 'A' when 'approved_comments' then 'B'
                                         when 'revise_resubmit' then 'C' when 'rejected' then 'D' end;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists trg_submittal_before on public.submittals;
create trigger trg_submittal_before before insert or update on public.submittals
  for each row execute function public.submittal_before();

create index if not exists idx_submittals_client_ref on public.submittals(upper(client_ref));

-- @chunk
-- The ref without its revision suffix (ALG-PMRC-SDS-S-001-R00 -> ALG-PMRC-SDS-S-001).
create or replace function public.submittal_base_ref(r text)
returns text language sql immutable as $$
  select nullif(upper(regexp_replace(btrim(coalesce(r, '')), '[-_ ]?R(EV)?[-_. ]?\d{1,3}$', '', 'i')), '')
$$;

create or replace function public.email_capture_submittal(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; oid uuid; s record; txt text; subj text; code text; att text; n int := 0; own boolean;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;
  select org_id into oid from public.companies where id = e.company_id;
  subj := upper(coalesce(e.subject, ''));
  txt := upper(coalesce(e.subject, '') || ' ' || coalesce(e.body_text, ''));
  for s in
    select x.* from public.submittals x join public.companies c on c.id = x.company_id
     where c.org_id = oid
       and ((length(public.submittal_base_ref(x.ref)) >= 8 and strpos(txt, public.submittal_base_ref(x.ref)) > 0)
         or (length(x.client_ref) >= 6 and strpos(txt, upper(x.client_ref)) > 0))
  loop
    insert into public.email_links(email_id, company_id, entity, entity_id, reason)
    values (e.id, e.company_id, 'submittal', s.id, 'Submittal ' || coalesce(s.client_ref, s.ref, s.number))
    on conflict do nothing;
    n := n + 1;
    -- the answer: inbound, not from us, about the consultant's number in the subject, item still waiting
    own := lower(split_part(coalesce(e.from_email, ''), '@', 2)) = lower(split_part(coalesce(e.mailbox, ''), '@', 2));
    if e.direction = 'in' and not own and s.status = 'submitted' and s.client_ref is not null
       and strpos(subj, upper(s.client_ref)) > 0 then
      code := null;
      select upper(substring(a.name from '(?i)[-_ ]([ABCD])\.pdf$')) into att from public.email_attachments a
       where a.email_id = e.id and strpos(upper(a.name), upper(s.client_ref)) > 0
         and a.name ~* '[-_ ][ABCD]\.pdf$' limit 1;
      code := att;
      if code is null then
        code := case
          when txt ~ '(APPROVED AS NOTED|APPROVED WITH COMMENTS)' then 'B'
          when txt ~ 'REVISE (AND|&) RESUBMIT' then 'C'
          when txt ~ '(IS|ARE) NOT APPROVED|(IS|ARE) REJECTED' then 'D'
          when txt ~ '(IS|ARE|HAS BEEN|HAVE BEEN) APPROVED' then 'A' end;
      end if;
      if code is not null then
        update public.submittals set response_code = code, response_date = coalesce(e.sent_at::date, current_date),
               response_ref = left(e.subject, 200), email_id = e.id,
               response_comments = coalesce(response_comments || E'\n', '') || 'Code ' || code || ' read from email "' || left(coalesce(e.subject, ''), 150) || '" of ' || to_char(e.sent_at, 'DD Mon YYYY') || '.'
         where id = s.id and status = 'submitted';
      end if;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.email_capture_submittal(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 279, plus step 12 (submittals)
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $function$;

select 'submittal codes ready' as done;

-- 273: Quotation register on tenders.
-- Every offer the bidding team emails out (subject "AV.3682.26 Tilal views-R2",
-- PDF attached) becomes a revision of the tender with that number, so the
-- tender list is the register of every quote sent: number, revisions, who it
-- went to, when, offered amount, outcome. Filled from the email Inbox (272);
-- people can also add a revision by hand.

-- @chunk
alter table public.tenders add column if not exists offered_amount numeric;
alter table public.tenders add column if not exists offered_currency text;
alter table public.tenders add column if not exists revision int;
alter table public.tenders add column if not exists last_sent_at timestamptz;
alter table public.tenders add column if not exists contact_email text;
alter table public.tenders add column if not exists contact_name text;

-- one tender per number per company (blank numbers are left alone)
create unique index if not exists tenders_company_number_uq on public.tenders(company_id, upper(number)) where coalesce(number, '') <> '';

create table if not exists public.tender_revisions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  tender_id uuid not null references public.tenders(id) on delete cascade,
  revision int not null default 0,
  variant text,
  title text,
  sent_at timestamptz,
  sent_by text,
  sent_to text[] not null default '{}',
  amount numeric,
  currency text,
  email_id uuid references public.email_messages(id) on delete set null,
  files text[] not null default '{}',
  note text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index if not exists tender_revisions_email_uq on public.tender_revisions(tender_id, email_id) where email_id is not null;
create index if not exists tender_revisions_tender_idx on public.tender_revisions(tender_id, sent_at);

alter table public.tender_revisions enable row level security;
drop policy if exists tr_sel on public.tender_revisions;
create policy tr_sel on public.tender_revisions for select using (company_id in (select public.my_view_company_ids('{estimation,sales}')));
drop policy if exists tr_ins on public.tender_revisions;
create policy tr_ins on public.tender_revisions for insert with check (public.can_write_app(company_id, '{estimation,sales}'));
drop policy if exists tr_upd on public.tender_revisions;
create policy tr_upd on public.tender_revisions for update using (public.can_write_app(company_id, '{estimation,sales}')) with check (public.can_write_app(company_id, '{estimation,sales}'));
drop policy if exists tr_del on public.tender_revisions;
create policy tr_del on public.tender_revisions for delete using (public.can_write_app(company_id, '{estimation,sales}'));
grant select, insert, update, delete on public.tender_revisions to authenticated;

drop trigger if exists trg_audit on public.tender_revisions;
create trigger trg_audit after insert or update or delete on public.tender_revisions for each row execute function public.audit_row();

-- @chunk
-- the tender header always shows its latest revision: number, last sent, amount
create or replace function public.tender_rev_sync()
returns trigger language plpgsql security definer set search_path = public as $$
declare tid uuid := coalesce(new.tender_id, old.tender_id); lr public.tender_revisions; la public.tender_revisions;
begin
  select * into lr from public.tender_revisions where tender_id = tid order by revision desc, sent_at desc nulls last limit 1;
  select * into la from public.tender_revisions where tender_id = tid and amount is not null order by revision desc, sent_at desc nulls last limit 1;
  update public.tenders t set
    revision = lr.revision,
    last_sent_at = (select max(sent_at) from public.tender_revisions where tender_id = tid),
    submitted_date = coalesce(t.submitted_date, (select min(sent_at)::date from public.tender_revisions where tender_id = tid)),
    offered_amount = la.amount,
    offered_currency = coalesce(la.currency, t.offered_currency),
    status = case when coalesce(t.status, 'draft') = 'draft' and lr.id is not null then 'submitted' else t.status end
   where t.id = tid;
  return null;
end $$;
drop trigger if exists tender_rev_sync on public.tender_revisions;
create trigger tender_rev_sync after insert or update or delete on public.tender_revisions for each row execute function public.tender_rev_sync();

-- stamp company from the tender so a row can never cross companies
create or replace function public.tender_rev_before()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  select company_id into new.company_id from public.tenders where id = new.tender_id;
  if new.company_id is null then raise exception 'Tender not found'; end if;
  new.revision := greatest(coalesce(new.revision, 0), 0);
  return new;
end $$;
drop trigger if exists tender_rev_before on public.tender_revisions;
create trigger tender_rev_before before insert or update of tender_id on public.tender_revisions for each row execute function public.tender_rev_before();

-- @chunk
-- "RE: AV.3517.26 Feytroun project-R9" -> number AV.3517.26, title Feytroun project, revision 9
create or replace function public.tender_parse_subject(p_subject text)
returns jsonb language plpgsql immutable as $$
declare s text; m text[]; rest text; rv text[]; title text; variant text; rev int := 0;
begin
  s := regexp_replace(coalesce(p_subject, ''), '^\s*(((RE|FW|FWD|TR)\s*:)\s*)+', '', 'i');
  m := regexp_match(s, '^\s*AV\s?\.?\s?(\d{4})\.(\d{2})\s*[-_:]*\s*(.*)$', 'i');
  if m is null then return null; end if;
  rest := btrim(m[3]);
  rv := regexp_match(rest, '^(.*?)[\s_-]+R(\d{1,2})(?![0-9A-Za-z])\s*[-_]*\s*(.*)$', 'i');
  if rv is not null then title := btrim(rv[1]); rev := rv[2]::int; variant := nullif(btrim(rv[3]), '');
  else title := rest; end if;
  return jsonb_build_object('number', 'AV.' || m[1] || '.' || m[2], 'title', nullif(title, ''), 'revision', rev, 'variant', variant,
    'reply', s <> btrim(coalesce(p_subject, '')));
end $$;

-- @chunk
-- An email that sends an offer (our domain, not a reply or forward, a PDF attached)
-- becomes a revision; any other email carrying the number is linked to the tender.
create or replace function public.email_capture_tender(p_email uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare e public.email_messages; p jsonb; ours text; tid uuid; ext text; dom text; pid uuid; cnt int; rid uuid;
        prj uuid; lead uuid; v_files text[]; is_offer boolean; t public.tenders;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return null; end if;
  p := public.tender_parse_subject(e.subject);
  ours := lower(split_part(e.mailbox, '@', 2));
  if p is null then
    -- the number somewhere else in the subject: link only
    if jsonb_array_length(coalesce(e.refs->'av', '[]')) = 1 then
      select id into tid from public.tenders where company_id = e.company_id and upper(number) = upper(e.refs->'av'->>0);
      if tid is not null then
        insert into public.email_links(email_id, company_id, entity, entity_id, reason) values (e.id, e.company_id, 'tender', tid, 'Quotation ' || upper(e.refs->'av'->>0)) on conflict do nothing;
      end if;
    end if;
    return tid;
  end if;

  select array_agg(a.name order by a.name) into v_files from public.email_attachments a
   where a.email_id = e.id and not a.is_inline and a.name ~* '\.pdf$';
  is_offer := not (p->>'reply')::boolean and lower(split_part(e.from_email, '@', 2)) = ours and coalesce(array_length(v_files, 1), 0) > 0;

  select * into t from public.tenders where company_id = e.company_id and upper(number) = p->>'number';
  tid := t.id;
  if tid is null and not is_offer then return null; end if;

  -- who it went to: the first address outside our own domain
  select x into ext from unnest(e.to_emails || e.cc_emails) x where split_part(x, '@', 2) <> ours limit 1;
  dom := lower(split_part(coalesce(ext, ''), '@', 2));
  if dom <> '' and dom not in (select x from public.email_public_domains() x) then
    select d.partner_id into pid from public.email_domains d where d.company_id = e.company_id and d.domain = dom;
    if pid is null then
      select count(*), min(pp.id::text)::uuid into cnt, rid from public.partners pp join public.companies co on co.id = e.company_id
       where pp.org_id = co.org_id and coalesce(pp.is_active, true)
         and (lower(split_part(coalesce(pp.email, ''), '@', 2)) = dom or lower(coalesce(pp.website, '')) like '%' || dom || '%');
      if cnt = 1 then pid := rid; end if;
    end if;
  end if;
  if ext is not null then
    select count(*), min(l.id::text)::uuid into cnt, rid from public.crm_leads l where l.company_id = e.company_id and lower(l.email) = ext;
    if cnt = 1 then lead := rid; end if;
  end if;
  -- a project already carrying the number means the quote was won
  select count(*), min(pr.id::text)::uuid into cnt, rid from public.projects pr
   where pr.company_id = e.company_id and (upper(coalesce(pr.code, '')) = p->>'number' or upper(pr.name) like '%' || (p->>'number') || '%');
  if cnt = 1 then prj := rid; end if;

  if tid is null then
    insert into public.tenders(company_id, number, name, partner_id, status, tender_date, submitted_date, project_id, source_lead_id, contact_email, notes)
    values (e.company_id, p->>'number', coalesce(p->>'title', p->>'number'), pid, case when prj is not null then 'won' else 'submitted' end,
            e.sent_at::date, e.sent_at::date, prj, lead, ext, '')
    returning id into tid;
  else
    update public.tenders set
      partner_id = coalesce(partner_id, pid),
      source_lead_id = coalesce(source_lead_id, lead),
      contact_email = coalesce(contact_email, ext),
      project_id = coalesce(project_id, prj),
      -- keep the shortest title seen: variants add words ("Tilal views-Gutman")
      name = case when is_offer and p->>'title' is not null and (name = number or length(p->>'title') < length(name)) then p->>'title' else name end
     where id = tid;
  end if;

  if is_offer then
    -- a revision loaded earlier from the mailbox listing (same number, revision and
    -- variant, sent within 10 minutes, no email yet) gets this email instead of a twin
    update public.tender_revisions r set email_id = e.id, sent_to = e.to_emails, files = coalesce(v_files, '{}'), sent_by = e.from_email
     where r.id = (select r2.id from public.tender_revisions r2
                    where r2.tender_id = tid and r2.email_id is null and r2.revision = (p->>'revision')::int
                      and coalesce(r2.variant, '') = coalesce(p->>'variant', '')
                      and abs(extract(epoch from (r2.sent_at - e.sent_at))) <= 600
                    order by abs(extract(epoch from (r2.sent_at - e.sent_at))) limit 1);
    if found then
      insert into public.email_links(email_id, company_id, entity, entity_id, reason)
      values (e.id, e.company_id, 'tender', tid, 'Offer sent, ' || (p->>'number') || ' R' || (p->>'revision')) on conflict do nothing;
      return tid;
    end if;
    insert into public.tender_revisions(company_id, tender_id, revision, variant, title, sent_at, sent_by, sent_to, email_id, files)
    values (e.company_id, tid, (p->>'revision')::int, p->>'variant', btrim(regexp_replace(e.subject, '^\s*(((RE|FW|FWD|TR)\s*:)\s*)+', '', 'i')),
            e.sent_at, e.from_email, e.to_emails, e.id, coalesce(v_files, '{}'))
    on conflict (tender_id, email_id) where email_id is not null do nothing;
  end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'tender', tid, case when is_offer then 'Offer sent, ' || (p->>'number') || ' R' || (p->>'revision') else 'Quotation ' || (p->>'number') end)
  on conflict do nothing;
  return tid;
end $$;
revoke all on function public.email_capture_tender(uuid) from public, anon, authenticated;

-- @chunk
-- email_autolink from 272, with step 7 added
create or replace function public.email_autolink(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $$;
revoke all on function public.email_autolink(uuid) from public, anon, authenticated;

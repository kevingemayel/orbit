-- 272: Email capture - every business email stored once and linked to its records
-- ---------------------------------------------------------------------------
-- Why: most of a company's paper trail (supplier PIs, client payment
-- applications, NCRs, letters, freight bookings, bank transfers) arrives by
-- email and never reaches the ERP. This adds the backbone:
--   email_sources      which mailboxes / folders are read, and how far (delta link)
--   email_messages     one row per email, keyed on its internet message id
--   email_attachments  attachment metadata (file copies come later)
--   email_links        email <-> any record (project, PO, shipment, partner ...)
--   email_rules        per-company ignore / restrict rules (noise, personal, HR)
--   email_domains      sender domain -> partner, learned when someone links by hand
--
-- Nothing here posts money or creates documents: an email is only stored,
-- classified (a suggested kind plus the references found in its subject) and,
-- where a reference matches exactly one record, linked to it. People confirm
-- or correct in Documents > Inbox.
--
-- Isolation: company_id on every row, read through my_view_company_ids();
-- restricted emails (HR, salaries, anything a rule marks) are readable only by
-- the organisation's administrators (ask_is_manager). Ingestion runs through
-- SECURITY DEFINER functions: email_ingest() checks the shared cron secret
-- (Cloudflare function), email_ingest_rows() is callable by nobody but the
-- database owner (Claude sessions load mail with it through the Management API).
-- ---------------------------------------------------------------------------

create table if not exists public.email_sources (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  mailbox text not null,
  folder text not null default 'inbox' check (folder in ('inbox', 'sentitems')),
  label text not null default '',
  enabled boolean not null default true,
  since date not null default date '2026-01-01',
  delta_link text,
  last_sync_at timestamptz,
  last_count int,
  last_error text,
  created_at timestamptz not null default now(),
  unique (company_id, mailbox, folder)
);

create table if not exists public.email_messages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  internet_id text not null,
  graph_id text,
  conversation_id text,
  mailbox text not null default '',
  folder text not null default '',
  direction text not null default 'in' check (direction in ('in', 'out')),
  from_email text not null default '',
  from_name text not null default '',
  to_emails text[] not null default '{}',
  cc_emails text[] not null default '{}',
  subject text not null default '',
  sent_at timestamptz,
  snippet text not null default '',
  body_text text,
  has_attachments boolean not null default false,
  web_link text,
  kind text not null default 'other',
  refs jsonb not null default '{}'::jsonb,
  status text not null default 'new' check (status in ('new', 'linked', 'done', 'ignored')),
  restricted boolean not null default false,
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, internet_id)
);
create index if not exists email_messages_company_idx on public.email_messages (company_id, status, sent_at desc);
create index if not exists email_messages_conv_idx on public.email_messages (company_id, conversation_id);
create index if not exists email_messages_kind_idx on public.email_messages (company_id, kind, sent_at desc);

create table if not exists public.email_attachments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  email_id uuid not null references public.email_messages(id) on delete cascade,
  name text not null default '',
  mime text not null default '',
  bytes bigint,
  graph_att_id text,
  is_inline boolean not null default false,
  media_id uuid references public.media(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists email_attachments_email_idx on public.email_attachments (email_id);

create table if not exists public.email_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  email_id uuid not null references public.email_messages(id) on delete cascade,
  entity text not null check (entity in ('partner', 'project', 'lead', 'applicant', 'employee',
    'purchase_order', 'sale_order', 'invoice', 'payment', 'shipment', 'certificate',
    'variation', 'submittal', 'rfi', 'snag', 'tender')),
  entity_id uuid not null,
  how text not null default 'auto' check (how in ('auto', 'manual')),
  reason text not null default '',
  created_by uuid,
  created_at timestamptz not null default now(),
  unique (email_id, entity, entity_id)
);
create index if not exists email_links_entity_idx on public.email_links (entity, entity_id);
create index if not exists email_links_email_idx on public.email_links (email_id);

create table if not exists public.email_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  match_on text not null check (match_on in ('sender', 'subject')),
  pattern text not null,            -- case-insensitive regular expression
  action text not null check (action in ('ignore', 'restrict')),
  note text not null default '',
  created_at timestamptz not null default now(),
  unique (company_id, match_on, pattern)
);

create table if not exists public.email_domains (
  company_id uuid not null references public.companies(id) on delete cascade,
  domain text not null,
  partner_id uuid not null references public.partners(id) on delete cascade,
  learned_at timestamptz not null default now(),
  primary key (company_id, domain)
);

-- ---- visibility helper (definer: no RLS subquery inside a policy)
create or replace function public.email_visible(p_email uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.email_messages e
     where e.id = p_email
       and e.company_id in (select public.my_view_company_ids('{documents,projects,purchase,sales,crm,site,accounting}'::text[]))
       and (not e.restricted or public.ask_is_manager(e.company_id)))
$$;
revoke all on function public.email_visible(uuid) from public, anon;
grant execute on function public.email_visible(uuid) to authenticated;

alter table public.email_sources enable row level security;
alter table public.email_messages enable row level security;
alter table public.email_attachments enable row level security;
alter table public.email_links enable row level security;
alter table public.email_rules enable row level security;
alter table public.email_domains enable row level security;

drop policy if exists em_src_all on public.email_sources;
create policy em_src_all on public.email_sources for all to authenticated
  using (public.ask_is_manager(company_id)) with check (public.ask_is_manager(company_id));

drop policy if exists em_msg_r on public.email_messages;
drop policy if exists em_msg_u on public.email_messages;
create policy em_msg_r on public.email_messages for select to authenticated
  using (company_id in (select public.my_view_company_ids('{documents,projects,purchase,sales,crm,site,accounting}'::text[]))
         and (not restricted or public.ask_is_manager(company_id)));
-- people review (status) and may mark an email restricted; they never insert or delete
create policy em_msg_u on public.email_messages for update to authenticated
  using (public.can_write_app(company_id, '{documents,projects,purchase,sales,crm,site,accounting}'::text[])
         and (not restricted or public.ask_is_manager(company_id)))
  with check (public.can_write_app(company_id, '{documents,projects,purchase,sales,crm,site,accounting}'::text[]));

drop policy if exists em_att_r on public.email_attachments;
create policy em_att_r on public.email_attachments for select to authenticated
  using (public.email_visible(email_id));

drop policy if exists em_lnk_r on public.email_links;
drop policy if exists em_lnk_i on public.email_links;
drop policy if exists em_lnk_d on public.email_links;
create policy em_lnk_r on public.email_links for select to authenticated
  using (public.email_visible(email_id));
create policy em_lnk_i on public.email_links for insert to authenticated
  with check (public.email_visible(email_id)
              and public.can_write_app(company_id, '{documents,projects,purchase,sales,crm,site,accounting}'::text[]));
create policy em_lnk_d on public.email_links for delete to authenticated
  using (public.email_visible(email_id)
         and public.can_write_app(company_id, '{documents,projects,purchase,sales,crm,site,accounting}'::text[]));

drop policy if exists em_rule_all on public.email_rules;
create policy em_rule_all on public.email_rules for all to authenticated
  using (public.ask_is_manager(company_id)) with check (public.ask_is_manager(company_id));

drop policy if exists em_dom_r on public.email_domains;
create policy em_dom_r on public.email_domains for select to authenticated
  using (company_id in (select public.my_company_ids()));

-- audit like every other business table
drop trigger if exists trg_audit on public.email_links;
create trigger trg_audit after insert or update or delete on public.email_links for each row execute function public.audit_row();
drop trigger if exists trg_audit on public.email_messages;
create trigger trg_audit after update on public.email_messages for each row execute function public.audit_row();

-- @chunk
-- ---- stamp the link's author, learn sender domains, flip status to linked
create or replace function public.email_links_before()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.created_by is null then new.created_by := auth.uid(); end if;
  if auth.uid() is not null then new.how := 'manual'; end if;
  select e.company_id into new.company_id from public.email_messages e where e.id = new.email_id;
  return new;
end $$;
drop trigger if exists trg_email_links_before on public.email_links;
create trigger trg_email_links_before before insert on public.email_links
  for each row execute function public.email_links_before();

create or replace function public.email_links_after()
returns trigger language plpgsql security definer set search_path = public as $$
declare d text;
begin
  if tg_op = 'INSERT' then
    update public.email_messages set status = 'linked' where id = new.email_id and status = 'new';
    -- a person linking an email to a partner teaches Orbit that sender's domain
    if new.entity = 'partner' and new.how = 'manual' then
      select lower(split_part(e.from_email, '@', 2)) into d from public.email_messages e where e.id = new.email_id and e.direction = 'in';
      if d is not null and d <> '' and d not in (select x from public.email_public_domains() x) then
        insert into public.email_domains(company_id, domain, partner_id) values (new.company_id, d, new.entity_id)
        on conflict (company_id, domain) do update set partner_id = excluded.partner_id, learned_at = now();
      end if;
    end if;
    return new;
  end if;
  if not exists (select 1 from public.email_links l where l.email_id = old.email_id) then
    update public.email_messages set status = 'new' where id = old.email_id and status = 'linked';
  end if;
  return old;
end $$;

-- free-mail domains never identify a company
create or replace function public.email_public_domains()
returns setof text language sql immutable as $$
  select unnest(array['gmail.com','hotmail.com','outlook.com','yahoo.com','live.com','icloud.com','msn.com','aol.com','proton.me','protonmail.com'])
$$;

drop trigger if exists trg_email_links_after on public.email_links;
create trigger trg_email_links_after after insert or delete on public.email_links
  for each row execute function public.email_links_after();

-- @chunk
-- ---- classify: a suggested kind and the references found in the subject
create or replace function public.email_classify(p_subject text, p_from text, p_direction text)
returns jsonb language plpgsql immutable as $$
declare s text := coalesce(p_subject, ''); f text := lower(coalesce(p_from, '')); k text := 'other'; r jsonb := '{}'::jsonb; m text[];
begin
  -- references (each kept as an array of distinct values)
  select coalesce(jsonb_agg(distinct x[1]), '[]') into r from regexp_matches(s, '(AV\.\d{4}\.\d{2})', 'gi') x;
  r := jsonb_build_object('av', r);
  r := r || jsonb_build_object('ncr', (select coalesce(jsonb_agg(distinct upper(x[1])), '[]') from regexp_matches(s, '(NCR-[A-Z]{0,3}-?\d+(-[A-Z])?)', 'gi') x));
  r := r || jsonb_build_object('letter', (select coalesce(jsonb_agg(distinct upper(x[1])), '[]') from regexp_matches(s, '([A-Z]{2,4}-[A-Z]{2,5}-LTR-[0-9A-Z]+(-[0-9A-Z]+)*)(?![a-z])', 'g') x));
  r := r || jsonb_build_object('po', (select coalesce(jsonb_agg(distinct upper(x[1])), '[]') from regexp_matches(s, '(PO/\d{4}/\d{4})', 'gi') x));
  r := r || jsonb_build_object('ipc', (select coalesce(jsonb_agg(distinct x[2]), '[]') from regexp_matches(s, '(IPC\s*#?\s*|Application for Payment No\.?\s*|Payment Certificate No\.?\s*|PC\s+)(\d{1,3})\M', 'gi') x));
  r := r || jsonb_build_object('container', (select coalesce(jsonb_agg(distinct upper(x[1])), '[]') from regexp_matches(s, '\m([A-Z]{4}\d{7})\M', 'g') x));
  r := r || jsonb_build_object('doc', (select coalesce(jsonb_agg(distinct upper(x[1])), '[]') from regexp_matches(s, '\m((DS|DT|CN|MAR|SDS|ST|SHD|MS)-[A-Z0-9]+(-[A-Z0-9.]+)+)', 'gi') x));
  r := r || jsonb_build_object('nums', (select coalesce(jsonb_agg(distinct x[1]), '[]') from regexp_matches(s, '\m([A-Z]{0,8}\d{5,}[A-Z0-9-]*)\M', 'g') x));

  if f ~ '(jobalerts-noreply|messaging-digest|jobs-listings|messages-noreply)@linkedin\.com' or f ~ '^(noreply|no-reply|newsletter|news|marketing)@' then k := 'noise';
  elsif jsonb_array_length(r->'ncr') > 0 then k := 'ncr';
  elsif jsonb_array_length(r->'letter') > 0 or s ~* '\m(LETTER|formal notice|mise en demeure)\M' then k := 'letter';
  elsif s ~* '(\mIPC\s*#?\s*\d|application for payment|payment certificate|\mPC\s+\d+\M|progress certificate|d[eé]compte)' then k := 'certificate';
  elsif jsonb_array_length(r->'av') > 0 and p_direction = 'out' then k := 'quotation';
  elsif s ~* '(\mLC\M|letter of credit|cr[eé]dit documentaire|\mLCI\d|guarantee|garantie)' then k := 'lc';
  elsif s ~* '(transfer to|\mswift\M|remittance|virement|payment received|balance payment|down ?payment|advance payment)' then k := 'payment';
  elsif s ~* '(statement of account|\mSOA\M|relev[eé] de compte|reconciliation)' then k := 'soa';
  elsif s ~* '(invoice|factura|facture|proforma|preforma|\mPI\M|credit note|debit note)' then k := 'invoice';
  elsif s ~* '(purchase order|\mPO\M|order confirmation|\mSO\s?\d|auftrag|angebot|signed fabrication order)' then k := 'order';
  elsif jsonb_array_length(r->'container') > 0 or s ~* '(shipment|freight|container|booking|\mB/?L\M|\mAWB\M|tracking|\mTN#|routing order|customs|clearance|d[eé]douanement|\m40\s?(HQ|HC|OT)\M|\m20\s?(GP|DV)\M)' then k := 'shipment';
  elsif jsonb_array_length(r->'doc') > 0 or s ~* '(method statement|mode op[eé]ratoire|calculation note|note de calcul|shop drawing|submittal|material approval|\mRFI\M)' then k := 'submittal';
  elsif s ~* '(\mMOM\M|minutes of meeting|compte rendu|meeting agenda)' then k := 'meeting';
  elsif s ~* '(\mRFQ\M|request for (quotation|quote|proposal)|inquiry|iquiry|enquiry|tender|appel d.offres|\mVE\M proposal)' then k := 'rfq';
  elsif jsonb_array_length(r->'av') > 0 then k := 'quotation';
  elsif s ~* '(broken|replacement|leak|infiltration|defect|warranty|complaint)' then k := 'service';
  elsif s ~* '(salary|salaire|payroll|\mCV\M|curriculum|applicant|job application|recruit|interview|candidat|leave request)' or f ~ '@linkedin\.com$' then k := 'hr';
  end if;
  return jsonb_build_object('kind', k, 'refs', r);
end $$;

-- @chunk
-- ---- auto-link: only exact, single matches; never guesses between two records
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $$;
revoke all on function public.email_autolink(uuid) from public, anon, authenticated;

-- @chunk
-- ---- ingest: rows are Graph-shaped messages (see functions/api/mail-sync.js)
-- Each row: internetMessageId, id, conversationId, subject, from{emailAddress{address,name}},
-- toRecipients[], ccRecipients[], sentDateTime|receivedDateTime, bodyPreview, body_text,
-- hasAttachments, webLink, attachments[{id,name,contentType,size,isInline}].
create or replace function public.email_ingest_rows(p_company uuid, p_mailbox text, p_folder text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare x jsonb; nid uuid; c jsonb; dir text; frm text; inserted int := 0; skipped int := 0; ignored int := 0; restr boolean; subj text; a jsonb;
begin
  for x in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    if coalesce(x->>'internetMessageId', '') = '' then skipped := skipped + 1; continue; end if;
    frm := lower(coalesce(x#>>'{from,emailAddress,address}', x#>>'{sender,emailAddress,address}', ''));
    dir := case when p_folder = 'sentitems' or frm = lower(p_mailbox) then 'out' else 'in' end;
    subj := coalesce(x->>'subject', '');
    -- company rules: ignore drops the email entirely, restrict hides it from non-admins
    if exists (select 1 from public.email_rules r where r.company_id = p_company and r.action = 'ignore'
                and ((r.match_on = 'sender' and frm ~* r.pattern) or (r.match_on = 'subject' and subj ~* r.pattern))) then
      ignored := ignored + 1; continue;
    end if;
    restr := exists (select 1 from public.email_rules r where r.company_id = p_company and r.action = 'restrict'
                and ((r.match_on = 'sender' and frm ~* r.pattern) or (r.match_on = 'subject' and subj ~* r.pattern)));
    c := public.email_classify(subj, frm, dir);
    if c->>'kind' = 'noise' then ignored := ignored + 1; continue; end if;
    if c->>'kind' = 'hr' and subj ~* '(salary|salaire|payroll)' then restr := true; end if;
    insert into public.email_messages(company_id, internet_id, graph_id, conversation_id, mailbox, folder, direction,
      from_email, from_name, to_emails, cc_emails, subject, sent_at, snippet, body_text, has_attachments, web_link, kind, refs, restricted)
    values (p_company, x->>'internetMessageId', x->>'id', x->>'conversationId', lower(p_mailbox), p_folder, dir,
      frm, coalesce(x#>>'{from,emailAddress,name}', ''),
      coalesce((select array_agg(lower(t#>>'{emailAddress,address}')) from jsonb_array_elements(coalesce(x->'toRecipients', '[]')) t where t#>>'{emailAddress,address}' is not null), '{}'),
      coalesce((select array_agg(lower(t#>>'{emailAddress,address}')) from jsonb_array_elements(coalesce(x->'ccRecipients', '[]')) t where t#>>'{emailAddress,address}' is not null), '{}'),
      left(subj, 500), coalesce(nullif(x->>'sentDateTime', ''), nullif(x->>'receivedDateTime', ''))::timestamptz,
      left(coalesce(x->>'bodyPreview', ''), 600), left(x->>'body_text', 60000), coalesce((x->>'hasAttachments')::boolean, false),
      x->>'webLink', c->>'kind', c->'refs', restr)
    on conflict (company_id, internet_id) do nothing
    returning id into nid;
    if nid is null then skipped := skipped + 1; continue; end if;
    inserted := inserted + 1;
    for a in select * from jsonb_array_elements(coalesce(x->'attachments', '[]'::jsonb)) loop
      insert into public.email_attachments(company_id, email_id, name, mime, bytes, graph_att_id, is_inline)
      values (p_company, nid, left(coalesce(a->>'name', ''), 300), coalesce(a->>'contentType', ''), nullif(a->>'size', '')::bigint, a->>'id', coalesce((a->>'isInline')::boolean, false));
    end loop;
    perform public.email_autolink(nid);
    nid := null;
  end loop;
  return jsonb_build_object('inserted', inserted, 'skipped', skipped, 'ignored', ignored);
end $$;
revoke all on function public.email_ingest_rows(uuid, text, text, jsonb) from public, anon, authenticated;

-- the Cloudflare function's entry points, guarded by the shared cron secret
create or replace function public.email_sources_for_sync(p_secret text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k text;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'mailbox', s.mailbox,
            'folder', s.folder, 'since', s.since, 'delta_link', s.delta_link) order by s.last_sync_at nulls first)
           from public.email_sources s where s.enabled), '[]'::jsonb);
end $$;
revoke all on function public.email_sources_for_sync(text) from public;
grant execute on function public.email_sources_for_sync(text) to anon, authenticated;

create or replace function public.email_ingest(p_secret text, p_source uuid, p_rows jsonb, p_delta_link text, p_error text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k text; s public.email_sources; res jsonb := '{}'::jsonb;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  select * into s from public.email_sources where id = p_source;
  if not found then raise exception 'unknown source'; end if;
  if p_rows is not null then res := public.email_ingest_rows(s.company_id, s.mailbox, s.folder, p_rows); end if;
  update public.email_sources set
    delta_link = coalesce(nullif(p_delta_link, ''), delta_link),
    last_sync_at = now(), last_count = coalesce((res->>'inserted')::int, 0),
    last_error = nullif(left(coalesce(p_error, ''), 500), '')
   where id = p_source;
  return res;
end $$;
revoke all on function public.email_ingest(text, uuid, jsonb, text, text) from public;
grant execute on function public.email_ingest(text, uuid, jsonb, text, text) to anon, authenticated;

-- @chunk
-- ---- seeds for ALGECO S.A.R.L (Kevin asked to start the capture, 2026-12-19)
insert into public.email_sources(company_id, mailbox, folder, label, enabled)
select 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1', 'kevin@algecoltd.com', f, 'Kevin', true
  from unnest(array['inbox', 'sentitems']) f
 where exists (select 1 from public.companies where id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1')
on conflict do nothing;

insert into public.email_rules(company_id, match_on, pattern, action, note)
select 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1', m, p, a, n from (values
  ('sender', '@linkedin\.com$', 'ignore', 'LinkedIn alerts and digests (applicants arrive in Recruitment)'),
  ('sender', '@(lau\.edu\.lb)$', 'ignore', 'University mail is personal'),
  ('sender', '^(noreply|no-reply|newsletter|news|marketing|info)@(.+\.)?(hydro|technal)\.com$', 'ignore', 'Supplier newsletters'),
  ('subject', '(wedding|trip to paris|flight confirmation)', 'ignore', 'Personal'),
  ('subject', '(salary|salaire|payroll|paie)', 'restrict', 'Salaries: administrators only')
) v(m, p, a, n)
where exists (select 1 from public.companies where id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1')
on conflict do nothing;

-- hourly pull (the function answers "not configured" until the Microsoft 365 app is registered)
do $$ begin perform cron.unschedule('email-sync'); exception when others then null; end $$;
select cron.schedule('email-sync', '17 * * * *', $cron$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/mail-sync',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{}'::jsonb,
    timeout_milliseconds := 60000)
  where exists (select 1 from public.email_sources where enabled);
$cron$);

notify pgrst, 'reload schema';

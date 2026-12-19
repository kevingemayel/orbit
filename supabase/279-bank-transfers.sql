-- 279: Bank transfers register (supplier payments and other transfers by SWIFT).
-- One row per transfer as the bank's MT103 copy shows it: value date, currency and
-- amount sent, what was debited from our account and at what rate, the beneficiary,
-- the remittance text, the UETR (the transfer's worldwide unique id) and the bank's
-- own reference. Each transfer can be tied to a supplier, a purchase order, a bill
-- and a project, so a PO shows what was already paid against it.
-- A transfer is only RECORDED here: nothing reaches the ledger. Posting (supplier
-- advance against the bank account) waits for the accountant to confirm the
-- accounts; status 'posted' and payment_id are kept for that step.
-- Emails whose body holds an MT103 copy create the transfer (status recorded) or
-- link to the one with the same UETR.

-- @chunk
create table if not exists public.bank_transfers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  number text,
  direction text not null default 'out' check (direction in ('out', 'in')),
  status text not null default 'recorded' check (status in ('requested', 'recorded', 'posted', 'returned', 'cancelled')),
  partner_id uuid references public.partners(id) on delete set null,
  counterparty text,
  counterparty_account text,
  counterparty_bank text,
  purchase_order_id uuid references public.purchase_orders(id) on delete set null,
  invoice_id uuid references public.invoices(id) on delete set null,
  project_id uuid references public.projects(id) on delete set null,
  value_date date,
  currency_code text,
  amount numeric not null default 0,
  debit_currency text,
  debit_amount numeric,
  fx_rate numeric,
  our_bank text,
  our_account text,
  uetr text,
  bank_ref text,
  remittance text,
  charges text check (charges is null or charges in ('OUR', 'SHA', 'BEN')),
  payment_id uuid references public.payments(id) on delete set null,
  email_id uuid references public.email_messages(id) on delete set null,
  notes text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists bank_transfers_company_idx on public.bank_transfers(company_id, value_date desc);
create index if not exists bank_transfers_po_idx on public.bank_transfers(purchase_order_id);
create index if not exists bank_transfers_partner_idx on public.bank_transfers(partner_id);
create unique index if not exists bank_transfers_uetr_uq on public.bank_transfers(company_id, lower(uetr)) where coalesce(uetr, '') <> '';

alter table public.bank_transfers enable row level security;
drop policy if exists bt_sel on public.bank_transfers;
create policy bt_sel on public.bank_transfers for select using (company_id in (select public.my_view_company_ids('{accounting,purchase}')));
drop policy if exists bt_ins on public.bank_transfers;
create policy bt_ins on public.bank_transfers for insert with check (public.can_write_app(company_id, '{accounting,purchase}'));
drop policy if exists bt_upd on public.bank_transfers;
create policy bt_upd on public.bank_transfers for update using (public.can_write_app(company_id, '{accounting,purchase}')) with check (public.can_write_app(company_id, '{accounting,purchase}'));
drop policy if exists bt_del on public.bank_transfers;
create policy bt_del on public.bank_transfers for delete using (public.can_write_app(company_id, '{accounting,purchase}'));
grant select, insert, update, delete on public.bank_transfers to authenticated;
drop trigger if exists trg_audit on public.bank_transfers;
create trigger trg_audit after insert or update or delete on public.bank_transfers for each row execute function public.audit_row();

create or replace function public.bank_transfer_before()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.uetr := nullif(lower(trim(coalesce(new.uetr, ''))), '');
  new.bank_ref := nullif(trim(coalesce(new.bank_ref, '')), '');
  new.currency_code := upper(nullif(trim(coalesce(new.currency_code, '')), ''));
  new.debit_currency := upper(nullif(trim(coalesce(new.debit_currency, '')), ''));
  if new.currency_code is null then select currency_code into new.currency_code from public.companies where id = new.company_id; end if;
  if new.purchase_order_id is not null and not exists (select 1 from public.purchase_orders where id = new.purchase_order_id and company_id = new.company_id) then
    raise exception 'That purchase order belongs to another company';
  end if;
  if new.invoice_id is not null and not exists (select 1 from public.invoices where id = new.invoice_id and company_id = new.company_id) then
    raise exception 'That bill belongs to another company';
  end if;
  -- the supplier follows the purchase order when none is given
  if new.partner_id is null and new.purchase_order_id is not null then
    select partner_id into new.partner_id from public.purchase_orders where id = new.purchase_order_id;
  end if;
  return new;
end $$;
drop trigger if exists bank_transfer_before on public.bank_transfers;
create trigger bank_transfer_before before insert or update on public.bank_transfers for each row execute function public.bank_transfer_before();

alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity = any (array['partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment','shipment','certificate','variation','submittal','rfi','snag','tender','ncr','letter','meeting','guarantee','transfer']));

-- @chunk
-- Next register number TRF/<year>/<nnnn>, per company and year.
create or replace function public.bank_transfer_next_number(p_company uuid, p_date date)
returns text language sql stable security definer set search_path = public as $$
  select 'TRF/' || to_char(p_date, 'YYYY') || '/' || lpad((coalesce(max(nullif(split_part(number, '/', 3), '')::int), 0) + 1)::text, 4, '0')
    from public.bank_transfers
   where company_id = p_company and number like 'TRF/' || to_char(p_date, 'YYYY') || '/%' and split_part(number, '/', 3) ~ '^[0-9]+$'
$$;
revoke all on function public.bank_transfer_next_number(uuid, date) from public, anon;

-- @chunk
-- Reads the first SWIFT MT103 copy in a text (the newest one when a thread quotes
-- older mails below). Returns null when there is none. Field tags as the bank
-- prints them: ":32A:" value date (YYMMDD), currency and amount with a decimal
-- comma; ":33B:" instructed amount; ":36:" rate; ":50K:"/":50F:" ordering customer;
-- ":59:" beneficiary; ":70:" remittance; ":71A:" charges; ":20:" sender's reference.
create or replace function public.bank_transfer_parse(p_text text)
returns jsonb language plpgsql immutable set search_path = public as $$
declare t text; m text[]; blk text; i int; f50 text; f59 text; f70 text; f20 text; uetr text; amt numeric; ccy text; vd date;
        a33 text[]; rate text; chg text; ben_acct text; ben_name text; ord_acct text; ord_name text;
begin
  if p_text is null or position(':32A:' in p_text) = 0 then return null; end if;
  t := regexp_replace(p_text, E'\r', '', 'g');
  -- cut at the first block: from the UETR / header to the end of :71A:
  i := position(':32A:' in t);
  blk := substr(t, greatest(1, i - 1500), 4000);
  uetr := lower((regexp_match(blk, '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})'))[1]);
  blk := substr(t, i);
  -- PostgreSQL takes the greediness of a whole pattern from its first quantifier,
  -- so these patterns use only greedy ones
  m := regexp_match(blk, ':32A:[^0-9]*([0-9]{6})\s*([A-Z]{3})\s*([0-9.]+(,[0-9]*)?)');
  if m is null then return null; end if;
  begin vd := to_date(m[1], 'YYMMDD'); exception when others then vd := null; end;
  ccy := m[2];
  amt := nullif(replace(replace(m[3], '.', ''), ',', '.'), '')::numeric;
  -- each field runs to the next ":NN?:" tag
  f20 := (regexp_match(substr(t, greatest(1, i - 600), 600), ':20:\s*(?:Sender.s Reference)?\s*([A-Z0-9/-]+)'))[1];
  a33 := regexp_match(blk, ':33B:\s*(Currency/Instructed Amount)?\s*([A-Z]{3})\s*([0-9.]+(,[0-9]*)?)');
  if a33 is not null then a33 := array[a33[2], a33[3]]; end if;
  rate := (regexp_match(blk, ':36:[^0-9]*([0-9]+(?:,[0-9]+)?)'))[1];
  f50 := (regexp_match(blk, ':50[AFK]:(.*?)(?=:5[2-9][A-Z]?:)', 's'))[1];
  f59 := (regexp_match(blk, ':59[AF]?:(.*?)(?=:7[0-9][A-Z]?:)', 's'))[1];
  f70 := (regexp_match(blk, ':70:(.*?)(?=:7[1-9][A-Z]?:)', 's'))[1];
  chg := (regexp_match(blk, ':71A:[^A-Z]*(?:Details of Charges)?\s*(OUR|SHA|BEN)'))[1];
  f50 := regexp_replace(coalesce(f50, ''), '^\s*(Ordering Customer[^\n]*)?', '');
  f59 := regexp_replace(coalesce(f59, ''), '^\s*(Beneficiary Customer[^\n]*)?', '');
  f70 := btrim(regexp_replace(regexp_replace(coalesce(f70, ''), '^\s*Remittance Information', ''), '\s+', ' ', 'g'));
  ord_acct := (regexp_match(f50, '/([A-Z0-9]{8,34})'))[1];
  ord_name := btrim((regexp_match(f50, '1/([^\n]+)'))[1]);
  ben_acct := (regexp_match(f59, '/([A-Z0-9]{6,34})'))[1];
  ben_name := btrim((regexp_match(f59, '/[A-Z0-9]{6,34}\s*\n\s*([^\n]+)'))[1]);
  if ben_name is null then ben_name := btrim((regexp_match(f59, '^\s*([^\n/][^\n]*)'))[1]); end if;
  return jsonb_build_object(
    'uetr', uetr, 'value_date', vd, 'currency_code', ccy, 'amount', amt,
    'instructed_currency', a33[1], 'instructed_amount', nullif(replace(replace(coalesce(a33[2], ''), '.', ''), ',', '.'), '')::numeric,
    'fx_rate', nullif(replace(coalesce(rate, ''), ',', '.'), '')::numeric,
    'ordering_account', ord_acct, 'ordering_name', ord_name,
    'beneficiary_account', ben_acct, 'beneficiary_name', ben_name,
    'remittance', nullif(f70, ''), 'charges', chg, 'bank_ref', f20);
end $$;

-- @chunk
-- Supplier guess for a beneficiary name: a partner of the company whose name's
-- first distinctive word (4+ letters) appears as a word in the beneficiary.
create or replace function public.bank_transfer_partner(p_company uuid, p_name text)
returns uuid language sql stable security definer set search_path = public as $$
  select p.id from public.partners p
   where p.company_id = p_company and coalesce(p_name, '') <> ''
     and length(split_part(regexp_replace(upper(p.name), '[^A-Z0-9 ]', ' ', 'g'), ' ', 1)) >= 4
     and split_part(regexp_replace(upper(p.name), '[^A-Z0-9 ]', ' ', 'g'), ' ', 1) not in ('ALGECO', 'GROUP', 'TRADING', 'COMPANY', 'GENERAL', 'INTERNATIONAL', 'GLOBAL')
     and (' ' || regexp_replace(upper(p_name), '[^A-Z0-9 ]', ' ', 'g') || ' ') like '% ' || split_part(regexp_replace(upper(p.name), '[^A-Z0-9 ]', ' ', 'g'), ' ', 1) || ' %'
   order by (select count(*) from public.purchase_orders po where po.partner_id = p.id and po.state in ('purchase', 'sent', 'draft')) desc, p.created_at
   limit 1
$$;
revoke all on function public.bank_transfer_partner(uuid, text) from public, anon;

-- @chunk
-- An email whose body holds an MT103 copy: link it to the transfer with the same
-- UETR anywhere in the organisation, or record a new transfer in the email's
-- company. Direction: out when our company is the ordering customer, in when it is
-- the beneficiary. Supplier and PO are guessed (PO: the supplier's open order whose
-- number or Reference appears in the remittance text, else its only open order).
create or replace function public.email_capture_transfer(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; j jsonb; oid uuid; tid uuid; cname text; dir text; pid uuid; poid uuid; cnt int; n int := 0; rem text; ccy text;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;
  j := public.bank_transfer_parse(e.body_text);
  if j is null or j->>'uetr' is null or (j->>'amount') is null then return 0; end if;
  select org_id, upper(name) into oid, cname from public.companies where id = e.company_id;
  select t.id into tid from public.bank_transfers t join public.companies c on c.id = t.company_id
   where c.org_id = oid and lower(t.uetr) = j->>'uetr' limit 1;
  if tid is null then
    dir := case when upper(coalesce(j->>'beneficiary_name', '')) like '%' || split_part(cname, ' ', 1) || '%' then 'in' else 'out' end;
    pid := public.bank_transfer_partner(e.company_id, case when dir = 'out' then j->>'beneficiary_name' else j->>'ordering_name' end);
    rem := upper(coalesce(j->>'remittance', ''));
    if pid is not null and dir = 'out' then
      select po.id into poid from public.purchase_orders po
       where po.company_id = e.company_id and po.partner_id = pid and po.state in ('purchase', 'sent', 'draft')
         and ((length(coalesce(po.note, '')) >= 5 and exists (select 1 from regexp_split_to_table(upper(po.note), '[^A-Z0-9-]+') w where length(w) >= 5 and position(w in rem) > 0))
              or position(upper(po.number) in rem) > 0)
       limit 1;
      if poid is null then
        select count(*), min(po.id::text)::uuid into cnt, poid from public.purchase_orders po
         where po.company_id = e.company_id and po.partner_id = pid and po.state in ('purchase', 'sent');
        if cnt <> 1 then poid := null; end if;
      end if;
    end if;
    ccy := j->>'currency_code';
    insert into public.bank_transfers(company_id, number, direction, status, partner_id, counterparty, counterparty_account, purchase_order_id,
      value_date, currency_code, amount, debit_currency, debit_amount, fx_rate, our_account, uetr, bank_ref, remittance, charges, email_id, notes, created_by)
    values (e.company_id, public.bank_transfer_next_number(e.company_id, coalesce((j->>'value_date')::date, current_date)), dir, 'recorded', pid,
      case when dir = 'out' then j->>'beneficiary_name' else j->>'ordering_name' end,
      case when dir = 'out' then j->>'beneficiary_account' else j->>'ordering_account' end, poid,
      (j->>'value_date')::date, ccy, (j->>'amount')::numeric,
      coalesce(j->>'instructed_currency', ccy), coalesce((j->>'instructed_amount')::numeric, (j->>'amount')::numeric), (j->>'fx_rate')::numeric,
      case when dir = 'out' then j->>'ordering_account' else j->>'beneficiary_account' end,
      j->>'uetr', j->>'bank_ref', j->>'remittance', j->>'charges', e.id, 'Recorded from the bank''s SWIFT copy in email', null)
    on conflict do nothing
    returning id into tid;
    if tid is null then return 0; end if;
  end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'transfer', tid, 'SWIFT ' || coalesce(j->>'uetr', ''))
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.email_capture_transfer(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 277, plus step 11 (bank transfers)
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

  -- 8. NCRs by the client's reference in the subject (275)
  perform public.email_capture_ncr(e.id);

  -- 9. letters and notices by their printed reference (276)
  perform public.email_capture_letter(e.id);

  -- 10. guarantees and letters of credit by bank reference (277)
  perform public.email_capture_guarantee(e.id);

  -- 11. bank transfers: a SWIFT MT103 copy in the body (279)
  perform public.email_capture_transfer(e.id);

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $$;


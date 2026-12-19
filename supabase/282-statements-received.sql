-- ============================================================================
--  282  Statements of account received (email capture step G5)
--
--  A supplier (or a client) sends its statement of account: the balance it
--  says stands between us on a date. statements_received keeps it beside the
--  balance our ledger shows for that partner on the same date, so the
--  difference is visible and can be worked to zero.
--    side     payable (they say we owe them) | receivable (they say they owe us)
--    their_balance   as printed on their statement, positive in the side's sense
--    our_balance     our ledger on statement_date, same sense, from
--                    statement_our_balance(); refreshed on save
--  email_capture_statement = autolink step 13: an inbound mail whose subject says
--  statement of account / SOA / releve de compte from a known partner's domain
--  creates a "received" statement (balance left for a person to type) and links it.
-- ============================================================================

-- @chunk
create table if not exists public.statements_received (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  number text,
  partner_id uuid references public.partners(id) on delete set null,
  counterparty text,
  side text not null default 'payable' check (side in ('payable','receivable')),
  statement_date date not null default current_date,
  period_from date,
  currency_code text,
  their_balance numeric(20,2),
  our_balance numeric(20,2),
  difference numeric(20,2) generated always as (coalesce(their_balance, 0) - coalesce(our_balance, 0)) stored,
  status text not null default 'received' check (status in ('received','reconciling','agreed','disputed')),
  project_id uuid references public.projects(id) on delete set null,
  email_id uuid references public.email_messages(id) on delete set null,
  their_ref text,
  notes text,
  agreed_by uuid,
  agreed_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create unique index if not exists statements_received_number on public.statements_received(company_id, number);
create index if not exists idx_stmt_rcv_partner on public.statements_received(partner_id, statement_date);
create unique index if not exists statements_received_email on public.statements_received(company_id, email_id) where email_id is not null;

alter table public.statements_received enable row level security;
drop policy if exists stmt_rcv_r on public.statements_received;
create policy stmt_rcv_r on public.statements_received for select using (company_id in (select public.my_company_ids()));
drop policy if exists stmt_rcv_w on public.statements_received;
create policy stmt_rcv_w on public.statements_received for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));

do $$ begin
  if exists (select 1 from pg_proc where proname = 'audit_row') then
    drop trigger if exists trg_audit on public.statements_received;
    create trigger trg_audit after insert or update or delete on public.statements_received for each row execute function public.audit_row();
  end if;
end $$;

-- email_links may point at a statement
alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity in (
  'partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment',
  'shipment','certificate','variation','submittal','rfi','snag','tender','ncr','letter','meeting',
  'guarantee','transfer','statement'));

-- @chunk
-- Our ledger balance with a partner on a date, in the statement's sense
-- (payable: what we owe them; receivable: what they owe us). In the company's
-- own currency it is debit - credit; in another currency, the foreign amounts
-- of the lines kept in that currency.
create or replace function public.statement_our_balance(p_company uuid, p_partner uuid, p_date date, p_currency text, p_side text)
returns numeric language sql stable security definer set search_path = public as $$
  with c as (select currency_code from public.companies where id = p_company),
  b as (
    select case when upper(coalesce(p_currency, (select currency_code from c))) = (select currency_code from c)
                then sum(l.debit - l.credit)
                else sum(l.amount_currency) filter (where upper(l.currency_code) = upper(p_currency)) end as dr
      from public.journal_lines l
      join public.journal_entries e on e.id = l.entry_id
     where l.company_id = p_company and l.partner_id = p_partner
       and e.state = 'posted' and e.date <= coalesce(p_date, current_date)
  )
  select round(case when p_side = 'payable' then -coalesce(dr, 0) else coalesce(dr, 0) end, 2) from b
$$;
revoke all on function public.statement_our_balance(uuid, uuid, date, text, text) from public, anon;
grant execute on function public.statement_our_balance(uuid, uuid, date, text, text) to authenticated;

create or replace function public.statement_received_before()
returns trigger language plpgsql security definer set search_path = public as $$
declare yr text; seq int;
begin
  new.currency_code := upper(nullif(btrim(new.currency_code), ''));
  if new.currency_code is null then
    select currency_code into new.currency_code from public.companies where id = new.company_id;
  end if;
  if new.partner_id is not null and not exists (select 1 from public.partners p where p.id = new.partner_id
       and (p.company_id = new.company_id or p.company_id is null)) then
    raise exception 'That contact belongs to another company';
  end if;
  if new.partner_id is not null and new.counterparty is null then
    select name into new.counterparty from public.partners where id = new.partner_id;
  end if;
  if new.number is null or btrim(new.number) = '' then
    yr := to_char(coalesce(new.statement_date, current_date), 'YYYY');
    select coalesce(max(nullif(regexp_replace(number, '^.*/', ''), '')::int), 0) + 1 into seq
      from public.statements_received
     where company_id = new.company_id and number like 'SOA/' || yr || '/%' and regexp_replace(number, '^.*/', '') ~ '^\d+$';
    new.number := 'SOA/' || yr || '/' || lpad(seq::text, 4, '0');
  end if;
  -- our side is re-read on every save until the statement is agreed
  if new.partner_id is not null and new.status <> 'agreed' then
    new.our_balance := public.statement_our_balance(new.company_id, new.partner_id, new.statement_date, new.currency_code, new.side);
  end if;
  if new.status = 'agreed' and (tg_op = 'INSERT' or old.status is distinct from 'agreed') then
    new.agreed_at := now(); new.agreed_by := coalesce(auth.uid(), new.agreed_by);
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists trg_statement_received_before on public.statements_received;
create trigger trg_statement_received_before before insert or update on public.statements_received
  for each row execute function public.statement_received_before();

-- @chunk
-- An inbound statement of account from a partner we know by its email domain.
create or replace function public.email_capture_statement(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; pid uuid; pname text; sid uuid; side text; dom text;
begin
  select * into e from public.email_messages where id = p_email;
  if not found or e.direction <> 'in' then return 0; end if;
  if coalesce(e.subject, '') !~* '(statement of account|\mSOA\M|relev[eé] de compte|account statement|kontoauszug)' then return 0; end if;
  if exists (select 1 from public.email_links where email_id = e.id and entity = 'statement') then return 0; end if;
  dom := lower(split_part(coalesce(e.from_email, ''), '@', 2));
  if dom = '' or dom = lower(split_part(coalesce(e.mailbox, ''), '@', 2)) then return 0; end if;
  select d.partner_id, p.name into pid, pname from public.email_domains d join public.partners p on p.id = d.partner_id
   where d.company_id = e.company_id and lower(d.domain) = dom limit 1;
  if pid is null then return 0; end if;
  select case when coalesce(p.is_vendor, false) and not coalesce(p.is_customer, false) then 'payable'
              when coalesce(p.is_customer, false) and not coalesce(p.is_vendor, false) then 'receivable'
              else 'payable' end into side
    from public.partners p where p.id = pid;
  insert into public.statements_received(company_id, partner_id, counterparty, side, statement_date, email_id, their_ref, notes, created_by)
  values (e.company_id, pid, pname, side, coalesce(e.sent_at::date, current_date), e.id, left(e.subject, 200),
          'Recorded from the email "' || left(coalesce(e.subject, ''), 150) || '". Type their closing balance from the attached statement.', null)
  on conflict do nothing
  returning id into sid;
  if sid is null then return 0; end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'statement', sid, 'Statement of account') on conflict do nothing;
  return 1;
end $$;
revoke all on function public.email_capture_statement(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 281, plus step 13 (statements received)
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $function$;

select 'statements received ready' as done;

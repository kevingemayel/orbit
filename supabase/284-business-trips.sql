-- ============================================================================
--  284  Business trips (email capture step G7)
--
--  One row per trip: who travels, where, why, for which project, the dates,
--  and the bookings that arrive by email (airline reservation code, ticket
--  numbers, fare). email_capture_trip = autolink step 15: an airline ticket
--  email (known airline domains) becomes a "booked" trip with the reservation
--  code, the route, the outbound and return dates, the ticket number and the
--  total fare, and the traveller matched to an employee by name.
--  A trip posts nothing: the fare is a cost to claim or bill separately.
-- ============================================================================

-- @chunk
create table if not exists public.business_trips (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  number text,
  employee_id uuid references public.hr_employees(id) on delete set null,
  traveller text,
  purpose text,
  destination text,
  route text,
  project_id uuid references public.projects(id) on delete set null,
  depart_on date,
  return_on date,
  status text not null default 'planned' check (status in ('planned','booked','travelling','done','cancelled')),
  carrier text,
  pnr text,
  ticket_no text,
  fare numeric(20,2),
  currency_code text,
  hotel text,
  expense_id uuid references public.hr_expenses(id) on delete set null,
  email_id uuid references public.email_messages(id) on delete set null,
  notes text,
  created_by uuid default auth.uid(),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create unique index if not exists business_trips_number on public.business_trips(company_id, number);
create unique index if not exists business_trips_pnr on public.business_trips(company_id, upper(pnr), coalesce(employee_id::text, lower(traveller))) where pnr is not null;
create index if not exists idx_trips_employee on public.business_trips(employee_id, depart_on);

alter table public.business_trips enable row level security;
drop policy if exists trips_r on public.business_trips;
create policy trips_r on public.business_trips for select using (company_id in (select public.my_company_ids()));
drop policy if exists trips_w on public.business_trips;
create policy trips_w on public.business_trips for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));

do $$ begin
  if exists (select 1 from pg_proc where proname = 'audit_row') then
    drop trigger if exists trg_audit on public.business_trips;
    create trigger trg_audit after insert or update or delete on public.business_trips for each row execute function public.audit_row();
  end if;
end $$;

alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity in (
  'partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment',
  'shipment','certificate','variation','submittal','rfi','snag','tender','ncr','letter','meeting',
  'guarantee','transfer','statement','trip'));

create or replace function public.business_trip_before()
returns trigger language plpgsql security definer set search_path = public as $$
declare yr text; seq int;
begin
  if new.return_on is not null and new.depart_on is not null and new.return_on < new.depart_on then
    raise exception 'The return date is before the departure date';
  end if;
  if new.employee_id is not null and not exists (select 1 from public.hr_employees x where x.id = new.employee_id and x.company_id = new.company_id) then
    raise exception 'That employee belongs to another company';
  end if;
  if new.employee_id is not null and new.traveller is null then
    select name into new.traveller from public.hr_employees where id = new.employee_id;
  end if;
  new.currency_code := upper(nullif(btrim(new.currency_code), ''));
  new.pnr := upper(nullif(btrim(new.pnr), ''));
  if new.number is null or btrim(new.number) = '' then
    yr := to_char(coalesce(new.depart_on, current_date), 'YYYY');
    select coalesce(max(nullif(regexp_replace(number, '^.*/', ''), '')::int), 0) + 1 into seq
      from public.business_trips
     where company_id = new.company_id and number like 'TRP/' || yr || '/%' and regexp_replace(number, '^.*/', '') ~ '^\d+$';
    new.number := 'TRP/' || yr || '/' || lpad(seq::text, 4, '0');
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists trg_business_trip_before on public.business_trips;
create trigger trg_business_trip_before before insert or update on public.business_trips
  for each row execute function public.business_trip_before();

-- @chunk
create or replace function public.trip_parse_date(t text)
returns date language plpgsql immutable as $$
begin
  return to_date(t, 'DD Month YYYY');
exception when others then return null;
end $$;

-- Reads an airline ticket email. Returns {} when it is not one.
create or replace function public.trip_parse_ticket(p_subject text, p_body text)
returns jsonb language plpgsql immutable as $$
declare b text := coalesce(p_body, ''); pnr text; tk text; cur text; amt text; who text; dates text[]; r text[]; m text[];
begin
  pnr := upper(substring(b from '(?i)(?:reservation code|booking reference|booking ref|pnr|confirmation code)\s*:?\s*([A-Z0-9]{6})\M'));
  if pnr is null then return '{}'::jsonb; end if;
  tk := substring(b from '(?i)ticket numbers?\s*:?\s*(\d{3}-?\d{10})');
  m := regexp_match(b, '(?i)total\s*:?\s*([A-Z]{3})\s*([0-9][0-9.,]*)');
  if m is not null then
    cur := upper(m[1]);
    amt := m[2];
    -- 781,54 or 1.234,56 (comma decimals) vs 1,234.56
    if amt ~ ',\d{2}$' then amt := replace(replace(amt, '.', ''), ',', '.'); else amt := replace(amt, ',', ''); end if;
  end if;
  who := btrim(substring(b from '(?i)Dear\s+(?:Mr\.?|Mrs\.?|Ms\.?|Miss)?\s*([A-Z][A-Za-z''-]+(?:\s+[A-Z][A-Za-z''-]+){0,3})\s*,'));
  r := regexp_match(b, '\(([A-Z]{3})\)\s*-\s*[A-Za-z .''-]*\(([A-Z]{3})\)');
  select array_agg(x[1] order by o) into dates
    from regexp_matches(b, '(\d{1,2}\s+(?:January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{4})', 'g') with ordinality as t(x, o);
  return jsonb_strip_nulls(jsonb_build_object(
    'pnr', pnr, 'ticket_no', tk, 'currency', cur, 'fare', nullif(amt, '')::numeric, 'traveller', initcap(who),
    'from', r[1], 'to', r[2],
    -- the first date is the booking (transaction) date when the mail starts with one
    'dates', to_jsonb(dates)));
end $$;

create or replace function public.email_capture_trip(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; j jsonb; dom text; carrier text; emp uuid; who text; ds date[]; d date; dep date; ret date; tid uuid; tx date;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;
  dom := lower(split_part(coalesce(e.from_email, ''), '@', 2));
  carrier := case
    when dom like '%turkishairlines.com' then 'Turkish Airlines' when dom like '%mea.com.lb' then 'Middle East Airlines'
    when dom like '%emirates.com' then 'Emirates' when dom like '%qatarairways.com%' then 'Qatar Airways'
    when dom like '%airfrance.%' then 'Air France' when dom like '%flydubai.com' then 'flydubai'
    when dom like '%ethiopianairlines.com' then 'Ethiopian Airlines' when dom like '%royalairmaroc.com' then 'Royal Air Maroc'
    when dom like '%lufthansa.com' then 'Lufthansa' when dom like '%etihad.com' then 'Etihad'
    when dom like '%saudia.com' then 'Saudia' when dom like '%brusselsairlines.com' then 'Brussels Airlines' end;
  if carrier is null then return 0; end if;
  j := public.trip_parse_ticket(e.subject, e.body_text);
  if j = '{}'::jsonb then return 0; end if;
  who := j->>'traveller';
  if who is not null then
    select x.id into emp from public.hr_employees x
     where x.company_id = e.company_id and coalesce(x.is_active, true) and lower(x.name) = lower(who) limit 1;
  end if;
  -- dates: drop the transaction date (the mail's own day), keep travel dates in order
  tx := e.sent_at::date;
  select array_agg(dd order by o) into ds from (
    select public.trip_parse_date(v) dd, o from jsonb_array_elements_text(coalesce(j->'dates', '[]'::jsonb)) with ordinality as t(v, o)) z
   where dd is not null and dd is distinct from tx;
  if ds is not null then dep := ds[1]; if array_length(ds, 1) > 1 then ret := ds[array_length(ds, 1)]; end if; end if;
  if ret is not null and dep is not null and ret < dep then ret := null; end if;
  select id into tid from public.business_trips where company_id = e.company_id and pnr = upper(j->>'pnr')
     and coalesce(employee_id::text, lower(traveller)) is not distinct from coalesce(emp::text, lower(who)) limit 1;
  if tid is null then
    insert into public.business_trips(company_id, employee_id, traveller, destination, route, depart_on, return_on, status,
                                      carrier, pnr, ticket_no, fare, currency_code, email_id, notes, created_by)
    values (e.company_id, emp, who, j->>'to',
            nullif(concat_ws(' - ', j->>'from', j->>'to', case when ret is not null then j->>'from' end), ''),
            dep, ret, 'booked', carrier, j->>'pnr', j->>'ticket_no', (j->>'fare')::numeric, j->>'currency', e.id,
            'Recorded from the airline email "' || left(coalesce(e.subject, ''), 120) || '" of ' || to_char(e.sent_at, 'DD Mon YYYY') || '. Add the purpose and project.', null)
    on conflict do nothing
    returning id into tid;
  end if;
  if tid is null then return 0; end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'trip', tid, 'Ticket ' || (j->>'pnr')) on conflict do nothing;
  return 1;
end $$;
revoke all on function public.email_capture_trip(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 283, plus step 15 (business trips)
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

  -- 15. airline ticket: a booked business trip (284)
  perform public.email_capture_trip(e.id);

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $function$;

select 'business trips ready' as done;

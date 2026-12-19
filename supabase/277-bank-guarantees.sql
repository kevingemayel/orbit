-- 277: Guarantees and letters of credit register.
-- One row per bank or insurance instrument: performance, advance-payment, retention,
-- bid and warranty guarantees issued on our behalf (side 'given') or in our favour
-- (side 'received'), and letters of credit opened to pay a supplier. It keeps the
-- issuer and its reference, applicant and beneficiary, amount and current amount
-- (an advance guarantee shrinks as the advance is recovered), issue and expiry
-- dates, the last day a claim can be made, where the original is, and links to the
-- project and the purchase order. Reminders go out 30, 14 and 7 days before expiry
-- and daily from 3 days before until it is renewed, released or marked expired.
-- Emails whose subject carries the bank reference are linked to it.

-- @chunk
create table if not exists public.bank_guarantees (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid references public.projects(id) on delete set null,
  partner_id uuid references public.partners(id) on delete set null,
  purchase_order_id uuid references public.purchase_orders(id) on delete set null,
  number text,
  kind text not null default 'performance' check (kind in ('performance', 'advance', 'retention', 'bid', 'warranty', 'customs', 'lc', 'sblc', 'other')),
  side text not null default 'given' check (side in ('given', 'received')),
  issuer text,
  bank_ref text,
  applicant text,
  beneficiary text,
  currency_code text,
  amount numeric not null default 0,
  current_amount numeric,
  issue_date date,
  expiry_date date,
  claim_deadline date,
  status text not null default 'issued' check (status in ('requested', 'issued', 'reduced', 'released', 'expired', 'claimed', 'cancelled')),
  original_held_by text,
  commission_pct numeric,
  cash_margin numeric,
  notes text,
  email_id uuid references public.email_messages(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists bank_guarantees_company_idx on public.bank_guarantees(company_id, status, expiry_date);
create index if not exists bank_guarantees_project_idx on public.bank_guarantees(project_id);
create unique index if not exists bank_guarantees_ref_uq on public.bank_guarantees(company_id, upper(bank_ref)) where coalesce(bank_ref, '') <> '';

alter table public.bank_guarantees enable row level security;
drop policy if exists bg_sel on public.bank_guarantees;
create policy bg_sel on public.bank_guarantees for select using (company_id in (select public.my_view_company_ids('{accounting,projects,site}')));
drop policy if exists bg_ins on public.bank_guarantees;
create policy bg_ins on public.bank_guarantees for insert with check (public.can_write_app(company_id, '{accounting,projects,site}'));
drop policy if exists bg_upd on public.bank_guarantees;
create policy bg_upd on public.bank_guarantees for update using (public.can_write_app(company_id, '{accounting,projects,site}')) with check (public.can_write_app(company_id, '{accounting,projects,site}'));
drop policy if exists bg_del on public.bank_guarantees;
create policy bg_del on public.bank_guarantees for delete using (public.can_write_app(company_id, '{accounting,projects,site}'));
grant select, insert, update, delete on public.bank_guarantees to authenticated;
drop trigger if exists trg_audit on public.bank_guarantees;
create trigger trg_audit after insert or update or delete on public.bank_guarantees for each row execute function public.audit_row();

create or replace function public.bank_guarantee_before()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.bank_ref := nullif(trim(coalesce(new.bank_ref, '')), '');
  if new.current_amount is null then new.current_amount := new.amount; end if;
  if new.currency_code is null then select currency_code into new.currency_code from public.companies where id = new.company_id; end if;
  if new.status = 'issued' and new.current_amount < new.amount then new.status := 'reduced'; end if;
  return new;
end $$;
drop trigger if exists bank_guarantee_before on public.bank_guarantees;
create trigger bank_guarantee_before before insert or update on public.bank_guarantees for each row execute function public.bank_guarantee_before();

alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity = any (array['partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment','shipment','certificate','variation','submittal','rfi','snag','tender','ncr','letter','meeting','guarantee']));

-- @chunk
-- An email whose subject carries a guarantee's bank reference (6+ characters) is
-- linked to it, in any company of the organisation.
create or replace function public.email_capture_guarantee(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; oid uuid; n int := 0;
begin
  select * into e from public.email_messages where id = p_email;
  if not found or coalesce(e.subject, '') = '' then return 0; end if;
  select org_id into oid from public.companies where id = e.company_id;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  select e.id, e.company_id, 'guarantee', g.id, 'Guarantee ' || g.bank_ref
    from public.bank_guarantees g join public.companies c on c.id = g.company_id
   where c.org_id = oid and length(coalesce(g.bank_ref, '')) >= 6 and position(upper(g.bank_ref) in upper(e.subject)) > 0
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.email_capture_guarantee(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 276, plus step 10 (guarantees)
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $$;

-- @chunk
-- daily reminders: as in 276, plus guarantee expiries
create or replace function public.run_orbit_automations()
returns void language plpgsql security definer set search_path = public as $function$
begin
  -- overdue execution tasks (not done), one reminder per task per ~day, to the assignee only
  insert into public.notifications (company_id, employee_id, kind, title, body, link_action, link_id, actor_name)
  select t.company_id, t.assignee_id, 'reminder', 'Task overdue: ' || t.name,
         coalesce(nullif(p.name, '') || ' · due ', 'Due ') || to_char(t.date_deadline, 'DD Mon'), 'task', t.id, 'Orbit'
  from public.project_tasks t
  left join public.projects p on p.id = t.project_id
  where t.is_agile = true and coalesce(t.board_stage,'') <> 'done'
    and t.assignee_id is not null
    and t.date_deadline is not null and t.date_deadline < current_date
    and not exists (select 1 from public.notifications n
                    where n.link_id = t.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');

  -- overdue customer invoices with a balance
  insert into public.notifications (company_id, kind, title, body, link_action, link_id, actor_name)
  select i.company_id, 'reminder', 'Invoice overdue: ' || coalesce(i.number,''),
         'Balance ' || coalesce(i.currency_code,'') || ' ' || to_char(coalesce(i.amount_residual,0),'FM999G999G990D00'),
         'inv.out', i.id, 'Orbit'
  from public.invoices i
  where i.move_type = 'out_invoice' and coalesce(i.state,'') = 'posted'
    and coalesce(i.amount_residual,0) > 0
    and i.due_date is not null and i.due_date < current_date
    and not exists (select 1 from public.notifications n
                    where n.link_id = i.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');

  -- NCRs (275): our response is due tomorrow or late, or the corrective action is
  insert into public.notifications (company_id, kind, title, body, link_action, link_id, actor_name)
  select x.company_id, 'reminder',
         case when x.status = 'open' then 'NCR response ' || case when x.response_due < current_date then 'overdue: ' else 'due: ' end
              else 'NCR action ' || case when x.action_due < current_date then 'overdue: ' else 'due: ' end end
           || coalesce(x.client_ref, x.number, ''),
         coalesce(nullif(p.name, '') || ' · ', '') || left(coalesce(x.title, ''), 80) || ' · due '
           || to_char(case when x.status = 'open' then x.response_due else x.action_due end, 'DD Mon'),
         'ncr', x.id, 'Orbit'
  from public.ncrs x
  left join public.projects p on p.id = x.project_id
  where x.direction = 'received'
    and (   (x.status = 'open' and x.response_due is not null and x.response_due <= current_date + 1)
         or (x.status in ('responded', 'on_hold') and x.action_due is not null and x.action_due <= current_date + 1))
    and not exists (select 1 from public.notifications n
                    where n.link_id = x.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');

  -- letters (276): a reply is due tomorrow or late, or a time bar falls within 3 days
  insert into public.notifications (company_id, kind, title, body, link_action, link_id, actor_name)
  select l.company_id, 'reminder',
         case when l.time_bar is not null and l.time_bar <= current_date + 3 then 'Time bar ' || case when l.time_bar < current_date then 'passed: ' else 'close: ' end
              else 'Letter reply ' || case when l.reply_due < current_date then 'overdue: ' else 'due: ' end end
           || coalesce(l.ref, l.number, ''),
         coalesce(nullif(p.name, '') || ' · ', '') || left(coalesce(l.subject, ''), 80) || ' · '
           || to_char(case when l.time_bar is not null and l.time_bar <= current_date + 3 then l.time_bar else l.reply_due end, 'DD Mon'),
         'letter', l.id, 'Orbit'
  from public.letters l
  left join public.projects p on p.id = l.project_id
  where l.direction = 'in' and l.status = 'open' and l.reply_required
    and (   (l.reply_due is not null and l.reply_due <= current_date + 1)
         or (l.time_bar is not null and l.time_bar <= current_date + 3))
    and not exists (select 1 from public.notifications n
                    where n.link_id = l.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');

  -- meeting actions (276): open and due today or late, one per meeting
  insert into public.notifications (company_id, kind, title, body, link_action, link_id, actor_name)
  select m.company_id, 'reminder', 'Meeting actions overdue: ' || coalesce(m.number, m.title),
         coalesce(nullif(p.name, '') || ' · ', '') || count(*)::text || ' open action' || case when count(*) > 1 then 's' else '' end
           || ', first due ' || to_char(min(a.due_date), 'DD Mon'),
         'meeting', m.id, 'Orbit'
  from public.project_meeting_actions a
  join public.project_meetings m on m.id = a.meeting_id
  left join public.projects p on p.id = m.project_id
  where a.status = 'open' and a.due_date is not null and a.due_date <= current_date
    and not exists (select 1 from public.notifications n
                    where n.link_id = m.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours')
  group by m.company_id, m.id, m.number, m.title, p.name;

  -- guarantees and LCs (277): 30, 14 and 7 days before expiry, then daily from 3 days before
  insert into public.notifications (company_id, kind, title, body, link_action, link_id, actor_name)
  select g.company_id, 'reminder',
         case when g.expiry_date < current_date then 'Guarantee expired: ' else 'Guarantee expires ' || to_char(g.expiry_date, 'DD Mon') || ': ' end
           || coalesce(g.bank_ref, g.number, ''),
         coalesce(nullif(p.name, '') || ' · ', '') || coalesce(g.issuer, '') || ' · ' || coalesce(g.currency_code, '') || ' '
           || to_char(coalesce(g.current_amount, g.amount), 'FM999G999G999G990D00'),
         'guarantee', g.id, 'Orbit'
  from public.bank_guarantees g
  left join public.projects p on p.id = g.project_id
  where g.status in ('issued', 'reduced') and g.expiry_date is not null
    and ((g.expiry_date - current_date) in (30, 14, 7) or g.expiry_date <= current_date + 3)
    and not exists (select 1 from public.notifications n
                    where n.link_id = g.id and n.kind = 'reminder'
                      and n.created_at > now() - interval '20 hours');
end $function$;

-- @chunk
select count(*) from public.bank_guarantees;

-- 275: NCR register (non-conformity reports).
-- One row per NCR a client or consultant issues to us (received) or that we issue
-- to a supplier or subcontractor (raised). It keeps the client's own reference
-- (NCR-AR-14-A), what it is about and where, our position, the corrective action
-- and its CAR, and two dates that matter: when our response is due and when the
-- action is due. Daily reminders go out for both. Emails whose subject carries the
-- client's reference are linked to it, and a new NCR in a series already in the
-- register is created from its first email.

-- @chunk
create table if not exists public.ncrs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid references public.projects(id) on delete set null,
  partner_id uuid references public.partners(id) on delete set null,
  number text,
  client_ref text,
  title text not null default '',
  direction text not null default 'received' check (direction in ('received', 'raised')),
  issued_by text,
  raised_date date not null default current_date,
  location text,
  description text,
  our_position text,
  corrective_action text,
  car_ref text,
  response_due date,
  responded_date date,
  action_due date,
  status text not null default 'open' check (status in ('open', 'responded', 'on_hold', 'action_done', 'closed', 'withdrawn')),
  closed_date date,
  cost_impact numeric,
  email_id uuid references public.email_messages(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists ncrs_company_idx on public.ncrs(company_id, status, raised_date desc);
create index if not exists ncrs_project_idx on public.ncrs(project_id);
create unique index if not exists ncrs_company_ref_uq on public.ncrs(company_id, upper(client_ref)) where coalesce(client_ref, '') <> '';

alter table public.ncrs enable row level security;
drop policy if exists ncr_sel on public.ncrs;
create policy ncr_sel on public.ncrs for select using (company_id in (select public.my_view_company_ids('{documents,projects,site}')));
drop policy if exists ncr_ins on public.ncrs;
create policy ncr_ins on public.ncrs for insert with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists ncr_upd on public.ncrs;
create policy ncr_upd on public.ncrs for update using (public.can_write_app(company_id, '{documents,projects,site}')) with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists ncr_del on public.ncrs;
create policy ncr_del on public.ncrs for delete using (public.can_write_app(company_id, '{documents,projects,site}'));
grant select, insert, update, delete on public.ncrs to authenticated;

drop trigger if exists trg_audit on public.ncrs;
create trigger trg_audit after insert or update or delete on public.ncrs for each row execute function public.audit_row();

-- @chunk
-- response due defaults to 7 days after it was raised; dates follow the status
create or replace function public.ncr_before()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  if new.response_due is null and tg_op = 'INSERT' then new.response_due := new.raised_date + 7; end if;
  if new.status in ('responded', 'on_hold', 'action_done') and new.responded_date is null then new.responded_date := current_date; end if;
  if new.status in ('closed', 'withdrawn') and new.closed_date is null then new.closed_date := current_date; end if;
  if new.status not in ('closed', 'withdrawn') then new.closed_date := null; end if;
  new.client_ref := nullif(upper(trim(coalesce(new.client_ref, ''))), '');
  return new;
end $$;
drop trigger if exists ncr_before on public.ncrs;
create trigger ncr_before before insert or update on public.ncrs for each row execute function public.ncr_before();

-- emails may link to an NCR
alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity = any (array['partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment','shipment','certificate','variation','submittal','rfi','snag','tender','ncr']));

-- @chunk
-- An email whose subject carries an NCR reference (NCR-AR-14-A, NCR-012, NCR 7) is
-- linked to the NCR with that reference in any company of the same organisation
-- (mail is kept under one company while a project can sit in another). The first
-- inbound email of a new NCR in a series the register already holds (same prefix,
-- e.g. NCR-AR-) creates it, in that series' company and project.
create or replace function public.email_capture_ncr(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; ref text; pre text; subj text; n record; s record; oid uuid; nid uuid; num text; yr text; seq int;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;
  select org_id into oid from public.companies where id = e.company_id;
  ref := upper(substring(coalesce(e.subject, '') from '(?i)(NCR[-_ ]?[A-Z]{0,4}[-_ ]?\d{1,4}(?:-[A-Z])?)'));
  if ref is null then return 0; end if;
  ref := regexp_replace(ref, '[_ ]', '-', 'g');
  select x.id, x.company_id into n from public.ncrs x join public.companies c on c.id = x.company_id
   where c.org_id = oid and upper(x.client_ref) = ref limit 1;
  if n.id is null and e.direction = 'in' and coalesce(e.subject, '') !~* '^\s*(re|fw|fwd|tr)\s*:' then
    pre := regexp_replace(ref, '\d{1,4}(-[A-Z])?$', '');
    select x.company_id, x.project_id, x.partner_id, x.issued_by into s from public.ncrs x join public.companies c on c.id = x.company_id
     where c.org_id = oid and x.direction = 'received' and upper(x.client_ref) like pre || '%'
     order by x.raised_date desc limit 1;
    if s.company_id is not null then
      subj := regexp_replace(coalesce(e.subject, ''), '^.*' || replace(ref, '-', '[-_ ]?') || '[-:_ ]*', '', 'i');
      yr := to_char(current_date, 'YYYY');
      select coalesce(max(nullif(regexp_replace(number, '^.*/', ''), '')::int), 0) + 1 into seq from public.ncrs
       where company_id = s.company_id and number like 'NCR/' || yr || '/%' and regexp_replace(number, '^.*/', '') ~ '^\d+$';
      num := 'NCR/' || yr || '/' || lpad(seq::text, 4, '0');
      insert into public.ncrs(company_id, project_id, partner_id, number, client_ref, title, direction, issued_by, raised_date, email_id, created_by)
      values (s.company_id, s.project_id, s.partner_id, num, ref, left(coalesce(nullif(subj, ''), e.subject, ref), 300), 'received', s.issued_by,
              coalesce(e.sent_at::date, current_date), e.id, null)
      on conflict do nothing
      returning id into nid;
      n.id := nid;
    end if;
  end if;
  if n.id is null then return 0; end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'ncr', n.id, 'NCR ' || ref) on conflict do nothing;
  return 1;
end $$;
revoke all on function public.email_capture_ncr(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 273, plus step 8 (NCRs)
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $$;

-- @chunk
-- daily reminders: response due tomorrow or late, action due tomorrow or late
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
end $function$;

-- @chunk
select 'ncrs' as t, count(*) from public.ncrs;

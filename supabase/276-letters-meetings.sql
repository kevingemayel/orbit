-- 276: Letters and notices register, and minutes of meetings.
-- letters: every formal letter or notice we receive from a client, consultant or
-- supplier (in) and every one we send (out). It keeps the printed reference
-- (ACC-BEAC-LTR-1226-026-S-S000162, ALG-BEAC-LTR-018), its kind (notice of delay,
-- claim, instruction, guarantee...), the contract clause it relies on, when our
-- reply is due, the time bar (the last day to answer or claim under the contract),
-- and the letter that answers it. Daily reminders go out for replies and time bars.
-- Emails whose subject carries the printed reference are linked to it, and the
-- first email of a new letter in a series the register already holds creates it.
-- project_meetings + project_meeting_actions: minutes of meeting with their action
-- items (who, by when); overdue open actions get a daily reminder.

-- @chunk
create table if not exists public.letters (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid references public.projects(id) on delete set null,
  partner_id uuid references public.partners(id) on delete set null,
  number text,
  ref text,
  direction text not null default 'in' check (direction in ('in', 'out')),
  kind text not null default 'letter' check (kind in ('letter', 'notice', 'delay', 'claim', 'instruction', 'variation', 'guarantee', 'payment', 'other')),
  subject text not null default '',
  letter_date date not null default current_date,
  from_party text,
  to_party text,
  contract_clause text,
  summary text,
  our_position text,
  reply_required boolean not null default false,
  reply_due date,
  time_bar date,
  replied_date date,
  in_reply_to uuid references public.letters(id) on delete set null,
  status text not null default 'open' check (status in ('open', 'replied', 'closed', 'no_reply')),
  cost_impact numeric,
  time_impact_days int,
  email_id uuid references public.email_messages(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists letters_company_idx on public.letters(company_id, letter_date desc);
create index if not exists letters_project_idx on public.letters(project_id);
create index if not exists letters_reply_idx on public.letters(in_reply_to);
create unique index if not exists letters_company_ref_uq on public.letters(company_id, upper(ref)) where coalesce(ref, '') <> '';

alter table public.letters enable row level security;
drop policy if exists letter_sel on public.letters;
create policy letter_sel on public.letters for select using (company_id in (select public.my_view_company_ids('{documents,projects,site}')));
drop policy if exists letter_ins on public.letters;
create policy letter_ins on public.letters for insert with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists letter_upd on public.letters;
create policy letter_upd on public.letters for update using (public.can_write_app(company_id, '{documents,projects,site}')) with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists letter_del on public.letters;
create policy letter_del on public.letters for delete using (public.can_write_app(company_id, '{documents,projects,site}'));
grant select, insert, update, delete on public.letters to authenticated;
drop trigger if exists trg_audit on public.letters;
create trigger trg_audit after insert or update or delete on public.letters for each row execute function public.audit_row();

-- @chunk
create or replace function public.letter_before()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.ref := nullif(upper(trim(coalesce(new.ref, ''))), '');
  if tg_op = 'INSERT' and new.direction = 'in' and new.reply_required and new.reply_due is null then new.reply_due := new.letter_date + 7; end if;
  if not new.reply_required and new.status = 'open' then new.status := 'no_reply'; end if;
  if new.reply_required and new.status = 'no_reply' then new.status := 'open'; end if;
  if new.status = 'replied' and new.replied_date is null then new.replied_date := current_date; end if;
  if new.status = 'open' then new.replied_date := null; end if;
  return new;
end $$;
drop trigger if exists letter_before on public.letters;
create trigger letter_before before insert or update on public.letters for each row execute function public.letter_before();

-- a letter we send in reply marks the one it answers as replied
create or replace function public.letter_after()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.in_reply_to is not null and new.direction = 'out' then
    update public.letters set status = 'replied', replied_date = coalesce(replied_date, new.letter_date)
     where id = new.in_reply_to and status = 'open';
  end if;
  return null;
end $$;
drop trigger if exists letter_after on public.letters;
create trigger letter_after after insert or update of in_reply_to, direction on public.letters for each row execute function public.letter_after();

-- @chunk
create table if not exists public.project_meetings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid references public.projects(id) on delete set null,
  partner_id uuid references public.partners(id) on delete set null,
  number text,
  title text not null default '',
  kind text not null default 'progress' check (kind in ('progress', 'site', 'coordination', 'design', 'client', 'supplier', 'internal', 'other')),
  held_on date not null default current_date,
  location text,
  attendees text,
  agenda text,
  minutes text,
  next_meeting date,
  status text not null default 'draft' check (status in ('draft', 'issued', 'agreed')),
  issued_on date,
  email_id uuid references public.email_messages(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists project_meetings_company_idx on public.project_meetings(company_id, held_on desc);
create index if not exists project_meetings_project_idx on public.project_meetings(project_id);

create table if not exists public.project_meeting_actions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.project_meetings(id) on delete cascade,
  sequence int not null default 10,
  description text not null default '',
  owner text,
  due_date date,
  status text not null default 'open' check (status in ('open', 'done', 'dropped')),
  done_on date,
  created_at timestamptz not null default now()
);
create index if not exists project_meeting_actions_meeting_idx on public.project_meeting_actions(meeting_id, sequence);
create index if not exists project_meeting_actions_open_idx on public.project_meeting_actions(company_id, status, due_date);

alter table public.project_meetings enable row level security;
alter table public.project_meeting_actions enable row level security;
drop policy if exists pm_sel on public.project_meetings;
create policy pm_sel on public.project_meetings for select using (company_id in (select public.my_view_company_ids('{documents,projects,site}')));
drop policy if exists pm_ins on public.project_meetings;
create policy pm_ins on public.project_meetings for insert with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists pm_upd on public.project_meetings;
create policy pm_upd on public.project_meetings for update using (public.can_write_app(company_id, '{documents,projects,site}')) with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists pm_del on public.project_meetings;
create policy pm_del on public.project_meetings for delete using (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists pma_sel on public.project_meeting_actions;
create policy pma_sel on public.project_meeting_actions for select using (company_id in (select public.my_view_company_ids('{documents,projects,site}')));
drop policy if exists pma_ins on public.project_meeting_actions;
create policy pma_ins on public.project_meeting_actions for insert with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists pma_upd on public.project_meeting_actions;
create policy pma_upd on public.project_meeting_actions for update using (public.can_write_app(company_id, '{documents,projects,site}')) with check (public.can_write_app(company_id, '{documents,projects,site}'));
drop policy if exists pma_del on public.project_meeting_actions;
create policy pma_del on public.project_meeting_actions for delete using (public.can_write_app(company_id, '{documents,projects,site}'));
grant select, insert, update, delete on public.project_meetings, public.project_meeting_actions to authenticated;
drop trigger if exists trg_audit on public.project_meetings;
create trigger trg_audit after insert or update or delete on public.project_meetings for each row execute function public.audit_row();
drop trigger if exists trg_audit on public.project_meeting_actions;
create trigger trg_audit after insert or update or delete on public.project_meeting_actions for each row execute function public.audit_row();

create or replace function public.project_meeting_before()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  if new.status in ('issued', 'agreed') and new.issued_on is null then new.issued_on := current_date; end if;
  if new.status = 'draft' then new.issued_on := null; end if;
  return new;
end $$;
drop trigger if exists project_meeting_before on public.project_meetings;
create trigger project_meeting_before before insert or update on public.project_meetings for each row execute function public.project_meeting_before();

create or replace function public.project_meeting_action_before()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.status = 'done' and new.done_on is null then new.done_on := current_date; end if;
  if new.status <> 'done' then new.done_on := null; end if;
  return new;
end $$;
drop trigger if exists project_meeting_action_before on public.project_meeting_actions;
create trigger project_meeting_action_before before insert or update on public.project_meeting_actions for each row execute function public.project_meeting_action_before();

-- emails may link to a letter or a meeting
alter table public.email_links drop constraint if exists email_links_entity_check;
alter table public.email_links add constraint email_links_entity_check check (entity = any (array['partner','project','lead','applicant','employee','purchase_order','sale_order','invoice','payment','shipment','certificate','variation','submittal','rfi','snag','tender','ncr','letter','meeting']));

-- @chunk
-- The printed reference of a letter: <SENDER>-<PROJECT>-LTR-<tokens>, e.g.
-- ACC-BEAC-LTR-1226-026-S-S000162 or ALG-BEAC-LTR-018. Each token after LTR holds a
-- digit or is a single capital, so the title that follows is never swallowed.
create or replace function public.letter_parse_ref(p_subject text)
returns text language sql immutable as $$
  select upper(substring(coalesce(p_subject, '') from '([A-Za-z]{2,6}-[A-Za-z0-9]{2,10}-LTR-[0-9][0-9A-Za-z]*(?:-(?:[0-9][0-9A-Za-z]*|[A-Za-z][0-9]+|[A-Za-z])(?=[-\s:.,]|$))*)'))
$$;

-- An email whose subject carries a letter reference is linked to that letter in any
-- company of the organisation. The first email (not RE/FW) of a new letter in a series
-- the register holds (same text up to and including -LTR-) creates it in that series'
-- company and project: inbound as a letter received, from our own mailbox as one sent.
create or replace function public.email_capture_letter(p_email uuid)
returns int language plpgsql security definer set search_path = public as $$
declare e public.email_messages; lref text; pre text; subj text; n record; s record; oid uuid; nid uuid; num text; yr text; seq int; dir text;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return 0; end if;
  lref := public.letter_parse_ref(e.subject);
  if lref is null then return 0; end if;
  select org_id into oid from public.companies where id = e.company_id;
  select x.id into n from public.letters x join public.companies c on c.id = x.company_id
   where c.org_id = oid and upper(x.ref) = lref limit 1;
  if n.id is null and coalesce(e.subject, '') !~* '^\s*(re|fw|fwd|tr)\s*:' then
    pre := substring(lref from '^(.*-LTR-)');
    dir := case when e.direction = 'in' then 'in' else 'out' end;
    select x.company_id, x.project_id, x.partner_id, x.from_party, x.to_party, x.reply_required into s
      from public.letters x join public.companies c on c.id = x.company_id
     where c.org_id = oid and x.direction = dir and upper(x.ref) like pre || '%'
     order by x.letter_date desc limit 1;
    if s.company_id is not null then
      subj := regexp_replace(coalesce(e.subject, ''), '^.*' || regexp_replace(lref, '([.\\+*?\[^\]$(){}=!<>|:-])', '\\\1', 'g') || '[-:_ ]*', '', 'i');
      yr := to_char(current_date, 'YYYY');
      select coalesce(max(nullif(regexp_replace(number, '^.*/', ''), '')::int), 0) + 1 into seq from public.letters
       where company_id = s.company_id and number like 'LTR/' || yr || '/%' and regexp_replace(number, '^.*/', '') ~ '^\d+$';
      num := 'LTR/' || yr || '/' || lpad(seq::text, 4, '0');
      insert into public.letters(company_id, project_id, partner_id, number, ref, direction, kind, subject, letter_date, from_party, to_party, reply_required, email_id, created_by)
      values (s.company_id, s.project_id, s.partner_id, num, lref, dir, 'letter', left(coalesce(nullif(trim(subj), ''), e.subject, lref), 300),
              coalesce(e.sent_at::date, current_date), s.from_party, s.to_party, dir = 'in', e.id, null)
      on conflict do nothing
      returning id into nid;
      n.id := nid;
    end if;
  end if;
  if n.id is null then return 0; end if;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'letter', n.id, 'Letter ' || lref) on conflict do nothing;
  return 1;
end $$;
revoke all on function public.email_capture_letter(uuid) from public, anon;

-- @chunk
-- email_autolink: as in 275, plus step 9 (letters)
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

  select count(*) into n from public.email_links where email_id = e.id;
  return n;
end $$;

-- @chunk
-- daily reminders: as in 275, plus letter replies / time bars and meeting actions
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
end $function$;

-- @chunk
select 'letters' as t, count(*) from public.letters union all select 'project_meetings', count(*) from public.project_meetings;

-- 257: hand-off notifications.
-- When one team finishes its part of a job, the people who pick it up next get a
-- notification in their bell, so the work never waits on a phone call.
--   1. An RFQ made from a take-off   -> whoever manages Purchase (procurement).
--   2. Goods received against a PO   -> whoever works in Accounting (match the bill).
--   3. A progress certificate certified -> whoever works in Accounting (client invoice).
--   4. A tender won                  -> whoever manages Projects (open the job, name a PM).
--   5. A window reaches a milestone  -> the project's manager, once per project, stage and day.
--   6. A "to finish" item is added   -> the project's manager, once per window and day.
-- Recipients are worked out from roles (per-app level), limited to members who can
-- see the company. The person who made the change is never notified of their own action.
-- Bodies carry no money amounts: notifications are not masked by the money switches.

create or replace function public.notify_app_people(
  p_company uuid, p_app text, p_min text, p_kind text, p_title text, p_body text,
  p_link_action text, p_link_id uuid, p_dedupe text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_org uuid; v_rank int; r record;
begin
  select org_id into v_org from companies where id = p_company;
  if v_org is null then return; end if;
  v_rank := case p_min when 'M' then 4 when 'W' then 3 when 'V' then 2 else 1 end;
  for r in
    select distinct m.user_id
      from org_members m
      join lateral (
        select rr.permissions, rr.full_access from roles rr
         where rr.slug = m.role and (rr.org_id = m.org_id or rr.org_id is null)
         order by (rr.org_id is not null) desc limit 1) ro on true
     where m.org_id = v_org
       and coalesce(m.status, 'active') = 'active'
       and (m.expires_at is null or m.expires_at > now())
       and (m.company_ids is null or cardinality(m.company_ids) = 0 or p_company = any(m.company_ids))
       and m.user_id is distinct from auth.uid()
       and (coalesce(ro.full_access, false) is false)   -- owners see everything already; keep their bell quiet
       and (case public.perm_level(ro.permissions, p_app) when 'M' then 4 when 'W' then 3 when 'V' then 2 when 'O' then 1 else 0 end) >= v_rank
  loop
    insert into notifications(company_id, user_id, kind, title, body, link_action, link_id, actor_name, dedupe_key)
    values (p_company, r.user_id, p_kind, p_title, p_body, p_link_action, p_link_id, 'Hand-off',
            case when p_dedupe is null then null else p_dedupe || ':' || r.user_id end)
    on conflict do nothing;
  end loop;
end $$;
revoke all on function public.notify_app_people(uuid, text, text, text, text, text, text, uuid, text) from public, anon, authenticated;

create or replace function public.notify_user_once(
  p_company uuid, p_user uuid, p_kind text, p_title text, p_body text,
  p_link_action text, p_link_id uuid, p_dedupe text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_user is null or p_user is not distinct from auth.uid() then return; end if;
  insert into notifications(company_id, user_id, kind, title, body, link_action, link_id, actor_name, dedupe_key)
  values (p_company, p_user, p_kind, p_title, p_body, p_link_action, p_link_id, 'Hand-off', p_dedupe)
  on conflict do nothing;
end $$;
revoke all on function public.notify_user_once(uuid, uuid, text, text, text, text, uuid, text) from public, anon, authenticated;

-- 1. RFQ from a take-off
create or replace function public.trg_handoff_rfq() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_mr text; v_code text;
begin
  if new.requisition_id is null then return new; end if;
  select mr.number, coalesce(nullif(p.code, ''), p.name) into v_mr, v_code
    from material_requisitions mr left join projects p on p.id = mr.project_id where mr.id = new.requisition_id;
  perform notify_app_people(new.company_id, 'purchase', 'M', 'handoff',
    'New RFQ to price: ' || coalesce(new.number, new.title, 'RFQ'),
    'From take-off ' || coalesce(v_mr, '') || coalesce(' for ' || v_code, '') || '. Add suppliers and send it.',
    'rfq.list', new.id, 'rfq:' || new.id);
  return new;
end $$;
drop trigger if exists handoff_rfq on public.rfqs;
create trigger handoff_rfq after insert on public.rfqs for each row execute function public.trg_handoff_rfq();

-- 2. Goods received against a PO
create or replace function public.trg_handoff_receipt() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_po text;
begin
  if new.state <> 'done' or coalesce(old.state, '') = 'done' or new.po_id is null then return new; end if;
  select number into v_po from purchase_orders where id = new.po_id;
  perform notify_app_people(new.company_id, 'accounting', 'W', 'handoff',
    'Goods received: ' || coalesce(new.number, 'receipt'),
    'Against ' || coalesce(v_po, 'its purchase order') || '. Match the supplier bill.',
    'inv.receipts', new.id, 'rcpt:' || new.id);
  return new;
end $$;
drop trigger if exists handoff_receipt on public.stock_pickings;
create trigger handoff_receipt after insert or update of state on public.stock_pickings for each row execute function public.trg_handoff_receipt();

-- 3. Progress certificate certified
create or replace function public.trg_handoff_certificate() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_p text;
begin
  if new.state <> 'certified' or coalesce(old.state, '') = 'certified' then return new; end if;
  select coalesce(nullif(code, ''), name) into v_p from projects where id = new.project_id;
  perform notify_app_people(new.company_id, 'accounting', 'W', 'handoff',
    'Certificate certified: ' || coalesce(new.number, 'IPC') || coalesce(' (' || v_p || ')', ''),
    'Create the client invoice from it.', 'pc.list', new.id, 'ipc:' || new.id);
  return new;
end $$;
drop trigger if exists handoff_certificate on public.project_certificates;
create trigger handoff_certificate after update of state on public.project_certificates for each row execute function public.trg_handoff_certificate();

-- 4. Tender won
create or replace function public.trg_handoff_tender() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status <> 'won' or coalesce(old.status, '') = 'won' then return new; end if;
  perform notify_app_people(new.company_id, 'projects', 'M', 'handoff',
    'Tender won: ' || coalesce(new.name, new.number, 'tender'),
    'Name the project manager and start the take-off.', 'proj.list', new.project_id, 'tnd:' || new.id);
  return new;
end $$;
drop trigger if exists handoff_tender on public.tenders;
create trigger handoff_tender after update of status on public.tenders for each row execute function public.trg_handoff_tender();

-- 5. Window milestone reached -> the project's manager
create or replace function public.trg_handoff_milestone() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pm uuid; v_pid uuid; v_p text;
begin
  if not coalesce(new.reached, false) or coalesce(old.reached, false) then return new; end if;
  select pa.project_id, pr.user_id, coalesce(nullif(pr.code, ''), pr.name) into v_pid, v_pm, v_p
    from panels pa left join projects pr on pr.id = pa.project_id where pa.id = new.panel_id;
  perform notify_user_once(new.company_id, v_pm, 'handoff',
    'Windows moving on ' || coalesce(v_p, 'your project') || ': ' || coalesce(new.label, new.milestone_key),
    'Windows reached this stage today. They count on the next certificate.', 'mfg.panels', null,
    'ms:' || coalesce(v_pid::text, '-') || ':' || new.milestone_key || ':' || current_date);
  return new;
end $$;
drop trigger if exists handoff_milestone on public.panel_milestones;
create trigger handoff_milestone after update of reached on public.panel_milestones for each row execute function public.trg_handoff_milestone();

-- 6. "To finish" item added -> the project's manager
create or replace function public.trg_handoff_todo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pm uuid; v_p text; v_mark text;
begin
  select pr.user_id, coalesce(nullif(pr.code, ''), pr.name), coalesce(pa.label, pa.code) into v_pm, v_p, v_mark
    from panels pa left join projects pr on pr.id = pa.project_id where pa.id = new.panel_id;
  perform notify_user_once(new.company_id, v_pm, 'handoff',
    'Missing on ' || coalesce(v_mark, 'a window') || coalesce(' (' || v_p || ')', ''),
    left(coalesce(new.description, ''), 140), 'mfg.panels', new.panel_id,
    'todo:' || new.panel_id || ':' || current_date);
  return new;
end $$;
drop trigger if exists handoff_todo on public.panel_todos;
create trigger handoff_todo after insert on public.panel_todos for each row execute function public.trg_handoff_todo();

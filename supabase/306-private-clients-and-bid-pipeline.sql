-- 306: private client lists, sharing, and a pipeline for tenders
--
-- 1. org_members.private_clients: people who each keep their own clients (two sales
--    reps, a rep and an estimator). Someone with it on sees the leads, tenders and
--    clients they own, the ones shared with them, and the ones nobody owns. Everybody
--    else (owner, managers, accounts, projects) sees what their role already shows.
-- 2. client_shares: an owner opens one lead, tender or client to a colleague.
-- 3. tender_stages: columns for bids, like the CRM's. A stage carries the tender's
--    status, so Mark Won, the win rate and the email register keep working.
-- 4. crm_activities.tender_id: calls, notes and follow-ups on a tender.
-- Enforced by restrictive policies, so it holds in search, files, email and the API,
-- not only on the screens. If the role gates are generated again, run this after them.

-- ---------------------------------------------------------------- columns and tables
alter table public.org_members add column if not exists private_clients boolean not null default false;
alter table public.tenders  add column if not exists owner_id uuid references auth.users(id) on delete set null;
alter table public.partners add column if not exists owner_id uuid references auth.users(id) on delete set null;
create index if not exists idx_partners_owner on public.partners(owner_id) where owner_id is not null;

create table if not exists public.client_shares (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  entity text not null check (entity in ('lead','tender','partner')),
  entity_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  shared_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (entity, entity_id, user_id)
);
create index if not exists idx_client_shares_user on public.client_shares(user_id, entity);
alter table public.client_shares enable row level security;
-- written only through share_client()
revoke all on public.client_shares from anon, authenticated;
grant select on public.client_shares to authenticated;

create table if not exists public.tender_stages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null,
  sequence int not null default 50,
  status text not null default 'draft' check (status in ('draft','submitted','won','lost','cancelled')),
  created_at timestamptz not null default now()
);
create index if not exists idx_tender_stages_company on public.tender_stages(company_id, sequence);
alter table public.tender_stages enable row level security;
revoke all on public.tender_stages from anon;
drop policy if exists tender_stages_r on public.tender_stages;
create policy tender_stages_r on public.tender_stages for select to authenticated
  using (company_id in (select public.my_view_company_ids('{estimation,sales,crm}'::text[])));
drop policy if exists tender_stages_i on public.tender_stages;
create policy tender_stages_i on public.tender_stages for insert to authenticated
  with check (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation}'::text[]));
drop policy if exists tender_stages_u on public.tender_stages;
create policy tender_stages_u on public.tender_stages for update to authenticated
  using (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation}'::text[]))
  with check (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation}'::text[]));
drop policy if exists tender_stages_d on public.tender_stages;
create policy tender_stages_d on public.tender_stages for delete to authenticated
  using (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation}'::text[]));

alter table public.tenders add column if not exists stage_id uuid references public.tender_stages(id) on delete set null;
create index if not exists idx_tenders_stage on public.tenders(stage_id);

alter table public.crm_activities add column if not exists tender_id uuid references public.tenders(id) on delete cascade;
alter table public.crm_activities add column if not exists author_name text;
create index if not exists idx_crm_activities_tender on public.crm_activities(tender_id) where tender_id is not null;
-- @chunk
-- ---------------------------------------------------------------- who sees what
create or replace function public.my_private_list()
returns boolean language sql stable security definer set search_path to 'public' as $$
  select case when public.is_platform_writer() then false else exists (
    select 1 from public.org_members m
     where m.user_id = auth.uid() and m.private_clients
       and coalesce(m.status, 'active') = 'active'
       and (m.expires_at is null or m.expires_at > now())
       and not coalesce((select r.full_access from public.roles r
                          where r.slug = m.role and (r.org_id = m.org_id or r.org_id is null)
                          order by (r.org_id is not null) desc limit 1), false)) end
$$;

create or replace function public.my_shared_ids(p_entity text)
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select entity_id from public.client_shares where user_id = auth.uid() and entity = p_entity
$$;

-- Records of another owner that were not shared with me. Always empty for someone
-- without a private list, so everybody else pays nothing for it.
create or replace function public.my_hidden_ids(p_entity text)
returns setof uuid language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.my_private_list() then return; end if;
  if p_entity = 'lead' then
    return query select l.id from public.crm_leads l
      where l.company_id in (select public.my_company_ids()) and l.user_id is not null and l.user_id <> auth.uid()
        and l.id not in (select public.my_shared_ids('lead'));
  elsif p_entity = 'tender' then
    return query select t.id from public.tenders t
      where t.company_id in (select public.my_company_ids()) and t.owner_id is not null and t.owner_id <> auth.uid()
        and t.id not in (select public.my_shared_ids('tender'));
  elsif p_entity = 'partner' then
    return query select p.id from public.partners p
      where p.owner_id is not null and p.owner_id <> auth.uid()
        and p.company_id in (select public.my_company_ids())
        and p.id not in (select public.my_shared_ids('partner'));
  end if;
end $$;

-- Mail about somebody else's client. One set per query, not one lookup per email.
create or replace function public.my_hidden_email_ids()
returns setof uuid language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.my_private_list() then return; end if;
  return query select distinct l.email_id from public.email_links l
    where (l.entity = 'tender'  and l.entity_id in (select public.my_hidden_ids('tender')))
       or (l.entity = 'lead'    and l.entity_id in (select public.my_hidden_ids('lead')))
       or (l.entity = 'partner' and l.entity_id in (select public.my_hidden_ids('partner')));
end $$;

create or replace function public.email_client_hidden(p_email uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select case when not public.my_private_list() then false
              else p_email in (select public.my_hidden_email_ids()) end
$$;

create or replace function public.media_client_hidden(p_entity text, p_id uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select case when p_entity in ('lead','tender','partner')
              then public.my_private_list() and p_id in (select public.my_hidden_ids(p_entity)) else false end
$$;

-- A task, for someone with a private list: through Projects or the site, or their own.
-- The CRM and Documents gates on tasks would otherwise show other people's clients.
create or replace function public.my_own_task_ids()
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select t.id from public.project_tasks t
   where t.company_id in (select public.my_company_ids())
     and (t.user_id = auth.uid() or t.assignee_id = any(public.my_employee_ids()))
$$;
revoke all on function public.my_private_list(), public.my_shared_ids(text), public.my_hidden_ids(text),
  public.email_client_hidden(uuid), public.media_client_hidden(text, uuid), public.my_own_task_ids(), public.my_hidden_email_ids() from public, anon;
grant execute on function public.my_private_list(), public.my_shared_ids(text), public.my_hidden_ids(text),
  public.email_client_hidden(uuid), public.media_client_hidden(text, uuid), public.my_own_task_ids(), public.my_hidden_email_ids() to authenticated;

drop policy if exists client_shares_r on public.client_shares;
create policy client_shares_r on public.client_shares for select to authenticated
  using (company_id in (select public.my_company_ids())
         and (user_id = auth.uid() or shared_by = auth.uid() or not (select public.my_private_list())));
-- @chunk
-- ---------------------------------------------------------------- the policies
drop policy if exists rg_private on public.crm_leads;
create policy rg_private on public.crm_leads as restrictive for all to authenticated
  using (not (select public.my_private_list()) or user_id is null or user_id = auth.uid() or id in (select public.my_shared_ids('lead')))
  with check (not (select public.my_private_list()) or user_id is null or user_id = auth.uid() or id in (select public.my_shared_ids('lead')));

-- A shared tender carries its cost sheet, so the row itself needs Estimation; without
-- it the person gets the summary from shared_with_me().
drop policy if exists rg_private on public.tenders;
create policy rg_private on public.tenders as restrictive for all to authenticated
  using (not (select public.my_private_list()) or owner_id is null or owner_id = auth.uid()
         or (id in (select public.my_shared_ids('tender')) and company_id in (select public.my_view_company_ids('{estimation}'::text[]))))
  with check (not (select public.my_private_list()) or owner_id is null or owner_id = auth.uid()
         or (id in (select public.my_shared_ids('tender')) and company_id in (select public.my_view_company_ids('{estimation}'::text[]))));

drop policy if exists rg_private on public.partners;
create policy rg_private on public.partners as restrictive for all to authenticated
  using (not (select public.my_private_list()) or owner_id is null or owner_id = auth.uid() or id in (select public.my_shared_ids('partner')))
  with check (not (select public.my_private_list()) or owner_id is null or owner_id = auth.uid() or id in (select public.my_shared_ids('partner')));

drop policy if exists rg_private on public.crm_lead_contacts;
create policy rg_private on public.crm_lead_contacts as restrictive for all to authenticated
  using (lead_id is null or lead_id not in (select public.my_hidden_ids('lead')))
  with check (lead_id is null or lead_id not in (select public.my_hidden_ids('lead')));

drop policy if exists rg_private on public.crm_activities;
create policy rg_private on public.crm_activities as restrictive for all to authenticated
  using ((lead_id is null or lead_id not in (select public.my_hidden_ids('lead')))
     and (tender_id is null or tender_id not in (select public.my_hidden_ids('tender')))
     and (partner_id is null or partner_id not in (select public.my_hidden_ids('partner'))))
  with check ((lead_id is null or lead_id not in (select public.my_hidden_ids('lead')))
     and (tender_id is null or tender_id not in (select public.my_hidden_ids('tender')))
     and (partner_id is null or partner_id not in (select public.my_hidden_ids('partner'))));

drop policy if exists rg_private on public.tender_revisions;
create policy rg_private on public.tender_revisions as restrictive for all to authenticated
  using (tender_id not in (select public.my_hidden_ids('tender')))
  with check (tender_id not in (select public.my_hidden_ids('tender')));

drop policy if exists rg_private on public.tender_lines;
create policy rg_private on public.tender_lines as restrictive for all to authenticated
  using (tender_id not in (select public.my_hidden_ids('tender'))
     and (not (select public.my_private_list()) or tender_id not in (select public.my_shared_ids('tender'))
          or company_id in (select public.my_view_company_ids('{estimation}'::text[]))))
  with check (tender_id not in (select public.my_hidden_ids('tender')));

drop policy if exists media_client_private on public.media;
create policy media_client_private on public.media as restrictive for all to authenticated
  using (not (select public.my_private_list()) or entity_id is null or entity is null
         or ((entity <> 'lead' or entity_id not in (select public.my_hidden_ids('lead')))
         and (entity <> 'tender' or entity_id not in (select public.my_hidden_ids('tender')))
         and (entity <> 'partner' or entity_id not in (select public.my_hidden_ids('partner')))))
  with check (not (select public.my_private_list()) or entity_id is null or entity is null
         or ((entity <> 'lead' or entity_id not in (select public.my_hidden_ids('lead')))
         and (entity <> 'tender' or entity_id not in (select public.my_hidden_ids('tender')))
         and (entity <> 'partner' or entity_id not in (select public.my_hidden_ids('partner')))));

drop policy if exists em_msg_private on public.email_messages;
create policy em_msg_private on public.email_messages as restrictive for all to authenticated
  using (not (select public.my_private_list()) or id not in (select public.my_hidden_email_ids()))
  with check (not (select public.my_private_list()) or id not in (select public.my_hidden_email_ids()));

drop policy if exists rg_private on public.project_tasks;
create policy rg_private on public.project_tasks as restrictive for select to authenticated
  using (not (select public.my_private_list())
         or company_id in (select public.my_view_company_ids('{projects,site,service}'::text[]))
         or id in (select public.my_own_task_ids()));
drop policy if exists rg_private on public.task_comments;
create policy rg_private on public.task_comments as restrictive for select to authenticated
  using (not (select public.my_private_list()) or company_id in (select public.my_view_company_ids('{projects,site,service}'::text[]))
         or task_id in (select public.my_own_task_ids()));
drop policy if exists rg_private on public.task_activity;
create policy rg_private on public.task_activity as restrictive for select to authenticated
  using (not (select public.my_private_list()) or company_id in (select public.my_view_company_ids('{projects,site,service}'::text[]))
         or task_id in (select public.my_own_task_ids()));

-- Own level in CRM: a lead shared with you is yours to work too
drop policy if exists rg_own_s on public.crm_leads;
create policy rg_own_s on public.crm_leads as restrictive for select to authenticated
  using (not public.my_own_only('crm') or user_id = auth.uid() or user_id is null or id in (select public.my_shared_ids('lead')));
drop policy if exists rg_own_u on public.crm_leads;
create policy rg_own_u on public.crm_leads as restrictive for update to authenticated
  using (not public.my_own_only('crm') or user_id = auth.uid() or user_id is null or id in (select public.my_shared_ids('lead')))
  with check (not public.my_own_only('crm') or user_id = auth.uid() or user_id is null or id in (select public.my_shared_ids('lead')));

-- activities on a tender belong to Estimation as well as CRM
drop policy if exists rg_sel on public.crm_activities;
create policy rg_sel on public.crm_activities as restrictive for select to authenticated
  using (company_id in (select public.my_view_company_ids('{crm,sales}'::text[]))
         or (tender_id is not null and company_id in (select public.my_view_company_ids('{estimation}'::text[]))));
drop policy if exists rg_ins on public.crm_activities;
create policy rg_ins on public.crm_activities as restrictive for insert to authenticated
  with check (public.can_write_app(company_id, '{crm,sales}'::text[]) or (tender_id is not null and public.can_write_app(company_id, '{estimation}'::text[])));
drop policy if exists rg_upd on public.crm_activities;
create policy rg_upd on public.crm_activities as restrictive for update to authenticated
  using (public.can_write_app(company_id, '{crm,sales}'::text[]) or (tender_id is not null and public.can_write_app(company_id, '{estimation}'::text[])))
  with check (public.can_write_app(company_id, '{crm,sales}'::text[]) or (tender_id is not null and public.can_write_app(company_id, '{estimation}'::text[])));
drop policy if exists rg_del on public.crm_activities;
create policy rg_del on public.crm_activities as restrictive for delete to authenticated
  using (public.can_write_app(company_id, '{crm,sales}'::text[]) or (tender_id is not null and public.can_write_app(company_id, '{estimation}'::text[])));
-- @chunk
-- ---------------------------------------------------------------- functions that skip RLS
create or replace function public.email_visible(p_email uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select not public.email_client_hidden(p_email) and (exists (
    select 1 from public.email_messages e
     where e.id = p_email
       and e.company_id in (select public.my_view_company_ids('{mail}'::text[]))
       and (not e.restricted or public.ask_is_manager(e.company_id)))
    or public.email_visible_linked(p_email))
$$;

create or replace function public.media_visible(p_path text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.media m
                  where m.path = p_path
                    and m.company_id is not null
                    and m.company_id in (select public.my_company_ids())
                    and (m.entity is distinct from 'ask' or public.ask_can_see(m.entity_id))
                    and (m.entity is distinct from 'email' or public.email_visible(m.entity_id))
                    and not coalesce(public.media_client_hidden(m.entity, m.entity_id), false));
$$;

create or replace function public.email_record_name(p_entity text, p_id uuid)
returns text language sql stable security definer set search_path to 'public' as $$
  select case when public.media_client_hidden(p_entity, p_id) then null else case p_entity
    when 'partner' then (select name from public.partners where id = p_id)
    when 'project' then (select coalesce(nullif(code, '') || ' ', '') || name from public.projects where id = p_id)
    when 'tender' then (select number || coalesce(' ' || nullif(name, number), '') from public.tenders where id = p_id)
    when 'purchase_order' then (select number from public.purchase_orders where id = p_id)
    when 'shipment' then (select number from public.shipments where id = p_id)
    when 'lead' then (select name from public.crm_leads where id = p_id)
    when 'sale_order' then (select number from public.sale_orders where id = p_id)
  end end
$$;
-- @chunk
-- ---------------------------------------------------------------- owner and stage, kept by the database
-- The one person with a private list who works in that app: leads a manager types, a
-- website form sends, or tenders read from the mailbox go to them.
create or replace function public.default_client_owner(p_company uuid, p_app text)
returns uuid language sql stable security definer set search_path to 'public' as $$
  select case when count(*) = 1 then min(m.user_id::text)::uuid end
    from public.org_members m join public.companies c on c.id = p_company and c.org_id = m.org_id
   where m.private_clients and coalesce(m.status, 'active') = 'active'
     and (m.expires_at is null or m.expires_at > now())
     and (m.company_ids is null or cardinality(m.company_ids) = 0 or p_company = any(m.company_ids))
     and (select public.perm_level(r.permissions, p_app) from public.roles r
           where r.slug = m.role and (r.org_id = m.org_id or r.org_id is null)
           order by (r.org_id is not null) desc limit 1) in ('O','W','M')
$$;
revoke all on function public.default_client_owner(uuid, text) from public, anon, authenticated;

create or replace function public.trg_client_owner()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare col text := case tg_table_name when 'crm_leads' then 'user_id' else 'owner_id' end;
        was uuid; own uuid; priv boolean := public.my_private_list();
begin
  own := (to_jsonb(new) ->> col)::uuid;
  if tg_op = 'UPDATE' then
    was := (to_jsonb(old) ->> col)::uuid;
    if own is distinct from was and priv then
      raise exception 'Only a manager can change whose client this is. You can share it instead.';
    end if;
    return new;
  end if;
  if priv then own := auth.uid();
  elsif own is null and tg_table_name <> 'partners' then
    own := public.default_client_owner(new.company_id, case tg_table_name when 'crm_leads' then 'crm' else 'estimation' end);
  end if;
  -- a supplier is nobody's client
  if tg_table_name = 'partners' and coalesce((to_jsonb(new) ->> 'is_vendor')::boolean, false) then own := null; end if;
  if tg_table_name = 'crm_leads' then new.user_id := own; else new.owner_id := own; end if;
  return new;
end $$;
drop trigger if exists trg_client_owner on public.crm_leads;
create trigger trg_client_owner before insert or update of user_id on public.crm_leads for each row execute function public.trg_client_owner();
drop trigger if exists trg_client_owner on public.tenders;
create trigger trg_client_owner before insert or update of owner_id on public.tenders for each row execute function public.trg_client_owner();
drop trigger if exists trg_client_owner on public.partners;
create trigger trg_client_owner before insert or update of owner_id on public.partners for each row execute function public.trg_client_owner();

-- moving the card sets the status; Mark Won, Mark Lost and the mailbox set the stage
create or replace function public.trg_tender_stage()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare st text; moved boolean;
begin
  moved := new.stage_id is not null and (tg_op = 'INSERT' or new.stage_id is distinct from old.stage_id);
  if new.stage_id is not null then
    select status into st from public.tender_stages where id = new.stage_id and company_id = new.company_id;
    if st is null then raise exception 'That stage belongs to another company.'; end if;
  end if;
  if moved then new.status := st;
  elsif new.stage_id is null or st is distinct from coalesce(new.status, 'draft') then
    new.stage_id := (select id from public.tender_stages where company_id = new.company_id and status = coalesce(new.status, 'draft') order by sequence, created_at limit 1);
  end if;
  return new;
end $$;
drop trigger if exists trg_tender_stage on public.tenders;
create trigger trg_tender_stage before insert or update of stage_id, status on public.tenders for each row execute function public.trg_tender_stage();

-- a stage whose status changes takes its tenders with it; a stage in use cannot go
create or replace function public.trg_tender_stage_change()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from public.companies where id = old.company_id) and exists (select 1 from public.tenders where stage_id = old.id) then
      raise exception 'Move the tenders out of this stage first.';
    end if;
    return old;
  end if;
  if new.status is distinct from old.status then update public.tenders set status = new.status where stage_id = new.id; end if;
  return new;
end $$;
drop trigger if exists trg_tender_stage_change on public.tender_stages;
create trigger trg_tender_stage_change after update of status on public.tender_stages for each row execute function public.trg_tender_stage_change();
drop trigger if exists trg_tender_stage_del on public.tender_stages;
create trigger trg_tender_stage_del before delete on public.tender_stages for each row execute function public.trg_tender_stage_change();
revoke all on function public.trg_client_owner(), public.trg_tender_stage(), public.trg_tender_stage_change() from public, anon, authenticated;
-- @chunk
-- ---------------------------------------------------------------- what the screens call
-- colleagues who can open this company: names for the Owner and Share fields
create or replace function public.client_people(p_company uuid)
returns table(user_id uuid, name text, private_clients boolean)
language sql stable security definer set search_path to 'public' as $$
  select m.user_id, coalesce(nullif(btrim(p.full_name), ''), split_part(u.email, '@', 1)), m.private_clients
    from public.org_members m join public.companies c on c.id = p_company and c.org_id = m.org_id
    join auth.users u on u.id = m.user_id left join public.profiles p on p.id = m.user_id
   where p_company in (select public.my_company_ids())
     and coalesce(m.status, 'active') = 'active' and (m.expires_at is null or m.expires_at > now())
     and (m.company_ids is null or cardinality(m.company_ids) = 0 or p_company = any(m.company_ids))
   order by 2
$$;

create or replace function public.share_client(p_entity text, p_id uuid, p_user uuid, p_on boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
declare cid uuid; own uuid; nm text; app text; me text;
begin
  if p_entity = 'lead' then select company_id, user_id, name into cid, own, nm from public.crm_leads where id = p_id; app := 'crm';
  elsif p_entity = 'tender' then select company_id, owner_id, coalesce(number || ' ', '') || name into cid, own, nm from public.tenders where id = p_id; app := 'estimation';
  elsif p_entity = 'partner' then select company_id, owner_id, name into cid, own, nm from public.partners where id = p_id; app := 'contacts';
  else raise exception 'Nothing to share.'; end if;
  if cid is null or cid not in (select public.my_company_ids()) then raise exception 'That record no longer exists.'; end if;
  -- the owner decides; a person it was shared with cannot pass it on
  if not (own = auth.uid() or (not public.my_private_list() and public.can_write_app(cid, array[app]))) then
    raise exception 'Only the owner or a manager can share this.';
  end if;
  if not p_on then
    delete from public.client_shares where entity = p_entity and entity_id = p_id and user_id = p_user;
    return;
  end if;
  if not exists (select 1 from public.client_people(cid) x where x.user_id = p_user) then
    raise exception 'That person cannot open this company.';
  end if;
  insert into public.client_shares(company_id, entity, entity_id, user_id, shared_by)
  values (cid, p_entity, p_id, p_user, auth.uid()) on conflict do nothing;
  if found and p_user <> auth.uid() then
    select x.name into me from public.client_people(cid) x where x.user_id = auth.uid();
    insert into public.notifications(company_id, user_id, kind, title, body, link_action, link_id, actor_name)
    values (cid, p_user, 'handoff', coalesce(me, 'A colleague') || ' shared a client with you', nm, 'crm.shared', p_id, me);
  end if;
end $$;

-- Everything shared with me, without costs or margins: a rep with no Estimation
-- access still sees the bid, its stage and what was offered.
create or replace function public.shared_with_me(p_company uuid)
returns table(entity text, id uuid, number text, name text, stage text, client text, contact text, phone text, email text,
              amount numeric, currency text, shared_by text, shared_at timestamptz)
language sql stable security definer set search_path to 'public' as $$
  select s.entity, s.entity_id, x.number, x.name, x.stage, x.client, x.contact, x.phone, x.email, x.amount, x.currency,
         (select coalesce(nullif(btrim(p.full_name), ''), 'A colleague') from public.profiles p where p.id = s.shared_by), s.created_at
    from public.client_shares s
    join lateral (
      select null::text as number, l.name, st.name as stage, pa.name as client, l.contact_name as contact, l.phone, l.email, l.quoted_amount as amount, l.quoted_currency as currency
        from public.crm_leads l left join public.crm_stages st on st.id = l.stage_id left join public.partners pa on pa.id = l.partner_id
       where s.entity = 'lead' and l.id = s.entity_id
      union all
      select t.number, t.name, ts.name, pa.name, t.contact_name, null, t.contact_email, t.offered_amount, t.offered_currency
        from public.tenders t left join public.tender_stages ts on ts.id = t.stage_id left join public.partners pa on pa.id = t.partner_id
       where s.entity = 'tender' and t.id = s.entity_id
      union all
      select null, p.name, null, p.name, p.contact_person, coalesce(p.mobile, p.phone), p.email, null, null
        from public.partners p where s.entity = 'partner' and p.id = s.entity_id
    ) x on true
   where s.user_id = auth.uid() and s.company_id = p_company and p_company in (select public.my_company_ids())
   order by s.created_at desc
$$;

create or replace function public.set_member_private_clients(p_member uuid, p_on boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not public._can_admin_member(p_member) then raise exception 'You do not have permission to change this member.'; end if;
  update public.org_members set private_clients = coalesce(p_on, false) where id = p_member;
end $$;
revoke all on function public.client_people(uuid), public.share_client(text, uuid, uuid, boolean),
  public.shared_with_me(uuid), public.set_member_private_clients(uuid, boolean) from public, anon;
grant execute on function public.client_people(uuid), public.share_client(text, uuid, uuid, boolean),
  public.shared_with_me(uuid), public.set_member_private_clients(uuid, boolean) to authenticated;

-- a deleted record leaves no share behind
create or replace function public.trg_client_shares_clean()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  delete from public.client_shares where entity_id = old.id and entity = case tg_table_name when 'crm_leads' then 'lead' when 'tenders' then 'tender' else 'partner' end;
  return old;
end $$;
revoke all on function public.trg_client_shares_clean() from public, anon, authenticated;
drop trigger if exists trg_client_shares_clean on public.crm_leads;
create trigger trg_client_shares_clean after delete on public.crm_leads for each row execute function public.trg_client_shares_clean();
drop trigger if exists trg_client_shares_clean on public.tenders;
create trigger trg_client_shares_clean after delete on public.tenders for each row execute function public.trg_client_shares_clean();
drop trigger if exists trg_client_shares_clean on public.partners;
create trigger trg_client_shares_clean after delete on public.partners for each row execute function public.trg_client_shares_clean();

-- the four standard stages for every company that already has tenders; the screen adds
-- them for a new one
insert into public.tender_stages(company_id, name, sequence, status)
select c.company_id, s.name, s.sequence, s.status
  from (select distinct company_id from public.tenders) c
 cross join (values ('Draft', 10, 'draft'), ('Submitted', 20, 'submitted'), ('Won', 30, 'won'), ('Lost', 40, 'lost')) s(name, sequence, status)
 where not exists (select 1 from public.tender_stages x where x.company_id = c.company_id);
update public.tenders set stage_id = null where stage_id is null;
notify pgrst, 'reload schema';

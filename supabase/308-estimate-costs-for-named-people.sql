-- 308: a company can keep its estimate costs to named people
--
-- What a bid costs, its margin and its cost sheet used to sit on the tender itself, so
-- everyone who could open the bid could read them, on screen or through the API.
-- 1. estimate_cost_viewers: the people who may see them, per company. A company with
--    nobody listed works as before: whoever opens Estimation or Sales sees the costs.
--    A company with names shows them to those people only, whatever the role, and only
--    the organisation's owner can change the names.
-- 2. tender_costs and tender_line_costs hold the figures, each with its own policy. The
--    old columns stay but are always empty: a trigger moves what is written there.
-- 3. The same people see the project cost budget and the files kept as costing files.
-- 4. A backup taken by anybody else leaves these tables out and says so.
-- The bid, its client, its selling prices and its revisions stay visible to the role.

-- ---------------------------------------------------------------- who
create table if not exists public.estimate_cost_viewers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  added_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, user_id)
);
alter table public.estimate_cost_viewers enable row level security;
revoke all on public.estimate_cost_viewers from anon, authenticated;
grant select on public.estimate_cost_viewers to authenticated;
drop policy if exists estimate_cost_viewers_r on public.estimate_cost_viewers;
create policy estimate_cost_viewers_r on public.estimate_cost_viewers for select to authenticated
  using (company_id in (select public.my_company_ids()));

-- Companies whose costs are closed to me: names are listed and mine is not one of them.
create or replace function public.my_cost_closed_ids()
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select distinct v.company_id from public.estimate_cost_viewers v
   where not exists (select 1 from public.estimate_cost_viewers me
                      where me.company_id = v.company_id and me.user_id = auth.uid())
$$;
revoke all on function public.my_cost_closed_ids() from public, anon;
grant execute on function public.my_cost_closed_ids() to authenticated;

create or replace function public.set_estimate_cost_viewer(p_company uuid, p_user uuid, p_on boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from public.org_members m join public.companies c on c.org_id = m.org_id
                  where c.id = p_company and m.user_id = auth.uid() and m.role = 'owner' and coalesce(m.status, 'active') = 'active') then
    raise exception 'Only the owner decides who sees estimate costs.';
  end if;
  if not coalesce(p_on, false) then
    delete from public.estimate_cost_viewers where company_id = p_company and user_id = p_user;
    return;
  end if;
  if not exists (select 1 from public.client_people(p_company) x where x.user_id = p_user) then
    raise exception 'That person cannot open this company.';
  end if;
  insert into public.estimate_cost_viewers(company_id, user_id, added_by) values (p_company, p_user, auth.uid()) on conflict do nothing;
end $$;
revoke all on function public.set_estimate_cost_viewer(uuid, uuid, boolean) from public, anon;
grant execute on function public.set_estimate_cost_viewer(uuid, uuid, boolean) to authenticated;

-- ---------------------------------------------------------------- where the figures live
-- The references are checked at commit: the trigger below writes the costs just before
-- the tender or the line they belong to.
create table if not exists public.tender_costs (
  tender_id uuid primary key references public.tenders(id) on delete cascade deferrable initially deferred,
  company_id uuid not null references public.companies(id) on delete cascade,
  cost_sheet jsonb,
  total_cost numeric(18,4),
  margin_pct numeric(9,4),
  notes text,
  updated_at timestamptz not null default now()
);
create index if not exists idx_tender_costs_company on public.tender_costs(company_id);

create table if not exists public.tender_line_costs (
  line_id uuid primary key references public.tender_lines(id) on delete cascade deferrable initially deferred,
  company_id uuid not null references public.companies(id) on delete cascade,
  tender_id uuid not null references public.tenders(id) on delete cascade deferrable initially deferred,
  material_cost numeric(18,4) not null default 0,
  labour_cost numeric(18,4) not null default 0,
  subcontract_cost numeric(18,4) not null default 0,
  other_cost numeric(18,4) not null default 0,
  margin_pct numeric(9,4)
);
create index if not exists idx_tender_line_costs_tender on public.tender_line_costs(tender_id);

alter table public.tender_costs enable row level security;
alter table public.tender_line_costs enable row level security;
revoke all on public.tender_costs, public.tender_line_costs from anon;
grant select, insert, update, delete on public.tender_costs, public.tender_line_costs to authenticated;
-- @chunk
do $$
declare t text;
begin
  foreach t in array array['tender_costs', 'tender_line_costs'] loop
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select to authenticated using (company_id in (select public.my_view_company_ids(''{estimation,sales}''::text[])))', t || '_r', t);
    execute format('drop policy if exists %I on public.%I', t || '_w', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.can_write_company(company_id) and public.can_write_app(company_id, ''{estimation,sales}''::text[])) with check (public.can_write_company(company_id) and public.can_write_app(company_id, ''{estimation,sales}''::text[]))', t || '_w', t);
    -- the figures of a bid that is somebody else's client stay hidden with it
    execute format('drop policy if exists rg_private on public.%I', t);
    execute format('create policy rg_private on public.%I as restrictive for all to authenticated using (not (tender_id in (select public.my_hidden_ids(''tender'')))) with check (not (tender_id in (select public.my_hidden_ids(''tender''))))', t);
  end loop;
  foreach t in array array['tender_costs', 'tender_line_costs', 'project_budgets'] loop
    execute format('drop policy if exists rg_cost on public.%I', t);
    execute format('create policy rg_cost on public.%I as restrictive for all to authenticated using (not (company_id in (select public.my_cost_closed_ids()))) with check (not (company_id in (select public.my_cost_closed_ids())))', t);
  end loop;
end $$;

-- Priced lines are rewritten whole on every save, so somebody who cannot see their costs
-- must not be able to rewrite them. Reading them (quantity and selling price) stays open.
drop policy if exists rg_cost_i on public.tender_lines;
create policy rg_cost_i on public.tender_lines as restrictive for insert to authenticated
  with check (not (company_id in (select public.my_cost_closed_ids())));
drop policy if exists rg_cost_u on public.tender_lines;
create policy rg_cost_u on public.tender_lines as restrictive for update to authenticated
  using (not (company_id in (select public.my_cost_closed_ids())));
drop policy if exists rg_cost_d on public.tender_lines;
create policy rg_cost_d on public.tender_lines as restrictive for delete to authenticated
  using (not (company_id in (select public.my_cost_closed_ids())));
-- @chunk
-- ---------------------------------------------------------------- nothing stays on the open tables
create or replace function public.trg_tender_cost_move()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if (new.cost_sheet is not null or new.total_cost is not null or new.margin_pct is not null)
     and new.company_id not in (select public.my_cost_closed_ids() where auth.uid() is not null) then
    insert into public.tender_costs as c (tender_id, company_id, cost_sheet, total_cost, margin_pct)
    values (new.id, new.company_id, new.cost_sheet, new.total_cost, new.margin_pct)
    on conflict (tender_id) do update set
      cost_sheet = coalesce(excluded.cost_sheet, c.cost_sheet),
      total_cost = coalesce(excluded.total_cost, c.total_cost),
      margin_pct = coalesce(excluded.margin_pct, c.margin_pct), updated_at = now();
  end if;
  new.cost_sheet := null; new.total_cost := null; new.margin_pct := null;
  return new;
end $$;

create or replace function public.trg_tender_line_cost_move()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if coalesce(new.material_cost, new.labour_cost, new.subcontract_cost, new.other_cost, new.margin_pct) is not null
     and new.company_id not in (select public.my_cost_closed_ids() where auth.uid() is not null) then
    insert into public.tender_line_costs as c (line_id, company_id, tender_id, material_cost, labour_cost, subcontract_cost, other_cost, margin_pct)
    values (new.id, new.company_id, new.tender_id, coalesce(new.material_cost, 0), coalesce(new.labour_cost, 0), coalesce(new.subcontract_cost, 0), coalesce(new.other_cost, 0), new.margin_pct)
    on conflict (line_id) do update set
      material_cost = coalesce(new.material_cost, c.material_cost), labour_cost = coalesce(new.labour_cost, c.labour_cost),
      subcontract_cost = coalesce(new.subcontract_cost, c.subcontract_cost), other_cost = coalesce(new.other_cost, c.other_cost),
      margin_pct = coalesce(new.margin_pct, c.margin_pct);
  end if;
  new.material_cost := null; new.labour_cost := null; new.subcontract_cost := null; new.other_cost := null; new.margin_pct := null;
  return new;
end $$;
revoke all on function public.trg_tender_cost_move(), public.trg_tender_line_cost_move() from public, anon, authenticated;

alter table public.tenders alter column margin_pct drop default, alter column total_cost drop default;
alter table public.tender_lines alter column material_cost drop default, alter column labour_cost drop default,
  alter column subcontract_cost drop default, alter column other_cost drop default, alter column margin_pct drop default;

drop trigger if exists trg_tender_cost_move on public.tenders;
create trigger trg_tender_cost_move before insert or update of cost_sheet, total_cost, margin_pct on public.tenders
  for each row execute function public.trg_tender_cost_move();
drop trigger if exists trg_tender_line_cost_move on public.tender_lines;
create trigger trg_tender_line_cost_move before insert or update of material_cost, labour_cost, subcontract_cost, other_cost, margin_pct on public.tender_lines
  for each row execute function public.trg_tender_line_cost_move();

-- what is already there moves the same way
update public.tenders set cost_sheet = cost_sheet where cost_sheet is not null or total_cost is not null or margin_pct is not null;
update public.tender_lines set material_cost = material_cost
 where coalesce(material_cost, labour_cost, subcontract_cost, other_cost, margin_pct) is not null;
-- @chunk
-- ---------------------------------------------------------------- winning a bid
-- The budget is carried by the database, so a bid marked Won by somebody who does not see
-- its costs still gives the project its budget.
create or replace function public.tender_budget_to_project(p_tender uuid)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare t public.tenders; c public.tender_costs; n integer := 0;
begin
  select * into t from public.tenders where id = p_tender;
  if t.id is null or t.project_id is null or t.id in (select public.my_hidden_ids('tender'))
     or not public.can_write_company(t.company_id) or not public.can_write_app(t.company_id, '{estimation,sales}'::text[]) then
    raise exception 'Your role cannot turn this tender into a project.';
  end if;
  if not exists (select 1 from public.projects p where p.id = t.project_id and p.source_tender_id = t.id and p.company_id = t.company_id)
     or exists (select 1 from public.project_budgets b where b.project_id = t.project_id) then return 0; end if;
  select * into c from public.tender_costs where tender_id = p_tender;
  if c.cost_sheet is not null and coalesce(jsonb_array_length(case when jsonb_typeof(c.cost_sheet->'cols') = 'array' then c.cost_sheet->'cols' end), 0) > 0 then
    if coalesce(c.total_cost, 0) > 0 then
      insert into public.project_budgets(company_id, project_id, category, description, amount)
      values (t.company_id, t.project_id, 'Estimate cost', 'From tender ' || coalesce(t.number, ''), c.total_cost);
      n := 1;
    end if;
    return n;
  end if;
  insert into public.project_budgets(company_id, project_id, category, description, amount)
  select t.company_id, t.project_id, x.cat, 'From tender ' || coalesce(t.number, ''), x.amt
    from (select sum(l.quantity * k.material_cost) m, sum(l.quantity * k.labour_cost) la, sum(l.quantity * k.subcontract_cost) s, sum(l.quantity * k.other_cost) o
            from public.tender_line_costs k join public.tender_lines l on l.id = k.line_id where k.tender_id = p_tender) q
   cross join lateral (values ('Material', q.m), ('Labour', q.la), ('Subcontract', q.s), ('Overhead / other', q.o)) x(cat, amt)
   where x.amt > 0;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.tender_budget_to_project(uuid) from public, anon;
grant execute on function public.tender_budget_to_project(uuid) to authenticated;

-- ---------------------------------------------------------------- files
-- A file kept on a bid as a costing file (entity tender_cost) follows the costs.
create or replace function public.media_cost_closed(p_entity text, p_id uuid, p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select case when p_entity is distinct from 'tender_cost' then false
              else p_company is null or p_company in (select public.my_cost_closed_ids())
                   or not public.can_view_app(p_company, '{estimation,sales}'::text[])
                   or p_id in (select public.my_hidden_ids('tender')) end
$$;
revoke all on function public.media_cost_closed(text, uuid, uuid) from public, anon;
grant execute on function public.media_cost_closed(text, uuid, uuid) to authenticated;
drop policy if exists media_cost_private on public.media;
create policy media_cost_private on public.media as restrictive for all to authenticated
  using (entity is distinct from 'tender_cost' or not public.media_cost_closed(entity, entity_id, company_id))
  with check (entity is distinct from 'tender_cost' or not public.media_cost_closed(entity, entity_id, company_id));

create or replace function public.media_visible(p_path text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.media m
                  where m.path = p_path
                    and m.company_id is not null
                    and m.company_id in (select public.my_company_ids())
                    and (m.entity is distinct from 'ask' or public.ask_can_see(m.entity_id))
                    and (m.entity is distinct from 'email' or public.email_visible(m.entity_id))
                    and not public.media_cost_closed(m.entity, m.entity_id, m.company_id)
                    and not coalesce(public.media_client_hidden(m.entity, m.entity_id), false));
$$;

-- A costing sheet that arrives by email: in a company with names listed, the email is
-- restricted, as a payroll email already is, and its file is not copied into Orbit.
create or replace function public.trg_costing_mail()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.name ~* '(costing|cost[ _-]*sheet)' and exists (select 1 from public.estimate_cost_viewers v where v.company_id = new.company_id) then
    update public.email_messages set restricted = true where id = new.email_id and not restricted;
  end if;
  return new;
end $$;
revoke all on function public.trg_costing_mail() from public, anon, authenticated;
drop trigger if exists trg_costing_mail on public.email_attachments;
create trigger trg_costing_mail after insert on public.email_attachments for each row execute function public.trg_costing_mail();

notify pgrst, 'reload schema';
-- @chunk
-- ---------------------------------------------------------------- backups
-- The live function with one change: the cost tables are skipped for somebody they are closed to.
CREATE OR REPLACE FUNCTION public.backup_build(p_company uuid)
 RETURNS TABLE(table_count integer, row_count integer, size_bytes bigint, checksum text, manifest jsonb, payload jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  pl record; doc jsonb := '{}'::jsonb; man jsonb := '{}'::jsonb;
  rows_json jsonb; n integer; total integer := 0; tcount integer := 0;
  ids uuid[]; sz bigint; sql text;
  closed boolean := auth.uid() is not null and p_company in (select public.my_cost_closed_ids());
begin
  if not public.can_manage_app(p_company, '{settings}'::text[]) then
    raise exception 'Taking a backup of this company needs Manage in Settings on your role.';
  end if;

  create temp table if not exists _bk_ids (tbl text primary key, ids uuid[]) on commit drop;
  truncate _bk_ids;

  for pl in select * from public.backup_table_plan() loop
    if closed and pl.tbl in ('tender_costs', 'tender_line_costs', 'project_budgets') then continue; end if;
    begin
      if pl.depth = 0 then
        sql := format('select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb), count(*) from public.%I t where t.company_id = $1', pl.tbl);
        execute sql into rows_json, n using p_company;
      else
        select i.ids into ids from _bk_ids i where i.tbl = pl.parent;
        if ids is null or array_length(ids, 1) is null then
          rows_json := '[]'::jsonb; n := 0;
        else
          sql := format('select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb), count(*) from public.%I t where t.%I = any($1)', pl.tbl, pl.fk_col);
          execute sql into rows_json, n using ids;
        end if;
      end if;
    exception when others then
      rows_json := '[]'::jsonb; n := 0;
    end;

    -- remember this table's own ids so its children can be found next round
    begin
      execute format('select array_agg(x.id) from jsonb_to_recordset($1) as x(id uuid)') into ids using rows_json;
      insert into _bk_ids (tbl, ids) values (pl.tbl, ids) on conflict (tbl) do update set ids = excluded.ids;
    exception when others then
      insert into _bk_ids (tbl, ids) values (pl.tbl, null) on conflict (tbl) do nothing;
    end;

    if n > 0 then
      doc := doc || jsonb_build_object(pl.tbl, rows_json);
      man := man || jsonb_build_object(pl.tbl, n);
      total := total + n; tcount := tcount + 1;
    end if;
  end loop;

  -- the company's own row, so a restore has something to build from
  doc := doc || jsonb_build_object('_company', (select to_jsonb(c) from public.companies c where c.id = p_company));
  doc := doc || jsonb_build_object('_meta', jsonb_build_object(
    'taken_at', now(), 'company_id', p_company, 'format', 1,
    'note', 'Every row of every table belonging to this company. File attachments are stored separately and are not inside this document.'
      || case when closed then ' Left out because your account does not see them: estimate costs, margins and project cost budgets.' else '' end));

  sz := length(doc::text);
  return query select tcount, total, sz, md5(doc::text), man, doc;
end $function$;

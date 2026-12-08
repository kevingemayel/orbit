-- ============================================================================
--  Orbit ERP - UNIT / PANEL MILESTONE BILLING  (status drives payment)
--  A fabricated unit (facade window / panel) carries a contract value split
--  into milestone slices: material-at-factory, fabricated, delivered, installed.
--  Each milestone is ticked by the responsible team; a tick unlocks that slice
--  for the progress certificate. Missing items sit on a per-milestone "to finish"
--  list and hold back a % of the slice until cleared. Units group into zones;
--  the material take-off and its POs attach to the group. Company-scoped RLS,
--  same pattern as panels (80-panels.sql): read via my_company_ids(), write via
--  can_write_company().
-- ============================================================================

-- 1. Panel groups (zone / material take-off carrier)
create table if not exists public.panel_groups (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid references public.projects(id) on delete set null,
  name text default '',
  code text default '',
  material_at timestamptz,            -- procurement ticks "material at factory"
  material_by uuid,
  notes text default '',
  created_at timestamptz default now()
);
create index if not exists idx_panel_groups on public.panel_groups(company_id, project_id);
alter table public.panel_groups enable row level security;
drop policy if exists panel_groups_r on public.panel_groups;
create policy panel_groups_r on public.panel_groups for select using (company_id in (select public.my_company_ids()));
drop policy if exists panel_groups_w on public.panel_groups;
create policy panel_groups_w on public.panel_groups for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));

-- 2. Extend panels: grouping, pricing basis, contract value, who-ticked stamps
alter table public.panels add column if not exists group_id uuid references public.panel_groups(id) on delete set null;
alter table public.panels add column if not exists pricing_basis text default 'unit';   -- 'unit' | 'sqm'
alter table public.panels add column if not exists qty numeric(20,4) default 1;
alter table public.panels add column if not exists boq_id uuid references public.project_boq(id) on delete set null;
alter table public.panels add column if not exists unit_rate numeric(20,4);
alter table public.panels add column if not exists contract_value numeric(20,4) default 0;
alter table public.panels add column if not exists fabricated_by uuid;
alter table public.panels add column if not exists ready_by uuid;
alter table public.panels add column if not exists delivered_by uuid;
alter table public.panels add column if not exists installed_by uuid;
alter table public.panels add column if not exists material_at timestamptz;
alter table public.panels add column if not exists material_by uuid;
create index if not exists idx_panels_boq on public.panels(boq_id);
create index if not exists idx_panels_group on public.panels(group_id);

-- 3. Per-unit milestone billing rows
create table if not exists public.panel_milestones (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  panel_id uuid not null references public.panels(id) on delete cascade,
  milestone_key text not null,        -- material | fabricated | delivered | installed
  seq int default 0,
  label text default '',
  slice_pct numeric(9,4) default 0,
  holdback_pct numeric(9,4) default 0,
  reached boolean default false,
  reached_at timestamptz,
  reached_by uuid,
  released boolean default false,     -- held-back portion released (to-finish cleared)
  released_at timestamptz,
  created_at timestamptz default now()
);
create unique index if not exists idx_panel_milestones_u on public.panel_milestones(panel_id, milestone_key);
create index if not exists idx_panel_milestones on public.panel_milestones(company_id, panel_id);
alter table public.panel_milestones enable row level security;
drop policy if exists panel_milestones_r on public.panel_milestones;
create policy panel_milestones_r on public.panel_milestones for select using (company_id in (select public.my_company_ids()));
drop policy if exists panel_milestones_w on public.panel_milestones;
create policy panel_milestones_w on public.panel_milestones for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));

-- 4. Per-milestone "to finish" (missing components) list
create table if not exists public.panel_todos (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  panel_id uuid not null references public.panels(id) on delete cascade,
  milestone_key text default '',
  description text default '',
  is_open boolean default true,
  created_by uuid,
  created_at timestamptz default now(),
  closed_at timestamptz,
  closed_by uuid
);
create index if not exists idx_panel_todos on public.panel_todos(company_id, panel_id, is_open);
alter table public.panel_todos enable row level security;
drop policy if exists panel_todos_r on public.panel_todos;
create policy panel_todos_r on public.panel_todos for select using (company_id in (select public.my_company_ids()));
drop policy if exists panel_todos_w on public.panel_todos;
create policy panel_todos_w on public.panel_todos for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));

-- 5. Milestone slice templates: org default when project_id is null, per-project
--    override otherwise. Edited by delete-then-insert in the app, so no unique key.
create table if not exists public.panel_slice_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid references public.projects(id) on delete cascade,
  milestone_key text not null,
  label text default '',
  slice_pct numeric(9,4) default 0,
  holdback_pct numeric(9,4) default 0,
  seq int default 0
);
create index if not exists idx_panel_slice_templates on public.panel_slice_templates(company_id, project_id);
alter table public.panel_slice_templates enable row level security;
drop policy if exists panel_slice_templates_r on public.panel_slice_templates;
create policy panel_slice_templates_r on public.panel_slice_templates for select using (company_id in (select public.my_company_ids()));
drop policy if exists panel_slice_templates_w on public.panel_slice_templates;
create policy panel_slice_templates_w on public.panel_slice_templates for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id));

notify pgrst, 'reload schema';
select 'unit milestone billing ready' as done;

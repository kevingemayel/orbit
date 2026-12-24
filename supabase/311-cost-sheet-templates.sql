-- 311: templates for the cost sheet of a bid.
--
-- A template is a whole workbook (tabs, formulas, factors, formats) that a new bid starts
-- from. It carries the company's own rates, so it is a cost: when a company keeps its costs
-- to named people (migration 308) nobody else reads or changes its templates, and
-- backup_build leaves the table out for them because of the rg_cost policy (migration 310).
-- The rows are data each company makes on the Templates screen. Nothing is added here.
--
-- Undo: drop table public.cost_sheet_templates;

create table if not exists public.cost_sheet_templates (
  id           uuid primary key default gen_random_uuid(),
  company_id   uuid not null references public.companies(id) on delete cascade,
  name         text not null check (btrim(name) <> ''),
  category     text,                         -- what it prices: a window system, steel, painting
  size         text check (size in ('small', 'medium', 'large')),
  description  text,                         -- when to use it, and the limits of its size
  sheet        jsonb not null default '{}'::jsonb,
  sort         integer not null default 0,
  is_active    boolean not null default true,
  created_by   uuid default auth.uid(),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists idx_cost_sheet_templates_company on public.cost_sheet_templates(company_id, sort);

alter table public.cost_sheet_templates enable row level security;
revoke all on public.cost_sheet_templates from anon;
grant select, insert, update, delete on public.cost_sheet_templates to authenticated;

drop policy if exists cost_sheet_templates_r on public.cost_sheet_templates;
create policy cost_sheet_templates_r on public.cost_sheet_templates for select to authenticated
  using (company_id in (select public.my_view_company_ids('{estimation,sales}')));
drop policy if exists cost_sheet_templates_w on public.cost_sheet_templates;
create policy cost_sheet_templates_w on public.cost_sheet_templates for all to authenticated
  using (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation,sales}'))
  with check (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation,sales}'));
drop policy if exists rg_cost on public.cost_sheet_templates;
create policy rg_cost on public.cost_sheet_templates as restrictive for all to authenticated
  using (not (company_id in (select public.my_cost_closed_ids())))
  with check (not (company_id in (select public.my_cost_closed_ids())));

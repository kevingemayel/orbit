-- One-spine window billing: a project can bill from its window/unit schedule.
-- When on, the Schedule of Values (BOQ) is generated from the window groups and
-- the progress certificate is valued from each window's reached milestones, so the
-- window register is the single source for estimate + certificate (no separate BOQ
-- kept in sync). Off by default, so every other kind of project is unchanged.
alter table public.projects
  add column if not exists unit_billing boolean not null default false;

notify pgrst, 'reload schema';

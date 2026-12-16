-- 270: Openings register
-- Each opening (window / door / panel) of a project already lives in public.panels.
-- Add where it sits (floor, apartment) and the status of its two workshop lists,
-- so the technical team can follow, per opening, whether the fabrication (cutting)
-- list and the glass cutting list are pending, in progress or issued.
-- Additive only: nullable text columns plus defaulted status columns.

alter table public.panels add column if not exists floor text;
alter table public.panels add column if not exists apartment text;
alter table public.panels add column if not exists fab_list_status text not null default 'pending';
alter table public.panels add column if not exists glass_list_status text not null default 'pending';
alter table public.panels add column if not exists fab_list_at timestamptz;
alter table public.panels add column if not exists glass_list_at timestamptz;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'panels_fab_list_status_chk') then
    alter table public.panels add constraint panels_fab_list_status_chk check (fab_list_status in ('pending','in_progress','issued','na'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'panels_glass_list_status_chk') then
    alter table public.panels add constraint panels_glass_list_status_chk check (glass_list_status in ('pending','in_progress','issued','na'));
  end if;
end $$;

create index if not exists panels_project_floor_idx on public.panels (project_id, floor, apartment);

-- Stamp the date a list becomes issued (cleared if it goes back).
create or replace function public.panels_list_stamp() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' or new.fab_list_status is distinct from old.fab_list_status then
    new.fab_list_at := case when new.fab_list_status = 'issued' then coalesce(new.fab_list_at, now()) else null end;
  end if;
  if tg_op = 'INSERT' or new.glass_list_status is distinct from old.glass_list_status then
    new.glass_list_at := case when new.glass_list_status = 'issued' then coalesce(new.glass_list_at, now()) else null end;
  end if;
  return new;
end $$;

drop trigger if exists trg_panels_list_stamp on public.panels;
create trigger trg_panels_list_stamp before insert or update of fab_list_status, glass_list_status on public.panels
  for each row execute function public.panels_list_stamp();

notify pgrst, 'reload schema';

-- Glass types on a purchase order (Ask inbox, Georges, 2026-12-16).
-- A glass order lists its glass types once, each with its full composition
-- ("GL01: 6 mm clear tempered + 12 mm air + 6 mm Low-E"), and the lines only
-- name the type (GL01) and the count. Stored on the order as a JSON array of
-- {code, desc}; printed as its own "Glass types" table under the lines.
alter table public.purchase_orders add column if not exists glass_types jsonb not null default '[]'::jsonb;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'po_glass_types_array') then
    alter table public.purchase_orders add constraint po_glass_types_array check (jsonb_typeof(glass_types) = 'array');
  end if;
end $$;
notify pgrst, 'reload schema';

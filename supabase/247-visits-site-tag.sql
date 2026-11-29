-- 247: tag each website visit with which site it came from.
--
-- The visits table (country/region/engagement, written at the edge by /api/track)
-- was built for spacework.ai. The Galvetti storefront now logs the same way, so
-- one column tells the two apart and the owner portal can show either. Existing
-- rows stay NULL and are read as the main site; Galvetti writes site='galvetti'.
-- Additive and idempotent.
alter table public.visits add column if not exists site text;
create index if not exists idx_visits_site on public.visits(site, created_at desc);

-- the edge function inserts as the anon role; make sure it may write this column too
grant insert (site) on public.visits to anon;

select 'visits.site ready' as done;

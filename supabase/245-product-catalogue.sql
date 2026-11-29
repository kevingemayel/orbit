-- 245: a product becomes the single source of truth for the catalogue.
--
-- One product record now carries everything the brand needs in one place: the
-- descriptions a website shows, the size and finish options a buyer chooses
-- between (each with its own price), the pictures and datasheets, outside links
-- (a video, a 3D model in R2), and a publish switch per channel so nothing
-- reaches a website or a social post until someone marks it published. A public,
-- anon-callable function then hands a website ONLY what is published for it, and
-- never a cost or an account.
--
-- All additive and idempotent: re-running changes nothing. Existing products
-- become status 'draft' with every channel off, so nothing is published by
-- surprise; the app still lists them by is_active exactly as before.

-- 1) product fields -----------------------------------------------------------
alter table public.products add column if not exists short_desc     text;
alter table public.products add column if not exists long_desc      text;
alter table public.products add column if not exists status         text not null default 'draft';
alter table public.products add column if not exists pub_website    boolean not null default false;
alter table public.products add column if not exists pub_instagram  boolean not null default false;
alter table public.products add column if not exists pub_facebook   boolean not null default false;
-- external links: a json array of {kind:'video'|'3d_model'|'datasheet'|'other', url, label}.
-- Large files (video, GLB/USDZ) live in Cloudflare R2 and are referenced by url here, never uploaded to storage.
alter table public.products add column if not exists external_links jsonb not null default '[]'::jsonb;
-- lead_time_days already exists on products (migration added earlier); nothing to add.

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'products_status_chk') then
    alter table public.products add constraint products_status_chk check (status in ('draft','published'));
  end if;
end $$;
create index if not exists idx_products_pub on public.products(company_id, status, pub_website) where pub_website;

-- 2) size and finish options (child tables, not free-text json, so a quote/order can reference one)
create table if not exists public.product_sizes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  name text not null default '',          -- the size label a buyer sees, e.g. "1800"
  width_mm  int,
  depth_mm  int,
  height_mm int,
  price numeric(20,4) not null default 0, -- price for this size (the finish adds a delta)
  sort int not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists idx_product_sizes on public.product_sizes(company_id, product_id, sort);

create table if not exists public.product_finishes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  name text not null default '',          -- e.g. "Calamina"
  price_delta numeric(20,4) not null default 0,   -- added to the size price
  sort int not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists idx_product_finishes on public.product_finishes(company_id, product_id, sort);

alter table public.product_sizes    enable row level security;
alter table public.product_finishes enable row level security;
drop policy if exists product_sizes_rw on public.product_sizes;
create policy product_sizes_rw on public.product_sizes
  using (company_id in (select public.my_company_ids())) with check (public.can_write_company(company_id));
drop policy if exists product_finishes_rw on public.product_finishes;
create policy product_finishes_rw on public.product_finishes
  using (company_id in (select public.my_company_ids())) with check (public.can_write_company(company_id));

-- 3) media gets an explicit order (it already has is_primary)
alter table public.media add column if not exists sort int not null default 0;

-- 4) let an anonymous visitor read ONLY the images and datasheets of a product that
--    is published for the website. The attachments bucket stays private; this one
--    narrow SELECT lets the site's anon client sign a URL for exactly those files and
--    nothing else. The subquery never selects a column called "name", so the bare
--    "name" here is unambiguously storage.objects.name (the object key).
drop policy if exists att_public_catalogue on storage.objects;
create policy att_public_catalogue on storage.objects for select to anon
using (
  bucket_id = 'attachments'
  and name in (
    select m.path from public.media m
    where m.entity = 'product'
      and m.entity_id in (
        select p.id from public.products p
        where p.status = 'published' and p.pub_website = true and p.is_active = true
      )
  )
);

-- 5) the public catalogue: anon-callable, resolves the site by host exactly as
--    site_form_submit does, and returns ONLY published, website-flagged products
--    with only the fields a storefront needs. Never a cost, account, tax or any
--    internal field. Empty list for an unknown or unpublished site.
create or replace function public.public_catalogue(p_host text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_site public.sites; v_host text; v_sub text; v_items jsonb;
begin
  v_host := lower(coalesce(p_host, ''));
  select s.* into v_site from public.sites s
    join public.site_hostnames h on h.site_id = s.id
    where lower(h.hostname) = v_host and h.status = 'active' limit 1;
  if v_site.id is null and v_host like '%.sites.spacework.ai' then
    v_sub := split_part(v_host, '.', 1);
    select s.* into v_site from public.sites s where s.slug = v_sub limit 1;
  end if;
  if v_site.id is null
     or not coalesce(v_site.is_published, false)
     or not coalesce(v_site.is_active, true) then
    return jsonb_build_object('ok', true, 'products', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(prod order by prod->>'name'), '[]'::jsonb) into v_items from (
    select jsonb_build_object(
      'code', p.default_code,
      'name', p.name,
      'short_description', p.short_desc,
      'long_description', p.long_desc,
      'lead_time_days', p.lead_time_days,
      'sizes', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'name', s.name, 'width_mm', s.width_mm, 'depth_mm', s.depth_mm, 'height_mm', s.height_mm, 'price', s.price
        ) order by s.sort, s.name), '[]'::jsonb)
        from public.product_sizes s where s.product_id = p.id),
      'finishes', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'name', f.name, 'price_delta', f.price_delta
        ) order by f.sort, f.name), '[]'::jsonb)
        from public.product_finishes f where f.product_id = p.id),
      'images', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'path', m.path, 'is_primary', m.is_primary, 'alt', m.caption
        ) order by m.is_primary desc, m.sort, m.created_at), '[]'::jsonb)
        from public.media m where m.entity = 'product' and m.entity_id = p.id and m.kind = 'image'),
      'datasheets', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'path', m.path, 'label', m.caption
        ) order by m.sort, m.created_at), '[]'::jsonb)
        from public.media m where m.entity = 'product' and m.entity_id = p.id and m.kind = 'pdf'),
      'links', coalesce(p.external_links, '[]'::jsonb)
    ) as prod
    from public.products p
    where p.company_id = v_site.company_id
      and p.status = 'published' and p.pub_website = true and p.is_active = true
  ) t;

  return jsonb_build_object('ok', true, 'products', v_items);
end $function$;

revoke all on function public.public_catalogue(text) from public;
grant execute on function public.public_catalogue(text) to anon, authenticated;

select 'product catalogue is the source of truth; public_catalogue ready' as done;

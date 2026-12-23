-- 309: priced items. What a company always prices in its bids (a window system per m2, a
-- glass, installation) kept as products of their own kind, with a dated cost and sale price.
--
-- 1. They are products with item_type 'priced', so they can be sold on a quotation or an
--    invoice, and the app keeps them out of buying, stock and production lists.
-- 2. Their cost and sale price do not sit on products, which everybody in the company
--    reads. They are in priced_item_rates, one row per item and date, under the same rule
--    as the costs of an estimate (308): once people are named in estimate_cost_viewers only
--    they see them, otherwise the role decides. The sale price is included because it is the
--    cost plus a usual markup.
-- 3. A price written on such a product (a list edit, an import) is moved there by a trigger.
--
-- Safe to run again.

create table if not exists public.priced_item_rates (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade deferrable initially deferred,
  company_id uuid not null references public.companies(id) on delete cascade,
  valid_from date not null default current_date,
  cost_rate numeric(18,4) not null default 0,
  sale_rate numeric(18,4) not null default 0,
  low numeric(18,4),
  high numeric(18,4),
  bids integer,
  last_used date,
  to_check boolean not null default false,
  note text,
  created_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique (product_id, valid_from)
);
create index if not exists idx_priced_item_rates_company on public.priced_item_rates(company_id, valid_from);

alter table public.priced_item_rates enable row level security;
revoke all on public.priced_item_rates from anon;
grant select, insert, update, delete on public.priced_item_rates to authenticated;

drop policy if exists priced_item_rates_r on public.priced_item_rates;
create policy priced_item_rates_r on public.priced_item_rates for select to authenticated
  using (company_id in (select public.my_view_company_ids('{estimation,sales}'::text[])));
drop policy if exists priced_item_rates_w on public.priced_item_rates;
create policy priced_item_rates_w on public.priced_item_rates for all to authenticated
  using (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation,sales}'::text[]))
  with check (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation,sales}'::text[]));
drop policy if exists rg_cost on public.priced_item_rates;
create policy rg_cost on public.priced_item_rates as restrictive for all to authenticated
  using (not (company_id in (select public.my_cost_closed_ids())))
  with check (not (company_id in (select public.my_cost_closed_ids())));
-- Whoever prices bids files a priced item under a category, so Estimation may add one too.
drop policy if exists rg_ins on public.product_categories;
create policy rg_ins on public.product_categories as restrictive for insert to authenticated
  with check (public.can_write_app(company_id, '{inventory,purchase,sales,kitchen,estimation}'::text[]));
-- @chunk
-- A price written on the product itself becomes today's rate, and the product keeps none.
create or replace function public.trg_priced_item_move()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare o public.priced_item_rates; c numeric; s numeric;
begin
  if new.item_type is distinct from 'priced' then return new; end if;
  if (coalesce(new.list_price, 0) <> 0 or coalesce(new.cost_price, 0) <> 0)
     and new.company_id not in (select public.my_cost_closed_ids() where auth.uid() is not null) then
    select * into o from public.priced_item_rates where product_id = new.id order by valid_from desc limit 1;
    c := coalesce(nullif(new.cost_price, 0), o.cost_rate, 0);
    s := coalesce(nullif(new.list_price, 0), o.sale_rate, 0);
    if o.id is null or c is distinct from o.cost_rate or s is distinct from o.sale_rate then
      insert into public.priced_item_rates (product_id, company_id, valid_from, cost_rate, sale_rate, low, high, bids, last_used, to_check)
      values (new.id, new.company_id, current_date, c, s, o.low, o.high, o.bids, o.last_used, coalesce(o.to_check, false))
      on conflict (product_id, valid_from) do update set cost_rate = excluded.cost_rate, sale_rate = excluded.sale_rate, updated_at = now();
    end if;
  end if;
  new.list_price := 0; new.cost_price := 0; new.cost_rate := null; new.cost_basis := null;
  return new;
end $$;
revoke all on function public.trg_priced_item_move() from public, anon, authenticated;
drop trigger if exists trg_priced_item_move on public.products;
create trigger trg_priced_item_move before insert or update of item_type, list_price, cost_price, cost_rate, cost_basis
  on public.products for each row execute function public.trg_priced_item_move();

notify pgrst, 'reload schema';
-- @chunk
-- ---------------------------------------------------------------- backups
-- As in 308, with the rates of priced items also left out for somebody they are closed to.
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
    if closed and pl.tbl in ('tender_costs', 'tender_line_costs', 'project_budgets', 'priced_item_rates') then continue; end if;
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
      || case when closed then ' Left out because your account does not see them: estimate costs, margins, priced item rates and project cost budgets.' else '' end));

  sz := length(doc::text);
  return query select tcount, total, sz, md5(doc::text), man, doc;
end $function$;

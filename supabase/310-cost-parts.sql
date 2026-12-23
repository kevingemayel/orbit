-- 310: the same cost parts from the estimate to the last bill.
--
-- A cost part is a cost code (Projects > Costs > Cost Codes): profiles, glass, labour, other,
-- or whatever a company uses. Budgets, orders and bills could already carry one; nothing
-- filled it in, so a project's real cost could not be read against its estimate.
--
-- 1. tender_line_parts: what each estimate line is made of, by cost part, and the priced
--    item it came from with the rate used that day. Under the same rule as every other cost
--    of a bid (308).
-- 2. A default cost part on a product type or on a product. A purchase line, a bill line or a
--    stock issue takes the first it finds: its own, its document's, its product's, its product
--    type's. Nothing is written on existing documents and no amount changes.
-- 3. project_cost_parts(): estimate, budget, ordered and spent per project and cost part, in
--    the currency each was written in. It runs with the reader's own rights and returns
--    nothing at all for a company whose costs are closed to them.
-- 4. A won bid gives its project one budget line per cost part instead of a single total.
--
-- Safe to run again.

alter table public.classification_nodes add column if not exists cost_code_id uuid references public.cost_codes(id) on delete set null;
alter table public.products add column if not exists cost_code_id uuid references public.cost_codes(id) on delete set null;
alter table public.stock_moves add column if not exists cost_code_id uuid references public.cost_codes(id) on delete set null;

create table if not exists public.tender_line_parts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  tender_id uuid not null references public.tenders(id) on delete cascade deferrable initially deferred,
  line_id uuid not null references public.tender_lines(id) on delete cascade deferrable initially deferred,
  sequence integer not null default 10,
  cost_code_id uuid references public.cost_codes(id) on delete set null,
  product_id uuid references public.products(id) on delete set null,
  name text,
  quantity numeric(18,6) not null default 1,   -- of the item, in one unit of the line
  cost_rate numeric(18,4),                     -- the item's rates as used in this bid
  sale_rate numeric(18,4),
  amount numeric(18,4) not null default 0      -- its share of the line's unit cost
);
create index if not exists idx_tender_line_parts_line on public.tender_line_parts(line_id);
create index if not exists idx_tender_line_parts_tender on public.tender_line_parts(tender_id);
create index if not exists idx_tender_line_parts_product on public.tender_line_parts(product_id) where product_id is not null;

alter table public.tender_line_parts enable row level security;
revoke all on public.tender_line_parts from anon;
grant select, insert, update, delete on public.tender_line_parts to authenticated;
drop policy if exists tender_line_parts_r on public.tender_line_parts;
create policy tender_line_parts_r on public.tender_line_parts for select to authenticated
  using (company_id in (select public.my_view_company_ids('{estimation,sales}'::text[])));
drop policy if exists tender_line_parts_w on public.tender_line_parts;
create policy tender_line_parts_w on public.tender_line_parts for all to authenticated
  using (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation,sales}'::text[]))
  with check (public.can_write_company(company_id) and public.can_write_app(company_id, '{estimation,sales}'::text[]));
drop policy if exists rg_private on public.tender_line_parts;
create policy rg_private on public.tender_line_parts as restrictive for all to authenticated
  using (not (tender_id in (select public.my_hidden_ids('tender'))))
  with check (not (tender_id in (select public.my_hidden_ids('tender'))));
drop policy if exists rg_cost on public.tender_line_parts;
create policy rg_cost on public.tender_line_parts as restrictive for all to authenticated
  using (not (company_id in (select public.my_cost_closed_ids())))
  with check (not (company_id in (select public.my_cost_closed_ids())));
-- @chunk
-- ---------------------------------------------------------------- which part a product belongs to
create or replace function public.product_cost_codes(p_company uuid)
returns table(product_id uuid, cost_code_id uuid)
language sql stable security invoker set search_path to 'public' as $$
  with recursive up as (
    select n.id as node, n.parent_id, n.cost_code_id, 0 as d
      from public.classification_nodes n where n.company_id = p_company
    union all
    select u.node, n.parent_id, n.cost_code_id, u.d + 1
      from up u join public.classification_nodes n on n.id = u.parent_id
     where u.cost_code_id is null and u.d < 12
  )
  select p.id, coalesce(p.cost_code_id, t.cost_code_id)
    from public.products p
    left join (select node, cost_code_id from up where cost_code_id is not null) t on t.node = p.type_node_id
   where p.company_id = p_company and coalesce(p.cost_code_id, t.cost_code_id) is not null
$$;
revoke all on function public.product_cost_codes(uuid) from public, anon;
grant execute on function public.product_cost_codes(uuid) to authenticated;

-- One row per project, kind, cost part and currency. Kinds: estimate, budget, ordered, bill,
-- issue, labour. A stocked line on a bill is not counted: the project is charged when the
-- material is issued from the store.
create or replace function public.project_cost_parts(p_company uuid, p_project uuid default null)
returns table(project_id uuid, kind text, cost_code_id uuid, currency_code text, amount numeric)
language sql stable security invoker set search_path to 'public' as $$
  with ok as (
    select c.id, c.currency_code as home from public.companies c
     where c.id = p_company and c.id in (select public.my_company_ids())
       and c.id not in (select public.my_cost_closed_ids())
  ), pc as materialized (
    select x.product_id, x.cost_code_id from ok, public.product_cost_codes(ok.id) x
  ), bids as (
    select t.id, t.project_id, k.total_cost from public.tenders t join ok on t.company_id = ok.id
      join public.tender_costs k on k.tender_id = t.id
     where t.project_id is not null and t.status not in ('lost', 'cancelled')
       and (p_project is null or t.project_id = p_project)
  ), bparts as (
    select b.id, b.project_id, x.cost_code_id, sum(l.quantity * x.amount) as amt
      from bids b join public.tender_line_parts x on x.tender_id = b.id join public.tender_lines l on l.id = x.line_id
     group by 1, 2, 3
  ), bills as (
    select i.id, i.project_id, i.cost_code_id, coalesce(i.currency_code, ok.home) as cur, coalesce(nullif(i.amount_untaxed, 0), i.amount_total, 0) as head
      from public.invoices i join ok on i.company_id = ok.id
     where i.move_type = 'in_invoice' and i.state = 'posted' and i.project_id is not null
       and (p_project is null or i.project_id = p_project)
  ), z as (
    select project_id, 'estimate'::text as kind, cost_code_id, (select home from ok) as cur, amt from bparts
    union all   -- what the lines do not split stays visible, without a part
    select b.project_id, 'estimate', null, (select home from ok), coalesce(b.total_cost, 0) - coalesce((select sum(x.amt) from bparts x where x.id = b.id), 0) from bids b
    union all
    select g.project_id, 'budget', g.cost_code_id, ok.home, g.amount from public.project_budgets g join ok on g.company_id = ok.id
     where p_project is null or g.project_id = p_project
    union all
    select o.project_id, 'ordered', coalesce(l.cost_code_id, o.cost_code_id, pc.cost_code_id), coalesce(o.currency_code, ok.home), l.price_subtotal
      from public.purchase_orders o join ok on o.company_id = ok.id
      join public.purchase_order_lines l on l.order_id = o.id left join pc on pc.product_id = l.product_id
     where o.project_id is not null and o.state in ('sent', 'purchase', 'done') and (p_project is null or o.project_id = p_project)
    union all
    select o.project_id, 'ordered', o.cost_code_id, coalesce(o.currency_code, ok.home), coalesce(nullif(o.amount_untaxed, 0), o.amount_total, 0)
      from public.purchase_orders o join ok on o.company_id = ok.id
     where o.project_id is not null and o.state in ('sent', 'purchase', 'done') and (p_project is null or o.project_id = p_project)
       and not exists (select 1 from public.purchase_order_lines l where l.order_id = o.id)
    union all
    select b.project_id, 'bill', coalesce(l.cost_code_id, b.cost_code_id, pc.cost_code_id), b.cur, l.price_subtotal
      from bills b join public.invoice_lines l on l.invoice_id = b.id
      left join public.products p on p.id = l.product_id left join pc on pc.product_id = l.product_id
     where coalesce(p.type, '') not in ('storable', 'consumable')
    union all
    select b.project_id, 'bill', b.cost_code_id, b.cur, b.head from bills b
     where not exists (select 1 from public.invoice_lines l where l.invoice_id = b.id)
    union all
    select m.project_id, 'issue', coalesce(m.cost_code_id, pc.cost_code_id), ok.home, m.quantity * coalesce(p.cost_price, 0)
      from public.stock_moves m join ok on m.company_id = ok.id
      join public.products p on p.id = m.product_id left join pc on pc.product_id = m.product_id
     where m.project_id is not null and (p_project is null or m.project_id = p_project)
    union all
    select j.project_id, 'labour', (select c.id from public.cost_codes c where c.company_id = ok.id and c.is_active and c.category ilike 'labour%' order by c.sort, c.code limit 1), ok.home, j.labour_cost
      from public.install_jobs j join ok on j.company_id = ok.id
     where j.project_id is not null and (p_project is null or j.project_id = p_project)
  )
  select z.project_id, z.kind, z.cost_code_id, z.cur, round(sum(z.amt), 2) from z
   group by 1, 2, 3, 4 having abs(sum(z.amt)) >= 0.05
$$;
revoke all on function public.project_cost_parts(uuid, uuid) from public, anon;
grant execute on function public.project_cost_parts(uuid, uuid) to authenticated;
-- @chunk
-- ---------------------------------------------------------------- a won bid brings its parts
-- As in 308, but with one budget line per cost part where the estimate has them.
create or replace function public.tender_budget_to_project(p_tender uuid)
returns integer language plpgsql security definer set search_path to 'public' as $$
declare t public.tenders; c public.tender_costs; n integer := 0; m integer := 0; split numeric;
begin
  select * into t from public.tenders where id = p_tender;
  if t.id is null or t.project_id is null or t.id in (select public.my_hidden_ids('tender'))
     or not public.can_write_company(t.company_id) or not public.can_write_app(t.company_id, '{estimation,sales}'::text[]) then
    raise exception 'Your role cannot turn this tender into a project.';
  end if;
  if not exists (select 1 from public.projects p where p.id = t.project_id and p.source_tender_id = t.id and p.company_id = t.company_id)
     or exists (select 1 from public.project_budgets b where b.project_id = t.project_id) then return 0; end if;
  select * into c from public.tender_costs where tender_id = p_tender;
  select sum(l.quantity * x.amount) into split from public.tender_line_parts x join public.tender_lines l on l.id = x.line_id
   where x.tender_id = p_tender and x.cost_code_id is not null;
  if coalesce(split, 0) > 0 then
    insert into public.project_budgets(company_id, project_id, cost_code_id, category, description, amount)
    select t.company_id, t.project_id, k.id, coalesce(nullif(k.category, ''), 'Other'), k.name || ', from tender ' || coalesce(t.number, ''), round(sum(l.quantity * x.amount), 2)
      from public.tender_line_parts x join public.tender_lines l on l.id = x.line_id join public.cost_codes k on k.id = x.cost_code_id
     where x.tender_id = p_tender group by k.id, k.name, k.category, k.sort having sum(l.quantity * x.amount) > 0 order by k.sort;
    get diagnostics n = row_count;
    -- the part of the total no line explains is kept, so the budget still equals the estimate
    insert into public.project_budgets(company_id, project_id, category, description, amount)
    select t.company_id, t.project_id, 'Estimate cost', 'Not split, from tender ' || coalesce(t.number, ''), round(c.total_cost, 2) - q.s
      from (select coalesce(sum(b.amount), 0) as s from public.project_budgets b where b.project_id = t.project_id) q
     where abs(round(coalesce(c.total_cost, 0), 2) - q.s) >= 0.01 and coalesce(c.total_cost, 0) > 0;
    get diagnostics m = row_count;
    return n + m;
  end if;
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

-- @chunk
-- ---------------------------------------------------------------- a cost part moves no money
-- Setting the cost part of an order line must not touch an amount. Two triggers rewrote the
-- line's subtotal and the order's totals on any update; now only when a figure changed.
drop trigger if exists trg_po_line_norm on public.purchase_order_lines;
create trigger trg_po_line_norm before insert or update of quantity, unit_price, discount, price_subtotal, uom, product_id, line_type
  on public.purchase_order_lines for each row execute function public.tg_po_line_norm();
create or replace function public.tg_po_lines_totals_upd()
returns trigger language plpgsql as $$
declare o uuid;
begin
  for o in select distinct u.id from nt n join ot p on p.id = n.id cross join lateral (values (n.order_id), (p.order_id)) u(id)
            where u.id is not null and (n.price_subtotal, n.tax_id, n.order_id, n.line_type) is distinct from (p.price_subtotal, p.tax_id, p.order_id, p.line_type) loop
    perform public.po_recompute_totals(o);
  end loop;
  return null;
end $$;

notify pgrst, 'reload schema';
-- @chunk
-- ---------------------------------------------------------------- backups
-- As in 309, but the tables left out for somebody costs are closed to are read from the
-- policy that closes them, so the next cost table is covered without touching this.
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
    if closed and pl.tbl in (select p.tablename from pg_catalog.pg_policies p where p.schemaname = 'public' and p.policyname = 'rg_cost') then continue; end if;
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

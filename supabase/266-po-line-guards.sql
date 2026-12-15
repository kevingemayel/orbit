-- 266: purchase order guards (2026-12-15)
-- Totals, units and products on purchase orders can no longer drift, whoever writes
-- them (the order form, an import, a script or the API):
--   * a line's subtotal is always quantity x price less discount, rounded to cents;
--     headings and notes carry no amount
--   * an order's untaxed, tax and total amounts are always the sum of its lines
--   * units are stored in one spelling (Unit/PCS -> pcs, Kg -> kg, m² -> m2 ...)
--   * an order cannot be confirmed with no lines, or with an item line that has no product
-- Orders already confirmed before this migration are not re-checked for products.

create or replace function public.po_norm_uom(u text) returns text
language sql immutable as $$
  -- only known spelling variants are folded; any other unit is kept exactly as written
  select case
    when u is null or btrim(u) = '' then null
    when lower(btrim(u)) in ('unit','units','pc','pcs','piece','pieces') then 'pcs'
    when btrim(u) in ('m²','M2','sqm','SQM') then 'm2'
    when btrim(u) in ('m³','M3') then 'm3'
    when lower(btrim(u)) in ('kg','kgs') then 'kg'
    when lower(btrim(u)) in ('pack','pair','box','set','roll','sheet','bar','pail','lot','tube','bag') then lower(btrim(u))
    else btrim(u)
  end
$$;

-- 1. line level: subtotal and unit
create or replace function public.tg_po_line_norm() returns trigger
language plpgsql as $$
begin
  if coalesce(NEW.line_type, 'item') in ('section', 'note') then
    NEW.price_subtotal := 0;
    return NEW;
  end if;
  NEW.quantity := coalesce(NEW.quantity, 0);
  NEW.unit_price := coalesce(NEW.unit_price, 0);
  NEW.price_subtotal := round(NEW.quantity * NEW.unit_price * (1 - coalesce(NEW.discount, 0) / 100), 2);
  NEW.uom := public.po_norm_uom(NEW.uom);
  if NEW.uom is null and NEW.product_id is not null then
    select public.po_norm_uom(p.uom) into NEW.uom from public.products p where p.id = NEW.product_id;
  end if;
  return NEW;
end $$;

drop trigger if exists trg_po_line_norm on public.purchase_order_lines;
create trigger trg_po_line_norm before insert or update on public.purchase_order_lines
  for each row execute function public.tg_po_line_norm();

-- 2. order level: header amounts always equal the lines
create or replace function public.po_recompute_totals(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare u numeric; t numeric;
begin
  select coalesce(sum(l.price_subtotal), 0),
         round(coalesce(sum(l.price_subtotal * coalesce(tx.amount, 0) / 100), 0), 2)
    into u, t
    from purchase_order_lines l left join taxes tx on tx.id = l.tax_id
   where l.order_id = p_order and coalesce(l.line_type, 'item') not in ('section', 'note');
  update purchase_orders
     set amount_untaxed = u, amount_tax = t, amount_total = u + t
   where id = p_order
     and (amount_untaxed is distinct from u or amount_tax is distinct from t or amount_total is distinct from u + t);
end $$;

create or replace function public.tg_po_lines_totals_ins() returns trigger
language plpgsql as $$
declare o uuid;
begin
  for o in select distinct order_id from nt where order_id is not null loop perform public.po_recompute_totals(o); end loop;
  return null;
end $$;
create or replace function public.tg_po_lines_totals_upd() returns trigger
language plpgsql as $$
declare o uuid;
begin
  for o in select order_id from nt where order_id is not null union select order_id from ot where order_id is not null loop
    perform public.po_recompute_totals(o);
  end loop;
  return null;
end $$;
create or replace function public.tg_po_lines_totals_del() returns trigger
language plpgsql as $$
declare o uuid;
begin
  for o in select distinct order_id from ot where order_id is not null loop perform public.po_recompute_totals(o); end loop;
  return null;
end $$;

drop trigger if exists trg_po_lines_totals_ins on public.purchase_order_lines;
drop trigger if exists trg_po_lines_totals_upd on public.purchase_order_lines;
drop trigger if exists trg_po_lines_totals_del on public.purchase_order_lines;
create trigger trg_po_lines_totals_ins after insert on public.purchase_order_lines
  referencing new table as nt for each statement execute function public.tg_po_lines_totals_ins();
create trigger trg_po_lines_totals_upd after update on public.purchase_order_lines
  referencing old table as ot new table as nt for each statement execute function public.tg_po_lines_totals_upd();
create trigger trg_po_lines_totals_del after delete on public.purchase_order_lines
  referencing old table as ot for each statement execute function public.tg_po_lines_totals_del();

-- a header write cannot set amounts that disagree with its lines (orders with no lines yet keep what they were given)
create or replace function public.tg_po_header_guard() returns trigger
language plpgsql as $$
declare u numeric; t numeric; n int; noprod int;
begin
  select count(*),
         coalesce(sum(l.price_subtotal), 0),
         round(coalesce(sum(l.price_subtotal * coalesce(tx.amount, 0) / 100), 0), 2),
         count(*) filter (where l.product_id is null)
    into n, u, t, noprod
    from purchase_order_lines l left join taxes tx on tx.id = l.tax_id
   where l.order_id = NEW.id and coalesce(l.line_type, 'item') not in ('section', 'note');
  if n > 0 then
    NEW.amount_untaxed := u; NEW.amount_tax := t; NEW.amount_total := u + t;
  end if;
  if NEW.state = 'purchase' and OLD.state is distinct from 'purchase' then
    if n = 0 then
      raise exception 'Purchase order % has no lines: add at least one line before confirming.', coalesce(NEW.number, '');
    end if;
    if noprod > 0 then
      raise exception 'Purchase order % has % line(s) with no product. Pick a product (a service for work such as cutting, bending or freight) on every line before confirming.', coalesce(NEW.number, ''), noprod;
    end if;
  end if;
  return NEW;
end $$;

drop trigger if exists trg_po_header_guard on public.purchase_orders;
create trigger trg_po_header_guard before update on public.purchase_orders
  for each row execute function public.tg_po_header_guard();

-- 3. products: one spelling per unit
create or replace function public.tg_product_uom_norm() returns trigger
language plpgsql as $$
begin
  NEW.uom := coalesce(public.po_norm_uom(NEW.uom), NEW.uom);
  return NEW;
end $$;
drop trigger if exists trg_product_uom_norm on public.products;
create trigger trg_product_uom_norm before insert or update of uom on public.products
  for each row execute function public.tg_product_uom_norm();

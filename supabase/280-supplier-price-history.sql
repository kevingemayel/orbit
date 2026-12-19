-- ============================================================================
--  280  Supplier price history (email capture step G3)
--
--  product_supplier_prices becomes a dated price history:
--    valid_from / valid_to   a new price for the same supplier, currency, basis
--                            and unit closes the previous one (valid_to = the new
--                            valid_from). valid_to null = the current price.
--    source                  manual | quote | po | invoice | email | import
--    purchase_order_id, invoice_id, email_id, quote_ref   where the price came from
--  When a purchase order is confirmed, each item line's net unit price is
--  recorded for that supplier (source 'po') unless the current price is the same.
--  Confirmed POs already in the database are back-loaded the same way.
-- ============================================================================

-- @chunk
alter table public.product_supplier_prices
  add column if not exists valid_from date,
  add column if not exists valid_to date,
  add column if not exists source text not null default 'manual',
  add column if not exists purchase_order_id uuid references public.purchase_orders(id) on delete set null,
  add column if not exists invoice_id uuid references public.invoices(id) on delete set null,
  add column if not exists email_id uuid references public.email_messages(id) on delete set null,
  add column if not exists quote_ref text,
  add column if not exists updated_at timestamptz default now();

do $$ begin
  alter table public.product_supplier_prices add constraint psp_source_chk
    check (source in ('manual','quote','po','invoice','email','import'));
exception when duplicate_object then null; end $$;

update public.product_supplier_prices
   set valid_from = coalesce(price_date, created_at::date, current_date)
 where valid_from is null;
alter table public.product_supplier_prices alter column valid_from set not null;

create index if not exists idx_psp_po on public.product_supplier_prices(purchase_order_id);

-- The group a price belongs to: same item, supplier, currency, basis and unit.
create or replace function public.psp_group_key(p public.product_supplier_prices)
returns text language sql immutable as $$
  select p.company_id::text || '|' || p.product_id::text || '|' ||
         coalesce(p.partner_id::text, 'n:' || lower(btrim(coalesce(p.supplier_name, '')))) || '|' ||
         upper(coalesce(p.currency_code, '')) || '|' ||
         lower(coalesce(nullif(btrim(p.price_basis), ''), 'each')) || '|' ||
         lower(coalesce(nullif(btrim(p.uom), ''), ''))
$$;

create index if not exists idx_psp_open on public.product_supplier_prices(product_id) where valid_to is null;

-- Close older duplicates that already exist: in each group only the latest stays open.
with r as (
  select id, valid_from,
         lead(valid_from) over (partition by public.psp_group_key(p) order by valid_from, created_at, id) nxt
    from public.product_supplier_prices p
)
update public.product_supplier_prices p
   set valid_to = greatest(r.nxt, p.valid_from)
  from r
 where r.id = p.id and r.nxt is not null and p.valid_to is null;

-- @chunk
create or replace function public.psp_before()
returns trigger language plpgsql as $$
begin
  new.valid_from := coalesce(new.valid_from, new.price_date, current_date);
  if new.price_date is null or tg_op = 'INSERT' then new.price_date := coalesce(new.price_date, new.valid_from); end if;
  if new.valid_to is not null and new.valid_to < new.valid_from then
    raise exception 'Valid to (%) is before valid from (%)', new.valid_to, new.valid_from;
  end if;
  new.currency_code := upper(nullif(btrim(new.currency_code), ''));
  if new.currency_code is null then
    select c.currency_code into new.currency_code from public.companies c where c.id = new.company_id;
  end if;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_psp_before on public.product_supplier_prices;
create trigger trg_psp_before before insert or update on public.product_supplier_prices
  for each row execute function public.psp_before();

-- A new open price closes the open price of its group that started earlier.
-- A back-dated price (an open one already started later) is closed by it instead.
create or replace function public.psp_after_insert()
returns trigger language plpgsql security definer set search_path = public as $$
declare k text := public.psp_group_key(new); later date;
begin
  if new.valid_to is not null then return null; end if;
  select min(p.valid_from) into later from public.product_supplier_prices p
   where p.product_id = new.product_id and p.id <> new.id and p.valid_from > new.valid_from
     and public.psp_group_key(p) = k;
  if later is not null then
    update public.product_supplier_prices set valid_to = later where id = new.id;
    -- an earlier price that ran past this one now ends where this one starts
    update public.product_supplier_prices p set valid_to = new.valid_from
     where p.product_id = new.product_id and p.id <> new.id and p.valid_from < new.valid_from
       and p.valid_to > new.valid_from and public.psp_group_key(p) = k;
    return null;
  end if;
  update public.product_supplier_prices p set valid_to = new.valid_from
   where p.product_id = new.product_id and p.id <> new.id and p.valid_to is null
     and p.valid_from <= new.valid_from and public.psp_group_key(p) = k;
  return null;
end $$;

drop trigger if exists trg_psp_after_insert on public.product_supplier_prices;
create trigger trg_psp_after_insert after insert on public.product_supplier_prices
  for each row execute function public.psp_after_insert();

-- @chunk
-- Record a confirmed PO's item prices as supplier prices (net of line discount,
-- per line unit). Skips a line when that supplier's price on that date is the same.
create or replace function public.psp_record_po(p_po uuid)
returns int language plpgsql security definer set search_path = public as $$
declare o record; l record; n int := 0; cur numeric; net numeric; b text; u text; sname text;
begin
  select * into o from public.purchase_orders where id = p_po;
  if o.id is null or o.partner_id is null then return 0; end if;
  select name into sname from public.partners where id = o.partner_id;
  -- one price per item and unit; an item priced differently on several lines of the
  -- same order (glass panes or sheets of different sizes) has no single unit price: skipped
  for l in
    select pl.product_id, nullif(btrim(pl.uom), '') uom,
           min(round(pl.unit_price * (1 - coalesce(pl.discount, 0)), 4)) net
      from public.purchase_order_lines pl
      join public.products pr on pr.id = pl.product_id
     where pl.order_id = p_po and pl.product_id is not null
       and coalesce(pl.line_type, 'item') = 'item' and coalesce(pl.unit_price, 0) > 0
       and lower(coalesce(pl.uom, '')) not in ('lot', 'lump', 'ls')
       and coalesce(pr.default_code, '') not ilike 'GPR-ADJ-%'
     group by 1, 2
    having count(distinct round(pl.unit_price * (1 - coalesce(pl.discount, 0)), 4)) = 1
  loop
    net := l.net;
    u := l.uom;
    b := 'each';
    -- the price in force for this supplier on the order date
    select p.price into cur from public.product_supplier_prices p
     where p.product_id = l.product_id and p.partner_id = o.partner_id
       and upper(coalesce(p.currency_code, '')) = upper(coalesce(o.currency_code, ''))
       and lower(coalesce(nullif(btrim(p.price_basis), ''), 'each')) = b
       and lower(coalesce(nullif(btrim(p.uom), ''), '')) = lower(coalesce(u, ''))
       and p.valid_from <= coalesce(o.date_order, current_date)
       and (p.valid_to is null or p.valid_to > coalesce(o.date_order, current_date))
     order by p.valid_from desc limit 1;
    if cur is not null and round(cur, 4) = net then
      update public.product_supplier_prices p set purchase_order_id = coalesce(p.purchase_order_id, p_po)
       where p.product_id = l.product_id and p.partner_id = o.partner_id and round(p.price, 4) = net
         and p.valid_from <= coalesce(o.date_order, current_date)
         and (p.valid_to is null or p.valid_to > coalesce(o.date_order, current_date))
         and p.purchase_order_id is null;
      continue;
    end if;
    -- this supplier's price is kept in another unit (per m while the order is per bar):
    -- no conversion is guessed, the order is not added as a second price list
    if exists (select 1 from public.product_supplier_prices p
                where p.product_id = l.product_id and p.partner_id = o.partner_id and p.valid_to is null
                  and upper(coalesce(p.currency_code, '')) = upper(coalesce(o.currency_code, ''))
                  and lower(coalesce(nullif(btrim(p.uom), ''), '')) <> lower(coalesce(u, ''))
                  and coalesce(nullif(btrim(p.uom), ''), '') <> '' and u is not null)
       and not exists (select 1 from public.product_supplier_prices p
                where p.product_id = l.product_id and p.partner_id = o.partner_id
                  and lower(coalesce(p.uom, '')) = lower(coalesce(u, ''))) then
      continue;
    end if;
    -- the same price captured from the same proforma on another date: link it, add nothing
    if cur is null and exists (select 1 from public.product_supplier_prices p
                where p.product_id = l.product_id and p.partner_id = o.partner_id and round(p.price, 4) = net
                  and upper(coalesce(p.currency_code, '')) = upper(coalesce(o.currency_code, ''))
                  and lower(coalesce(p.uom, '')) = lower(coalesce(u, ''))) then
      update public.product_supplier_prices p set purchase_order_id = coalesce(p.purchase_order_id, p_po)
       where p.product_id = l.product_id and p.partner_id = o.partner_id and round(p.price, 4) = net
         and lower(coalesce(p.uom, '')) = lower(coalesce(u, '')) and p.purchase_order_id is null;
      continue;
    end if;
    if exists (select 1 from public.product_supplier_prices p
                where p.purchase_order_id = p_po and p.product_id = l.product_id and round(p.price, 4) = net
                  and lower(coalesce(p.uom, '')) = lower(coalesce(u, ''))) then
      continue;
    end if;
    insert into public.product_supplier_prices
      (company_id, product_id, partner_id, supplier_name, price, currency_code, price_basis, uom,
       valid_from, price_date, source, purchase_order_id, quote_ref)
    values
      (o.company_id, l.product_id, o.partner_id, sname, net, o.currency_code, b, u,
       coalesce(o.date_order, current_date), coalesce(o.date_order, current_date), 'po', p_po,
       nullif(btrim(coalesce(o.note, '')), ''));
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.tg_po_record_prices()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.state = 'purchase' and (tg_op = 'INSERT' or old.state is distinct from 'purchase') then
    perform public.psp_record_po(new.id);
  end if;
  return null;
end $$;

drop trigger if exists trg_po_record_prices on public.purchase_orders;
create trigger trg_po_record_prices after insert or update of state on public.purchase_orders
  for each row execute function public.tg_po_record_prices();

revoke all on function public.psp_record_po(uuid) from public, anon;
grant execute on function public.psp_record_po(uuid) to authenticated;

-- @chunk
-- Back-load the confirmed POs already in Orbit, oldest first.
do $$ declare r record; t int := 0; begin
  for r in select id from public.purchase_orders where state = 'purchase' order by date_order nulls first, created_at loop
    t := t + public.psp_record_po(r.id);
  end loop;
  raise notice 'po prices recorded: %', t;
end $$;

select 'supplier price history ready' as done;

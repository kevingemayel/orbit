-- ============================================================================
--  316  Supplier prices: country of origin and price terms
--
--  The same item can come from several countries, and one supplier can quote it
--  at the factory door and again with freight. Both facts now sit on the price:
--    origin_country   where the goods come from (filled from the supplier's
--                     country when left empty)
--    price_term       what the price includes, e.g. EXW, FOB, CIF, Delivered
--  A price with other terms no longer closes the previous one: the terms are
--  part of the group a price belongs to. Prices without terms group as before.
--
--  Safe to run again.
-- ============================================================================
alter table public.product_supplier_prices
  add column if not exists origin_country text,
  add column if not exists price_term text;

create or replace function public.psp_group_key(p public.product_supplier_prices)
returns text language sql immutable as $$
  select p.company_id::text || '|' || p.product_id::text || '|' ||
         coalesce(p.partner_id::text, 'n:' || lower(btrim(coalesce(p.supplier_name, '')))) || '|' ||
         upper(coalesce(p.currency_code, '')) || '|' ||
         lower(coalesce(nullif(btrim(p.price_basis), ''), 'each')) || '|' ||
         lower(coalesce(nullif(btrim(p.uom), ''), '')) || '|' ||
         lower(btrim(coalesce(p.price_term, '')))
$$;

create or replace function public.psp_origin()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  new.origin_country := nullif(btrim(new.origin_country), '');
  new.price_term := nullif(btrim(new.price_term), '');
  if tg_op = 'INSERT' and new.origin_country is null and new.partner_id is not null then
    select nullif(btrim(p.country), '') into new.origin_country from public.partners p where p.id = new.partner_id;
  end if;
  return new;
end $$;

drop trigger if exists trg_psp_origin on public.product_supplier_prices;
create trigger trg_psp_origin before insert or update of origin_country, price_term
  on public.product_supplier_prices for each row execute function public.psp_origin();

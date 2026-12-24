-- 314: a cost by size for a priced item.
--
-- A small piece costs more per m2 than a large one, because the same corners, handles and
-- cuts are shared by less area. An item may carry, beside its normal cost, a cost for pieces
-- under small_under m2 and one for pieces of large_from m2 and more. Each half is optional.
-- The sale price of a size is its cost with the markup of the normal price, so it is not kept.
-- The columns sit in priced_item_rates and are closed to the same people as the other rates.
--
-- Safe to run again.
alter table public.priced_item_rates
  add column if not exists small_under numeric(18,4),
  add column if not exists small_cost  numeric(18,4),
  add column if not exists large_from  numeric(18,4),
  add column if not exists large_cost  numeric(18,4);

alter table public.priced_item_rates drop constraint if exists priced_item_rates_sizes;
alter table public.priced_item_rates add constraint priced_item_rates_sizes check (
  (small_under is null) = (small_cost is null) and (large_from is null) = (large_cost is null)
  and coalesce(small_under, 1) > 0 and coalesce(large_from, 1) > 0
  and coalesce(small_cost, 0) >= 0 and coalesce(large_cost, 0) >= 0
  and (small_under is null or large_from is null or large_from >= small_under));

-- A price changed from the product itself (a list edit, an import) keeps the sizes and moves
-- their costs in step with the normal cost.
create or replace function public.trg_priced_item_move()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare o public.priced_item_rates; c numeric; s numeric; k numeric;
begin
  if new.item_type is distinct from 'priced' then return new; end if;
  if (coalesce(new.list_price, 0) <> 0 or coalesce(new.cost_price, 0) <> 0)
     and new.company_id not in (select public.my_cost_closed_ids() where auth.uid() is not null) then
    select * into o from public.priced_item_rates where product_id = new.id order by valid_from desc limit 1;
    c := coalesce(nullif(new.cost_price, 0), o.cost_rate, 0);
    s := coalesce(nullif(new.list_price, 0), o.sale_rate, 0);
    k := case when coalesce(o.cost_rate, 0) > 0 then c / o.cost_rate else 1 end;
    if o.id is null or c is distinct from o.cost_rate or s is distinct from o.sale_rate then
      insert into public.priced_item_rates (product_id, company_id, valid_from, cost_rate, sale_rate, low, high, bids, last_used, to_check, small_under, small_cost, large_from, large_cost)
      values (new.id, new.company_id, current_date, c, s, o.low, o.high, o.bids, o.last_used, coalesce(o.to_check, false), o.small_under, round(o.small_cost * k, 4), o.large_from, round(o.large_cost * k, 4))
      on conflict (product_id, valid_from) do update set cost_rate = excluded.cost_rate, sale_rate = excluded.sale_rate, small_cost = excluded.small_cost, large_cost = excluded.large_cost, updated_at = now();
    end if;
  end if;
  new.list_price := 0; new.cost_price := 0; new.cost_rate := null; new.cost_basis := null;
  return new;
end $$;
revoke all on function public.trg_priced_item_move() from public, anon, authenticated;

notify pgrst, 'reload schema';

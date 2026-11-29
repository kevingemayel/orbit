-- 246: the Galvetti storefront talks to Orbit.
--
-- The catalogue already lives in products (245). This adds the two things a real
-- shop needs on top of reading it: a way for a visitor to PLACE an order (cash on
-- delivery, no card), and a way to TRACK one as it is made. Both are anon-callable
-- SECURITY DEFINER functions, exactly like public_catalogue and site_form_submit:
-- the browser never holds a key that can touch the database directly, the function
-- resolves the shop by host and only ever touches that one company.
--
-- It also structures the 8 real pieces: their sizes and finishes already existed as
-- text inside products.custom; here they become real product_sizes / product_finishes
-- rows (price left at 0 - no invented prices; set them on the product screen and the
-- shop shows them) and the pieces are published to the website. Additive, idempotent.

-- @chunk
-- 1) a sale order can carry where it is in production, and an unguessable token a
--    customer uses to follow it without logging in.
alter table public.sale_orders add column if not exists production_stage text;
alter table public.sale_orders add column if not exists track_token      text;
alter table public.sale_orders add column if not exists stage_history     jsonb not null default '[]'::jsonb;
create unique index if not exists sale_orders_track_token on public.sale_orders(track_token) where track_token is not null;

-- @chunk
-- 2) structure the real catalogue and publish it. Galvetti only; by company, idempotent.
do $g$
declare v_co uuid;
begin
  select id into v_co from public.companies where name='Galvetti' limit 1;
  if v_co is null then raise notice 'no Galvetti company; skipping'; return; end if;

  -- drop the leftover verification product so it never reaches the shop
  begin
    delete from public.products where company_id=v_co and default_code='ZZ-T';
  exception when others then
    update public.products set status='draft', pub_website=false, is_active=false
      where company_id=v_co and default_code='ZZ-T';
  end;

  -- sizes: one row per entry in custom.sizes_mm, carrying the piece's depth/height
  insert into public.product_sizes (company_id, product_id, name, width_mm, depth_mm, height_mm, price, sort)
  select p.company_id, p.id, s.val,
         nullif(regexp_replace(s.val, '\D', '', 'g'), '')::int,
         nullif(p.custom->>'depth_mm', '')::int,
         nullif(p.custom->>'height_mm', '')::int,
         0, (s.ord * 10)::int
    from public.products p
    cross join lateral jsonb_array_elements_text(p.custom->'sizes_mm') with ordinality as s(val, ord)
   where p.company_id = v_co
     and jsonb_typeof(p.custom->'sizes_mm') = 'array'
     and not exists (select 1 from public.product_sizes z where z.product_id = p.id);

  -- finishes: one row per entry in custom.finishes
  insert into public.product_finishes (company_id, product_id, name, price_delta, sort)
  select p.company_id, p.id, f.val, 0, (f.ord * 10)::int
    from public.products p
    cross join lateral jsonb_array_elements_text(p.custom->'finishes') with ordinality as f(val, ord)
   where p.company_id = v_co
     and jsonb_typeof(p.custom->'finishes') = 'array'
     and not exists (select 1 from public.product_finishes z where z.product_id = p.id);

  -- a one-line storefront description from the piece's own tagline, where empty
  update public.products p set short_desc = p.custom->>'tagline'
   where p.company_id = v_co and coalesce(p.short_desc,'') = '' and coalesce(p.custom->>'tagline','') <> '';

  -- lead time in days from the "1 week" / "3 weeks" text, where not already set
  update public.products p
     set lead_time_days = case
            when lower(coalesce(p.custom->>'lead','')) like '%week%'
            then nullif(regexp_replace(p.custom->>'lead', '\D', '', 'g'), '')::int * 7
            else p.lead_time_days end
   where p.company_id = v_co and p.lead_time_days is null;

  -- publish the real pieces to the website
  update public.products
     set status='published', pub_website=true
   where company_id=v_co and default_code like 'GV-%' and status is distinct from 'published';
end $g$;

-- @chunk
-- 3) place an order. Anon-callable; resolves the shop by host like public_catalogue.
--    Cash on delivery: it books a draft sale order and its lines, finds or creates
--    the customer, stamps stage 'Ordered' and returns the order number + a track token.
create or replace function public.galvetti_place_order(p_host text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare
  v_site public.sites; v_host text; v_sub text;
  v_co uuid; v_org uuid; v_cur text;
  v_cust jsonb; v_items jsonb; v_it jsonb;
  v_name text; v_email text; v_phone text; v_addr text; v_city text; v_notes text;
  v_partner uuid; v_order uuid; v_number text; v_token text;
  v_total numeric := 0; v_qty int; v_unit numeric; v_seq int := 0;
  v_prod public.products%rowtype; v_size public.product_sizes%rowtype; v_fin public.product_finishes%rowtype;
  v_linename text; v_notetext text; v_tries int := 0;
begin
  v_host := lower(coalesce(p_host, ''));
  select s.* into v_site from public.sites s
    join public.site_hostnames h on h.site_id = s.id
    where lower(h.hostname) = v_host and h.status = 'active' limit 1;
  if v_site.id is null and v_host like '%.sites.spacework.ai' then
    v_sub := split_part(v_host, '.', 1);
    select s.* into v_site from public.sites s where s.slug = v_sub limit 1;
  end if;
  if v_site.id is null then
    v_sub := lower(btrim(coalesce(p_payload->>'slug', '')));
    if v_sub <> '' then select s.* into v_site from public.sites s where s.slug = v_sub limit 1; end if;
  end if;
  if v_site.id is null or not coalesce(v_site.is_published, false) or not coalesce(v_site.is_active, true) then
    return jsonb_build_object('ok', false, 'error', 'This store is not available right now.');
  end if;
  v_co := v_site.company_id;
  select org_id, currency_code into v_org, v_cur from public.companies where id = v_co;

  v_cust  := coalesce(p_payload->'customer', '{}'::jsonb);
  v_items := coalesce(p_payload->'items', '[]'::jsonb);
  v_name  := btrim(coalesce(v_cust->>'name', ''));
  v_email := lower(btrim(coalesce(v_cust->>'email', '')));
  v_phone := btrim(coalesce(v_cust->>'phone', ''));
  v_addr  := btrim(coalesce(v_cust->>'address', ''));
  v_city  := btrim(coalesce(v_cust->>'city', ''));
  v_notes := btrim(coalesce(v_cust->>'notes', ''));

  if v_name = '' or (v_email = '' and v_phone = '') then
    return jsonb_build_object('ok', false, 'error', 'Please give your name and a phone or email.');
  end if;
  if jsonb_array_length(v_items) = 0 then
    return jsonb_build_object('ok', false, 'error', 'Your order is empty.');
  end if;

  if v_email <> '' then
    select id into v_partner from public.partners where company_id = v_co and lower(coalesce(email, '')) = v_email limit 1;
  end if;
  if v_partner is null and v_phone <> '' then
    select id into v_partner from public.partners where company_id = v_co and coalesce(phone, '') = v_phone limit 1;
  end if;
  if v_partner is null then
    insert into public.partners(org_id, company_id, name, is_company, is_customer, email, phone)
      values (v_org, v_co, v_name, false, true, nullif(v_email, ''), nullif(v_phone, ''))
      returning id into v_partner;
  end if;

  v_token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');

  loop
    v_tries := v_tries + 1;
    begin
      v_number := public.next_doc_number(v_co, 'sale_order');
      insert into public.sale_orders(company_id, number, partner_id, date_order, state, currency_code,
                                     amount_untaxed, amount_total, note, production_stage, track_token, stage_history)
        values (v_co, v_number, v_partner, current_date, 'draft', v_cur, 0, 0,
                'Online order - CASH ON DELIVERY', 'Ordered', v_token,
                jsonb_build_array(jsonb_build_object('stage', 'Ordered', 'at', now())))
        returning id into v_order;
      exit;
    exception when unique_violation then
      if v_tries >= 4 then raise; end if;
    end;
  end loop;

  for v_it in select * from jsonb_array_elements(v_items) loop
    select p.* into v_prod from public.products p
      where p.company_id = v_co and p.default_code = (v_it->>'code')
        and p.status = 'published' and p.pub_website = true and p.is_active = true limit 1;
    if v_prod.id is null then continue; end if;
    v_size := null; v_fin := null;
    if coalesce(v_it->>'size', '') <> '' then
      select * into v_size from public.product_sizes where product_id = v_prod.id and name = (v_it->>'size') limit 1;
    end if;
    if coalesce(v_it->>'finish', '') <> '' then
      select * into v_fin from public.product_finishes where product_id = v_prod.id and name = (v_it->>'finish') limit 1;
    end if;
    v_qty  := greatest(1, least(99, coalesce(nullif(v_it->>'qty', '')::int, 1)));
    v_unit := coalesce(v_size.price, v_prod.list_price, 0) + coalesce(v_fin.price_delta, 0);
    v_seq  := v_seq + 10;
    v_linename := v_prod.name || coalesce(' - ' || nullif(v_it->>'size', ''), '') || coalesce(', ' || nullif(v_it->>'finish', ''), '');
    insert into public.sale_order_lines(company_id, order_id, sequence, product_id, name, uom, size,
                                        quantity, unit_price, discount, tax_id, price_subtotal, line_type)
      values (v_co, v_order, v_seq, v_prod.id, v_linename, v_prod.uom, nullif(v_it->>'size', ''),
              v_qty, v_unit, 0, v_prod.sale_tax_id, v_qty * v_unit, 'item');
    v_total := v_total + v_qty * v_unit;
  end loop;

  v_notetext := 'Online order - CASH ON DELIVERY'
    || E'\nDeliver to: ' || v_name
    || case when v_phone <> '' then '   tel ' || v_phone else '' end
    || case when v_email <> '' then '   ' || v_email else '' end
    || case when v_addr  <> '' then E'\nAddress: ' || v_addr else '' end
    || case when v_city  <> '' then (case when v_addr <> '' then ', ' else E'\nCity: ' end) || v_city else '' end
    || case when v_notes <> '' then E'\nNotes: ' || v_notes else '' end;
  update public.sale_orders set amount_untaxed = v_total, amount_total = v_total, note = v_notetext where id = v_order;

  return jsonb_build_object('ok', true, 'number', v_number, 'track_token', v_token);
end $fn$;

-- @chunk
-- 4) follow an order by its token. Returns the stage and a short item summary only;
--    never another customer's order, never an internal or financial detail beyond the total.
create or replace function public.public_order_track(p_token text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare v_o public.sale_orders; v_items jsonb; v_first text;
begin
  if coalesce(p_token, '') = '' then return jsonb_build_object('ok', false); end if;
  select * into v_o from public.sale_orders where track_token = p_token limit 1;
  if v_o.id is null then return jsonb_build_object('ok', false); end if;
  select coalesce(jsonb_agg(jsonb_build_object('name', l.name, 'qty', l.quantity) order by l.sequence), '[]'::jsonb)
    into v_items from public.sale_order_lines l where l.order_id = v_o.id;
  select split_part(coalesce(p.name, ''), ' ', 1) into v_first from public.partners p where p.id = v_o.partner_id;
  return jsonb_build_object(
    'ok', true,
    'number', v_o.number,
    'placed_at', v_o.date_order,
    'stage', v_o.production_stage,
    'stages', jsonb_build_array('Ordered', 'Cut', 'Welded', 'Coated', 'Top fitted', 'Checked', 'Delivered'),
    'history', coalesce(v_o.stage_history, '[]'::jsonb),
    'items', v_items,
    'total', v_o.amount_total,
    'currency', v_o.currency_code,
    'name', v_first
  );
end $fn$;

-- @chunk
-- 5) let the anonymous storefront call exactly these two, and nothing else.
revoke all on function public.galvetti_place_order(text, jsonb) from public;
revoke all on function public.public_order_track(text) from public;
grant execute on function public.galvetti_place_order(text, jsonb) to anon, authenticated;
grant execute on function public.public_order_track(text) to anon, authenticated;

select 'galvetti storefront backend ready' as done;

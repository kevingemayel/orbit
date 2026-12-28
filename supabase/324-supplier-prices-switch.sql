-- 324: a money switch for supplier prices.
-- A person can work in Purchase (take-offs, requests for quotation, what was ordered and
-- when it arrives) without seeing what anything costs. see_supplier_prices = false on a
-- role closes supplier prices. Null, the default, leaves the role as it was, so nobody
-- loses anything until somebody sets it.
--
-- What the database holds back from a closed role: purchase orders and their lines,
-- quotes on RFQs, supplier price lists, supplier bills and payments, bank transfers,
-- subcontracts, freight quotes, stock values, the paperwork filed on those records, and
-- the emails linked to them. Orders stay readable without a single amount through the two
-- *_open views below.
-- NOT held back here: products.cost_price and the landed cost columns of shipments. They
-- sit on rows everybody needs, so js/app.js takes them out before a screen is drawn.
alter table public.roles add column if not exists see_supplier_prices boolean;

create or replace function public.can_see(cid uuid, p_what text)
returns boolean language plpgsql stable security definer set search_path to 'public' as $$
declare r public.roles;
begin
  if public.is_platform_admin() then return true; end if;
  select * into r from public.my_role_in(cid);
  if r.slug is null then return false; end if;
  if r.full_access then return true; end if;
  return case p_what
    when 'costs' then coalesce(r.see_costs, r.can_see_money, true)
    when 'salaries' then coalesce(r.see_salaries, r.can_see_money, true)
    when 'bank' then coalesce(r.see_bank, r.can_see_money, true)
    when 'supplier_prices' then coalesce(r.see_supplier_prices, true)
    else false end;
end $$;

-- the companies where the signed-in person may not see supplier prices
create or replace function public.my_price_closed_ids()
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select x.id from public.my_company_ids() as x(id)
   where auth.uid() is not null and not public.can_see(x.id, 'supplier_prices')
$$;
revoke all on function public.my_price_closed_ids() from public, anon;
grant execute on function public.my_price_closed_ids() to authenticated;

-- nobody hands out what their own role does not have
create or replace function public.guard_role_grants()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare me public.roles; v_org uuid; k text; v jsonb;
begin
  if auth.uid() is null or public.is_platform_writer() then return coalesce(new, old); end if;
  v_org := coalesce(new.org_id, old.org_id);
  select * into me from public.member_role_row(v_org, auth.uid());
  if me.slug is null then raise exception 'You do not hold a role in this organisation.'; end if;
  if me.full_access then return coalesce(new, old); end if;
  if tg_op in ('UPDATE','DELETE') then
    if old.protected then raise exception 'This role is locked so no one can weaken it.'; end if;
    if old.rank >= coalesce(me.rank, 0) then raise exception 'You can only change roles ranked below your own.'; end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if new.full_access then raise exception 'Only an owner can give a role full access.'; end if;
  if new.rank >= coalesce(me.rank, 0) then raise exception 'A role you create or change must rank below your own.'; end if;
  if coalesce(new.can_manage_roles, false) and not coalesce(me.can_manage_roles, false) then
    raise exception 'You cannot let a role manage roles, because your own role cannot.'; end if;
  if coalesce(new.see_costs, false) and not coalesce(me.see_costs, me.can_see_money, true) then
    raise exception 'You cannot let a role see costs and margins, because your own role does not.'; end if;
  if coalesce(new.see_salaries, false) and not coalesce(me.see_salaries, me.can_see_money, true) then
    raise exception 'You cannot let a role see salaries, because your own role does not.'; end if;
  if coalesce(new.see_bank, false) and not coalesce(me.see_bank, me.can_see_money, true) then
    raise exception 'You cannot let a role see bank and cash, because your own role does not.'; end if;
  if coalesce(new.see_supplier_prices, true) and not coalesce(me.see_supplier_prices, true) then
    raise exception 'You cannot let a role see supplier prices, because your own role does not.'; end if;
  for k, v in select key, value from jsonb_each(coalesce(new.permissions, '{}'::jsonb)) loop
    if k <> '*' and public._lvl_rank(public._lvl_of(v)) > public._lvl_rank(public.perm_level(me.permissions, k)) then
      raise exception 'You cannot give a role more access to % than your own role has.', k;
    end if;
  end loop;
  return new;
end $$;
-- @chunk
-- ---------------------------------------------------------------- records that are prices
do $$
declare t text;
begin
  foreach t in array array['purchase_orders','purchase_order_lines','rfq_bids','product_supplier_prices',
                           'subcontracts','subcontract_certificates','bank_transfers','shipment_freight_quotes','statements_received'] loop
    execute format('drop policy if exists rg_price on public.%I', t);
    execute format('create policy rg_price on public.%I as restrictive for all to authenticated using (not (company_id in (select public.my_price_closed_ids()))) with check (not (company_id in (select public.my_price_closed_ids())))', t);
  end loop;
end $$;

-- supplier bills and what is paid to suppliers; customer documents stay with the Sales and Accounting gates
drop policy if exists rg_price on public.invoices;
create policy rg_price on public.invoices as restrictive for all to authenticated
  using (move_type not like 'in\_%' or not (company_id in (select public.my_price_closed_ids())))
  with check (move_type not like 'in\_%' or not (company_id in (select public.my_price_closed_ids())));
drop policy if exists rg_price on public.payments;
create policy rg_price on public.payments as restrictive for all to authenticated
  using (payment_type is distinct from 'outbound' or not (company_id in (select public.my_price_closed_ids())))
  with check (payment_type is distinct from 'outbound' or not (company_id in (select public.my_price_closed_ids())));
create or replace function public.invoice_line_apps_ok(p_invoice uuid, p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select public.can_view_app(p_company,
    case when i.move_type like 'in\_%' then '{accounting,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[]
         when i.move_type like 'out\_%' then '{accounting,sales,counter,plot,events,appoint,service,projects,site,insights}'::text[]
         else '{accounting,sales,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[] end)
    and (i.move_type not like 'in\_%' or public.can_see(p_company, 'supplier_prices'))
  from public.invoices i where i.id = p_invoice
$$;

-- reading only: finishing a work order still books its stock value
drop policy if exists rg_price on public.stock_valuation_layers;
create policy rg_price on public.stock_valuation_layers as restrictive for select to authenticated
  using (not (company_id in (select public.my_price_closed_ids())));

-- earlier versions of a document keep its amounts
drop policy if exists rg_price on public.document_revisions;
create policy rg_price on public.document_revisions as restrictive for select to authenticated
  using (doc_type = 'sale_order' or not (company_id in (select public.my_price_closed_ids())));
-- @chunk
-- ---------------------------------------------------------------- quotes survive an edit by somebody who cannot see them
-- Saving an RFQ writes its lines again, and a quote goes with its line. Somebody who
-- cannot see the quotes would wipe them without knowing.
create or replace function public.rfq_has_quotes(p_rfq uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.rfq_bids b where b.rfq_id = p_rfq and b.company_id in (select public.my_company_ids()))
$$;
revoke all on function public.rfq_has_quotes(uuid) from public, anon;
grant execute on function public.rfq_has_quotes(uuid) to authenticated;
drop policy if exists rg_price_d on public.rfq_lines;
create policy rg_price_d on public.rfq_lines as restrictive for delete to authenticated
  using (not (company_id in (select public.my_price_closed_ids())) or not public.rfq_has_quotes(rfq_id));
drop policy if exists rg_price_d on public.rfqs;
create policy rg_price_d on public.rfqs as restrictive for delete to authenticated
  using (not (company_id in (select public.my_price_closed_ids())) or not public.rfq_has_quotes(id));

-- ---------------------------------------------------------------- orders without amounts
-- These views run with their owner's rights on purpose: the tables are closed to the
-- people who need them. So they carry the same company and app gate as the tables, list
-- their columns one by one, and are read only. The order's note is left out because
-- people type amounts in it.
create or replace view public.purchase_orders_open with (security_barrier = true) as
  select o.id, o.company_id, o.number, o.partner_id, o.date_order, o.date_planned, o.state, o.project_id,
         o.incoterm, o.source_req_id, o.source_rfq_id, o.created_at, o.updated_at
    from public.purchase_orders o
   where o.company_id in (select public.my_view_company_ids('{purchase,projects,site,manufacturing,inventory,events}'::text[]));
create or replace view public.purchase_order_lines_open with (security_barrier = true) as
  select l.id, l.company_id, l.order_id, l.product_id, l.name, l.quantity, l.qty_received, l.uom, l.size, l.width, l.height,
         l.destination, l.line_type, l.sequence, l.shipment_id
    from public.purchase_order_lines l
   where l.company_id in (select public.my_view_company_ids('{purchase,projects,site,manufacturing,inventory,events}'::text[]));
revoke all on public.purchase_orders_open, public.purchase_order_lines_open from public, anon, authenticated;
grant select on public.purchase_orders_open, public.purchase_order_lines_open to authenticated;
-- @chunk
-- ---------------------------------------------------------------- paperwork and emails
create or replace function public.media_price_closed(p_entity text, p_id uuid, p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select case
    when p_entity in ('purchase_order','rfq','shipment','stock_picking','subcontract','transfer','payment','journal_entry')
      then p_company is not null and not public.can_see(p_company, 'supplier_prices')
    when p_entity = 'invoice'
      then p_company is not null and not public.can_see(p_company, 'supplier_prices')
           and not exists (select 1 from public.invoices i where i.id = p_id and i.move_type like 'out\_%')
    else false end
$$;
revoke all on function public.media_price_closed(text, uuid, uuid) from public, anon;
grant execute on function public.media_price_closed(text, uuid, uuid) to authenticated;
-- A file is seen by whoever may open the record it is filed on. Applicants' CVs, employee
-- papers, leads, tenders and journal entries were readable by every member of the company:
-- the record was closed to them, the file on it was not.
create or replace function public.media_app_ok(p_entity text, p_id uuid, p_company uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select case p_entity
    when 'applicant' then public.can_view_app(p_company, '{recruitment,employees}'::text[])
    when 'employee' then public.can_view_app(p_company, '{employees}'::text[])
         or exists (select 1 from public.hr_employees e where e.id = p_id and e.user_id = auth.uid())
    when 'lead' then public.can_view_app(p_company, '{crm,sales}'::text[])
         or exists (select 1 from public.client_shares s where s.entity_id = p_id and s.user_id = auth.uid())
    when 'tender' then public.can_view_app(p_company, '{estimation,crm,sales}'::text[])
         or exists (select 1 from public.client_shares s where s.entity_id = p_id and s.user_id = auth.uid())
    when 'journal_entry' then public.can_view_app(p_company, '{accounting}'::text[])
    else true end
$$;
revoke all on function public.media_app_ok(text, uuid, uuid) from public, anon;
grant execute on function public.media_app_ok(text, uuid, uuid) to authenticated;
drop policy if exists media_app_private on public.media;
create policy media_app_private on public.media as restrictive for select to authenticated
  using (entity is null or entity not in ('applicant','employee','lead','tender','journal_entry') or public.media_app_ok(entity, entity_id, company_id));

drop policy if exists media_price_private on public.media;
create policy media_price_private on public.media as restrictive for select to authenticated
  using (not coalesce(public.media_price_closed(entity, entity_id, company_id), false));

create or replace function public.media_visible(p_path text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.media m
                  where m.path = p_path
                    and m.company_id is not null
                    and m.company_id in (select public.my_company_ids())
                    and (m.entity is distinct from 'ask' or public.ask_can_see(m.entity_id))
                    and (m.entity is distinct from 'email' or public.email_visible(m.entity_id))
                    and not public.media_cost_closed(m.entity, m.entity_id, m.company_id)
                    and not coalesce(public.media_price_closed(m.entity, m.entity_id, m.company_id), false)
                    and public.media_app_ok(m.entity, m.entity_id, m.company_id)
                    and not (m.entity = 'article' and m.entity_id is not null and m.entity_id in (select public.my_hidden_article_ids()))
                    and not coalesce(public.media_client_hidden(m.entity, m.entity_id), false));
$$;

-- An email reaches somebody without the Mail app through the record it is linked to. With
-- supplier prices closed, an email that carries a supplier's figures does not: one linked
-- to an order, a shipment, a transfer, a payment or a supplier bill, one that is itself a
-- quotation, order, invoice, payment or statement, and one linked to a supplier, unless it
-- is technical (submittal, NCR, RFI, snag).
create or replace function public.email_has_prices(p_email uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.email_messages e where e.id = p_email
                    and e.kind in ('rfq','quotation','order','invoice','payment','lc','soa'))
      or exists (select 1 from public.email_links l
                  where l.email_id = p_email and l.entity in ('purchase_order','shipment','transfer','payment','statement','invoice'))
      or (exists (select 1 from public.email_links l join public.partners p on p.id = l.entity_id
                   where l.email_id = p_email and l.entity = 'partner' and p.is_vendor and not coalesce(p.is_customer, false))
          and not exists (select 1 from public.email_links l
                           where l.email_id = p_email and l.entity in ('submittal','ncr','rfi','snag')))
$$;
revoke all on function public.email_has_prices(uuid) from public, anon, authenticated;

create or replace function public.email_visible_linked(p_email uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from public.email_messages e
      join public.email_links l on l.email_id = e.id
     where e.id = p_email
       and e.company_id in (select public.my_company_ids())
       and (not e.restricted or public.ask_is_manager(e.company_id))
       and public.can_view_app(e.company_id, public.email_link_modules(l.entity))
       and (public.can_see(e.company_id, 'supplier_prices') or not public.email_has_prices(e.id)))
$$;
notify pgrst, 'reload schema';

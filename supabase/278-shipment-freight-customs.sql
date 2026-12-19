-- 278: Shipments: forwarder, freight quotes, customs declaration, bills linked.
-- A shipment now records who moves it (forwarder, a contact), the customs
-- declaration number and the day customs released it. Freight quotes from several
-- forwarders are kept side by side on the shipment; picking one copies its amount
-- into the landed-cost freight and its forwarder onto the shipment. Vendor bills
-- (freight, customs, clearing, the supplier's own invoice) can be tied to the
-- shipment, so what was billed can be checked against the landed-cost estimate.

-- @chunk
alter table public.shipments add column if not exists forwarder_id uuid references public.partners(id) on delete set null;
alter table public.shipments add column if not exists customs_dec_no text;
alter table public.shipments add column if not exists customs_cleared_on date;
alter table public.invoices add column if not exists shipment_id uuid references public.shipments(id) on delete set null;
create index if not exists invoices_shipment_idx on public.invoices(shipment_id) where shipment_id is not null;

create table if not exists public.shipment_freight_quotes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  shipment_id uuid not null references public.shipments(id) on delete cascade,
  forwarder_id uuid references public.partners(id) on delete set null,
  forwarder_name text,
  quote_ref text,
  quoted_on date,
  valid_until date,
  mode text,
  route text,
  transit_days int,
  amount numeric not null default 0,
  currency_code text,
  notes text,
  selected boolean not null default false,
  email_id uuid references public.email_messages(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists shipment_freight_quotes_shp_idx on public.shipment_freight_quotes(shipment_id);
create unique index if not exists shipment_freight_quotes_one_selected on public.shipment_freight_quotes(shipment_id) where selected;
alter table public.shipment_freight_quotes enable row level security;
drop policy if exists sfq_sel on public.shipment_freight_quotes;
create policy sfq_sel on public.shipment_freight_quotes for select using (company_id in (select public.my_view_company_ids('{purchase,inventory}')));
drop policy if exists sfq_ins on public.shipment_freight_quotes;
create policy sfq_ins on public.shipment_freight_quotes for insert with check (public.can_write_app(company_id, '{purchase,inventory}'));
drop policy if exists sfq_upd on public.shipment_freight_quotes;
create policy sfq_upd on public.shipment_freight_quotes for update using (public.can_write_app(company_id, '{purchase,inventory}')) with check (public.can_write_app(company_id, '{purchase,inventory}'));
drop policy if exists sfq_del on public.shipment_freight_quotes;
create policy sfq_del on public.shipment_freight_quotes for delete using (public.can_write_app(company_id, '{purchase,inventory}'));
grant select, insert, update, delete on public.shipment_freight_quotes to authenticated;
drop trigger if exists trg_audit on public.shipment_freight_quotes;
create trigger trg_audit after insert or update or delete on public.shipment_freight_quotes for each row execute function public.audit_row();

-- a bill tied to a shipment must be in the same company
create or replace function public.invoice_shipment_check()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.shipment_id is not null and not exists (select 1 from public.shipments s where s.id = new.shipment_id and s.company_id = new.company_id) then
    raise exception 'The shipment belongs to another company';
  end if;
  return new;
end $$;
drop trigger if exists invoice_shipment_check on public.invoices;
create trigger invoice_shipment_check before insert or update of shipment_id on public.invoices for each row when (new.shipment_id is not null) execute function public.invoice_shipment_check();

-- @chunk
select count(*) from public.shipment_freight_quotes;

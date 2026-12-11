-- 259: least privilege for sales roles (audit of the ALGECO sales representative, 2026-12-11).
--
-- 1. Supplier bills and supplier payments were readable through the Sales app gate
--    (invoices / invoice_lines / payments rg_sel listed 'sales' for every row). Now:
--    supplier side (in_* invoices, outbound payments) needs a non-Sales app,
--    customer side (out_* invoices, inbound payments) needs a non-Purchase app.
-- 2. Org-level override of sales_representative for Spacework Group (same slug beats the
--    template): no Estimation or Inventory (they opened purchase orders and supplier
--    prices). CRM at Work so the rep sees every lead (Kevin 2026-12-11). Products stay
--    readable (no gate).

-- 1a. invoices
drop policy if exists rg_sel on public.invoices;
create policy rg_sel on public.invoices as restrictive for select to authenticated
using (public.can_view_app(company_id,
  case when move_type like 'in\_%' then '{accounting,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[]
       when move_type like 'out\_%' then '{accounting,sales,counter,plot,events,appoint,service,projects,site,insights}'::text[]
       else '{accounting,sales,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[] end));

-- 1b. invoice_lines follow their invoice (definer helper: no RLS subquery in a policy)
create or replace function public.invoice_line_apps_ok(p_invoice uuid, p_company uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.can_view_app(p_company,
    case when i.move_type like 'in\_%' then '{accounting,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[]
         when i.move_type like 'out\_%' then '{accounting,sales,counter,plot,events,appoint,service,projects,site,insights}'::text[]
         else '{accounting,sales,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[] end)
  from public.invoices i where i.id = p_invoice
$$;
revoke all on function public.invoice_line_apps_ok(uuid, uuid) from public, anon;
grant execute on function public.invoice_line_apps_ok(uuid, uuid) to authenticated;

drop policy if exists rg_sel on public.invoice_lines;
create policy rg_sel on public.invoice_lines as restrictive for select to authenticated
using (coalesce(public.invoice_line_apps_ok(invoice_id, company_id),
  public.can_view_app(company_id, '{accounting,sales,purchase,counter,plot,events,appoint,service,projects,site,insights}'::text[])));

-- 1c. payments
drop policy if exists rg_sel on public.payments;
create policy rg_sel on public.payments as restrictive for select to authenticated
using (public.can_view_app(company_id,
  case when payment_type = 'outbound' then '{accounting,purchase,counter,plot,insights}'::text[]
       when payment_type = 'inbound' then '{accounting,sales,counter,plot,insights}'::text[]
       else '{accounting,sales,purchase,counter,plot,insights}'::text[] end));

-- 2. Spacework Group override of sales_representative
insert into public.roles (org_id, slug, label, description, rank, is_system, protected, full_access,
  can_manage_roles, can_see_money, see_costs, see_salaries, see_bank, approval_limits, permissions, template_group)
select '2ffdf0eb-e29b-48c3-8e72-f56b4620586d', t.slug, t.label,
  'All leads, own quotes, contacts and calendar. No estimation, stock, purchasing or money.',
  t.rank, false, false, false, false, false, false, false, false, '{}'::jsonb,
  t.permissions
    || '{"estimation":{"m":false,"v":false,"lvl":"-"},"inventory":{"m":false,"v":false,"lvl":"-"},"crm":{"m":true,"v":true,"lvl":"W"}}'::jsonb,
  t.template_group
from public.roles t
where t.org_id is null and t.slug = 'sales_representative'
  and not exists (select 1 from public.roles r where r.org_id = '2ffdf0eb-e29b-48c3-8e72-f56b4620586d' and r.slug = 'sales_representative');


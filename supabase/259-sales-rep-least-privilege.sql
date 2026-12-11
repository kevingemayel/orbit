-- 259: least privilege for sales roles (audit of the ALGECO sales representative, 2026-12-11).
--
-- 1. Supplier bills and supplier payments were readable through the Sales app gate
--    (invoices / invoice_lines / payments rg_sel listed 'sales' for every row). Now:
--    supplier side (in_* invoices, outbound payments) needs a non-Sales app,
--    customer side (out_* invoices, inbound payments) needs a non-Purchase app.
-- 2. crm_leads.user_id was never filled by the app, so "Own records only" CRM users saw
--    every lead (user_id is null = visible). New leads now default to their creator.
-- 3. Org-level override of sales_representative for Spacework Group (same slug beats the
--    template): no Estimation, Inventory or Documents, which exposed supplier prices,
--    purchase orders, stock values and project drawings. Products stay readable (no gate).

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

-- 2. leads belong to whoever creates them
create or replace function public.crm_lead_default_owner()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.user_id is null then new.user_id := auth.uid(); end if;
  return new;
end $$;
drop trigger if exists trg_lead_owner on public.crm_leads;
create trigger trg_lead_owner before insert on public.crm_leads
for each row execute function public.crm_lead_default_owner();

-- 3. Spacework Group override of sales_representative
insert into public.roles (org_id, slug, label, description, rank, is_system, protected, full_access,
  can_manage_roles, can_see_money, see_costs, see_salaries, see_bank, approval_limits, permissions, template_group)
select '2ffdf0eb-e29b-48c3-8e72-f56b4620586d', t.slug, t.label,
  'Own leads and quotes, contacts and calendar. No estimation, stock, purchasing, documents or money.',
  t.rank, false, false, false, false, false, false, false, false, '{}'::jsonb,
  t.permissions
    || '{"estimation":{"m":false,"v":false,"lvl":"-"},"inventory":{"m":false,"v":false,"lvl":"-"},"documents":{"m":false,"v":false,"lvl":"-"}}'::jsonb,
  t.template_group
from public.roles t
where t.org_id is null and t.slug = 'sales_representative'
  and not exists (select 1 from public.roles r where r.org_id = '2ffdf0eb-e29b-48c3-8e72-f56b4620586d' and r.slug = 'sales_representative');

-- 4. Lead activities and lead contacts follow the lead's "own records" rule
create or replace function public.crm_lead_is_mine(p_lead uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.crm_leads l where l.id = p_lead and (l.user_id = auth.uid() or l.user_id is null))
$$;
revoke all on function public.crm_lead_is_mine(uuid) from public, anon;
grant execute on function public.crm_lead_is_mine(uuid) to authenticated;

drop policy if exists rg_own_s on public.crm_activities;
create policy rg_own_s on public.crm_activities as restrictive for select to authenticated
using (not public.my_own_only('crm') or lead_id is null or created_by = auth.uid() or public.crm_lead_is_mine(lead_id));
drop policy if exists rg_own_s on public.crm_lead_contacts;
create policy rg_own_s on public.crm_lead_contacts as restrictive for select to authenticated
using (not public.my_own_only('crm') or lead_id is null or public.crm_lead_is_mine(lead_id));

-- 5. Project tasks: CRM alone no longer opens every project task and comment;
--    a CRM-only user sees the tasks they own or are assigned.
drop policy if exists rg_sel on public.project_tasks;
create policy rg_sel on public.project_tasks as restrictive for select to authenticated
using (public.can_view_app(company_id, '{projects,site,service,employees,documents,plot}'::text[])
  or (public.can_view_app(company_id, '{crm}'::text[]) and (user_id = auth.uid() or assignee_id = auth.uid())));

create or replace function public.task_is_visible(p_task uuid, p_company uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.can_view_app(p_company, '{projects,site,service,employees,documents,plot}'::text[])
      or (public.can_view_app(p_company, '{crm}'::text[]) and exists (
            select 1 from public.project_tasks t where t.id = p_task and (t.user_id = auth.uid() or t.assignee_id = auth.uid())))
$$;
revoke all on function public.task_is_visible(uuid, uuid) from public, anon;
grant execute on function public.task_is_visible(uuid, uuid) to authenticated;

do $$ declare t text; begin
  foreach t in array array['task_comments','task_checklists','task_activity','task_watchers'] loop
    execute format('drop policy if exists rg_sel on public.%I', t);
    execute format('create policy rg_sel on public.%I as restrictive for select to authenticated using (public.task_is_visible(task_id, company_id))', t);
  end loop;
end $$;

-- 6. Stock valuation (unit costs) is not a Sales need
drop policy if exists rg_sel on public.stock_valuation_layers;
create policy rg_sel on public.stock_valuation_layers as restrictive for select to authenticated
using (company_id in (select public.my_view_company_ids('{inventory,purchase,manufacturing,projects,site,pos,kitchen,service}'::text[])));

-- ============================================================================
-- 287-mail-app.sql  -  Mail becomes its own app, with its own permission.
--
-- Until now the Inbox sat under Documents and every email of a company could be
-- read by anyone holding any of seven apps (a site engineer or a sales rep could
-- read the supplier payment mails). Industry practice is least privilege:
--
--   * Mail (View or better) reads every email of the company, as before.
--   * Without Mail, a person reads an email only when it is linked to a record of
--     an app they hold: the project's mail for Projects, the PO's for Purchase...
--     That is what the Correspondence block on each record shows.
--   * Restricted emails (salary and the like) stay administrators only.
--
-- Roles: Mail is given at Manage to the roles that manage Documents today (the
-- admins and document controllers who already worked the Inbox). Everyone else
-- starts at None and keeps seeing the mail linked to their records. Owners and
-- full-access roles are unaffected. Safe to re-run.
-- ============================================================================

-- which apps may see an email through a link to this kind of record
create or replace function public.email_link_modules(p_entity text) returns text[]
  language sql immutable set search_path = public as $fn$
  select case p_entity
    when 'partner' then '{purchase,sales,crm,accounting}'
    when 'project' then '{projects,site}'
    when 'lead' then '{crm}'
    when 'applicant' then '{recruitment,employees}'
    when 'employee' then '{employees}'
    when 'trip' then '{employees}'
    when 'purchase_order' then '{purchase}'
    when 'sale_order' then '{sales}'
    when 'invoice' then '{accounting,sales,purchase}'
    when 'payment' then '{accounting}'
    when 'transfer' then '{accounting}'
    when 'statement' then '{accounting}'
    when 'shipment' then '{purchase,inventory}'
    when 'certificate' then '{projects}'
    when 'variation' then '{projects}'
    when 'guarantee' then '{projects,accounting}'
    when 'tender' then '{estimation,crm,sales}'
    when 'ticket' then '{service}'
    when 'submittal' then '{documents,projects,site}'
    when 'rfi' then '{documents,projects,site}'
    when 'snag' then '{documents,projects,site}'
    when 'ncr' then '{documents,projects,site}'
    when 'letter' then '{documents,projects,site}'
    when 'meeting' then '{documents,projects,site}'
    else '{}' end::text[]
$fn$;

-- visible through a link (definer: reads email_links without its own policy)
create or replace function public.email_visible_linked(p_email uuid) returns boolean
  language sql stable security definer set search_path = public as $fn$
  select exists (
    select 1 from public.email_messages e
      join public.email_links l on l.email_id = e.id
     where e.id = p_email
       and e.company_id in (select public.my_company_ids())
       and (not e.restricted or public.ask_is_manager(e.company_id))
       and public.can_view_app(e.company_id, public.email_link_modules(l.entity)))
$fn$;
revoke all on function public.email_visible_linked(uuid) from public, anon;
grant execute on function public.email_visible_linked(uuid) to authenticated;

create or replace function public.email_visible(p_email uuid) returns boolean
  language sql stable security definer set search_path = public as $fn$
  select exists (
    select 1 from public.email_messages e
     where e.id = p_email
       and e.company_id in (select public.my_view_company_ids('{mail}'::text[]))
       and (not e.restricted or public.ask_is_manager(e.company_id)))
    or public.email_visible_linked(p_email)
$fn$;
revoke all on function public.email_visible(uuid) from public, anon;
grant execute on function public.email_visible(uuid) to authenticated;

drop policy if exists em_msg_r on public.email_messages;
drop policy if exists em_msg_u on public.email_messages;
create policy em_msg_r on public.email_messages for select to authenticated
  using ((company_id in (select public.my_view_company_ids('{mail}'::text[]))
          and (not restricted or public.ask_is_manager(company_id)))
         or public.email_visible_linked(id));
-- review (status) and restrict: Mail at Work, or the apps of a record it is linked to
create policy em_msg_u on public.email_messages for update to authenticated
  using ((public.can_write_app(company_id, '{mail}'::text[]) and (not restricted or public.ask_is_manager(company_id)))
         or public.email_visible_linked(id))
  with check (public.can_write_app(company_id, '{mail,documents,projects,purchase,sales,crm,site,accounting,service,employees,recruitment,estimation,inventory}'::text[]));

drop policy if exists em_lnk_i on public.email_links;
drop policy if exists em_lnk_d on public.email_links;
create policy em_lnk_i on public.email_links for insert to authenticated
  with check (public.email_visible(email_id)
              and public.can_write_app(company_id, '{mail,documents,projects,purchase,sales,crm,site,accounting,service,employees,recruitment,estimation,inventory}'::text[]));
create policy em_lnk_d on public.email_links for delete to authenticated
  using (public.email_visible(email_id)
         and public.can_write_app(company_id, '{mail,documents,projects,purchase,sales,crm,site,accounting,service,employees,recruitment,estimation,inventory}'::text[]));

-- give Mail to the roles that manage Documents today; others start at None
update public.roles r
   set permissions = coalesce(r.permissions, '{}'::jsonb)
       || jsonb_build_object('mail', case when public.perm_level(r.permissions, 'documents') = 'M'
                                          then '{"lvl":"M","v":true,"m":true}'::jsonb
                                          else '{"lvl":"-","v":false,"m":false}'::jsonb end)
 where not coalesce(r.full_access, false)
   and not (coalesce(r.permissions, '{}'::jsonb) ? 'mail');

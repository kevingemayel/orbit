-- 251: hide the Accounting module from non-finance operational roles
-- Procurement, sales, projects/engineering and logistics/store roles should not
-- see the company books. Sales reps, buyers, site engineers, estimators,
-- storekeepers, technicians and workshop were already blocked; this closes the
-- four manager roles that still had view access. Finance, management, admin,
-- owner and auditor roles are untouched.
update public.roles
set permissions = jsonb_set(coalesce(permissions,'{}'::jsonb), '{accounting}', '{"m":false,"v":false,"lvl":"-"}'::jsonb)
where org_id is null and slug in ('procurement_manager','sales_manager','project_manager','store_manager');

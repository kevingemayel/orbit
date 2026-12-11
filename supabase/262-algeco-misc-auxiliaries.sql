-- 262: ALGECO S.A.R.L - auxiliary 01 Miscellaneous under 6011 and 6012 (accountant request, 2026-12-11)
-- Copied from the 02 auxiliary of the same account, so type, parent and flags match.
insert into public.accounts
select (jsonb_populate_record(null::public.accounts,
          to_jsonb(a) || jsonb_build_object('id', gen_random_uuid(), 'code', split_part(a.code, '.', 1) || '.01', 'name', 'Miscellaneous', 'created_at', now()))).*
  from public.accounts a
 where a.company_id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1'
   and a.code in ('6011.02', '6012.02')
   and not exists (select 1 from public.accounts x where x.company_id = a.company_id and x.code = split_part(a.code, '.', 1) || '.01');

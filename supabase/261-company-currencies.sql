-- 261: currencies a company works in
-- ---------------------------------------------------------------------------
-- Pickers on documents (bills, invoices, vouchers, statements, counter) offered
-- every currency in the world. A company can now list the ones it uses; empty
-- means no limit, so nothing changes for companies that do not set it.
-- The company's own ledger currency is always offered, and a document already
-- in another currency keeps showing it.
-- ---------------------------------------------------------------------------
alter table public.companies add column if not exists allowed_currencies text[];
comment on column public.companies.allowed_currencies is 'ISO codes offered on document currency pickers; null or empty = all currencies';

-- ALGECO S.A.R.L (Lebanon) works in USD, LBP and EUR (accountant request, 2026-12-11)
update public.companies set allowed_currencies = array['USD','LBP','EUR']
 where id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and allowed_currencies is null;

-- 253 ALGECO field back-fill: group categories, uniform accounting fields, and all fields on the 324 sections.
-- Applied live via run-sql.ps1. Category ids below are the ones created in this environment.
-- @chunk
insert into public.product_categories (company_id, name, parent_id, sort)
select 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1', g, null, 60
from (values ('Coatings and Finishing'),('Fasteners'),('Glazing Accessories'),('Insulation and Thermal Breaks'),('Outsourced Services'),('Plastics and PVC'),('Safety Equipment'),('Site Installation'),('Wood & Panels')) as x(g)
where not exists (select 1 from public.product_categories c where c.company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and c.name=x.g);
-- @chunk
select id::text, name from public.product_categories
where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and parent_id is null order by name;

-- @chunk
-- Uniform accounting fields on every stockable product (accounts, taxes, barcode)
update public.products set
  income_account_id='7bfa83df-e329-4697-ac6a-009a783f97fa',
  expense_account_id='4451dc60-7475-49bc-bd32-92fb2e6401d1',
  stock_account_id='3a0cbcf6-d553-48b4-9490-23fb204d1585',
  sale_tax_id='3cb7eea4-a0e8-457a-86aa-870f41b2b445',
  purchase_tax_id='ca6196c5-7456-4a41-8dbc-81d318ed16c3',
  barcode=case when coalesce(barcode,'')='' then default_code else barcode end,
  updated_at=now()
where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and type='storable';
-- @chunk
-- Services: income + expense + sale tax, no stock account
update public.products set
  income_account_id='7bfa83df-e329-4697-ac6a-009a783f97fa',
  expense_account_id='ff903844-ed76-49b4-a31e-b1ed649c1c0e',
  sale_tax_id='3cb7eea4-a0e8-457a-86aa-870f41b2b445',
  purchase_tax_id='ca6196c5-7456-4a41-8dbc-81d318ed16c3',
  barcode=case when coalesce(barcode,'')='' then default_code else barcode end,
  updated_at=now()
where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and type='service';
-- @chunk
-- A product category for structural sections (sits under Steel & Metal), so sections map cleanly
insert into public.product_categories (company_id, name, parent_id, sort)
select 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1','Structural Sections','f8015eaf-2cd0-4ba6-8431-c060535da1af',50
where not exists (select 1 from public.product_categories where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and name='Structural Sections');
-- @chunk
-- Back-fill every field on all 324 European sections (carbon steel S235JR, rate 1.20/kg)
update public.products p set
  cost_price=round((kg_per_m*1.20)::numeric,2),
  list_price=round((kg_per_m*1.50)::numeric,2),
  origin_country='Turkey',
  lead_time_days=14,
  shelf_location=case spec->>'shape' when 'CHS' then 'Steel yard - Pipe rack' else 'Steel yard - Section rack' end,
  supplier_code=default_code,
  short_desc=p.name||' to '||(spec->>'standard')||', grade '||(spec->>'grade')||'.',
  long_desc=p.name||'. '||upper(spec->>'shape')||' section to '||(spec->>'standard')||', grade '||(spec->>'grade')||', unit weight '||kg_per_m||' kg/m, standard stock length '||round((bar_length_mm/1000.0)::numeric,1)||'m. Priced per metre and costed by weight (kg/m times the steel rate).',
  category_id=case spec->>'shape'
     when 'SHS' then '7e1b36f2-2704-48e5-943a-59122b6c7870'::uuid
     when 'RHS' then '130b92f1-d990-4a01-9049-c5829b4204a8'::uuid
     when 'CHS' then 'e1dbc69d-9b14-4816-8d6a-21328e7ffe89'::uuid
     else (select id from public.product_categories where company_id=p.company_id and name='Structural Sections') end,
  updated_at=now()
where p.company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1'
  and (default_code like 'MET-HS-%' or default_code like 'MET-STR-%');
-- @chunk
select
  (select count(*) from public.products where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and income_account_id is not null) as with_income,
  (select count(*) from public.products where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and sale_tax_id is not null) as with_tax,
  (select count(*) from public.products where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and (default_code like 'MET-HS-%' or default_code like 'MET-STR-%') and long_desc is not null) as sections_desc,
  (select count(*) from public.products where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and (default_code like 'MET-HS-%' or default_code like 'MET-STR-%') and category_id is not null) as sections_cat,
  (select count(*) from public.products where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and (default_code like 'MET-HS-%' or default_code like 'MET-STR-%') and list_price>0) as sections_priced;

-- 274: Client contract and payment certificate fields (email plan C1/C2).
-- Contract: what was signed vs what it is now, the addenda, the advance and the
-- money the client pays suppliers for us (LC), the client's contract reference.
-- Certificate: our application number and the client's certificate number are
-- two different things (CAD Application 29 = PC 28), and what we applied for
-- is rarely what gets certified, so both are kept; LC recovery and other
-- deductions sit beside advance recovery.

-- @chunk
alter table public.projects add column if not exists client_contract_ref text;
alter table public.projects add column if not exists original_value numeric;
alter table public.projects add column if not exists addenda_value numeric;
alter table public.projects add column if not exists advance_pct numeric;
alter table public.projects add column if not exists lc_amount numeric;

alter table public.project_certificates add column if not exists application_no text;
alter table public.project_certificates add column if not exists client_cert_no text;
alter table public.project_certificates add column if not exists applied_amount numeric;
alter table public.project_certificates add column if not exists lc_recovery numeric not null default 0;
alter table public.project_certificates add column if not exists other_deductions numeric not null default 0;
alter table public.project_certificates add column if not exists deductions_note text;
alter table public.project_certificates add column if not exists certified_on date;

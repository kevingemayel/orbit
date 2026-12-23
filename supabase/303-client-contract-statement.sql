-- 303: client statement by contract
--
-- The statement of account is built from posted ledger entries, so it cannot say what
-- was agreed on each contract, what changed, which payment went to which contract and
-- what is left to pay on it. This adds that statement:
--   * project_contracts: each contract of a project (or a variation given a table of
--     its own), with its amount as the client signed it, VAT included
--   * project_contract_lines: changes to that amount and payments received against it
--   * project_statements: how the client, the project and the signatory read on paper
--   * project_variations.contract_id: the contract an approved variation belongs to
-- Nothing here posts to the accounts. A payment line can point at the payment recorded
-- in Orbit, so money typed here first is matched later instead of being counted twice.

create table if not exists public.project_contracts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  sequence int not null default 10,
  name text not null,                              -- "Contract 1"
  title text,                                      -- what it covers
  contract_date date,
  note text,                                       -- the first line of its table: "Contract signed"
  amount numeric(20,4) not null default 0,         -- as signed, VAT included
  vat_pct numeric(7,4) not null default 0 check (vat_pct >= 0 and vat_pct <= 100),  -- 0 = no VAT; also applied to its variations
  currency_code text not null,
  variation_id uuid unique references public.project_variations(id) on delete set null,  -- a variation with its own table
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_project_contracts_project on public.project_contracts(project_id);
create index if not exists idx_project_contracts_company on public.project_contracts(company_id);

create table if not exists public.project_contract_lines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  contract_id uuid not null references public.project_contracts(id) on delete cascade,
  kind text not null check (kind in ('change','payment')),
  line_date date not null,
  description text not null,
  amount numeric(20,4) not null check (amount <> 0),   -- change: + or -; payment: received (- for a refund)
  payment_id uuid references public.payments(id) on delete set null,
  from_books boolean not null default false,           -- was linked to a recorded payment; stays true if that payment is removed
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists idx_project_contract_lines_contract on public.project_contract_lines(contract_id);
create index if not exists idx_project_contract_lines_project on public.project_contract_lines(project_id);
create index if not exists idx_project_contract_lines_payment on public.project_contract_lines(payment_id) where payment_id is not null;

create table if not exists public.project_statements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null unique references public.projects(id) on delete cascade,
  client_name text, project_title text, reference text,
  signed_for text, signer_name text, signer_title text,
  updated_at timestamptz not null default now()
);

alter table public.project_variations
  add column if not exists contract_id uuid references public.project_contracts(id) on delete set null;
create index if not exists idx_project_variations_contract on public.project_variations(contract_id) where contract_id is not null;

-- the company always comes from the project, never from the caller
create or replace function public.project_contract_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_co uuid; v_vp uuid;
begin
  select company_id into v_co from public.projects where id = new.project_id;
  if v_co is null then raise exception 'Project not found'; end if;
  if tg_op = 'UPDATE' and new.project_id <> old.project_id then raise exception 'A statement cannot move to another project'; end if;
  new.company_id := v_co;
  new.updated_at := now();
  if tg_table_name = 'project_contracts' then
    if new.variation_id is not null then
      select project_id into v_vp from public.project_variations where id = new.variation_id;
      if v_vp is distinct from new.project_id then raise exception 'That variation belongs to another project'; end if;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_project_contract_guard on public.project_contracts;
create trigger trg_project_contract_guard before insert or update on public.project_contracts
  for each row execute function public.project_contract_guard();
drop trigger if exists trg_project_statement_guard on public.project_statements;
create trigger trg_project_statement_guard before insert or update on public.project_statements
  for each row execute function public.project_contract_guard();

-- a payment can be split over contracts, but never beyond what was received
create or replace function public.project_contract_line_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare c public.project_contracts; p public.payments; v_used numeric;
begin
  select * into c from public.project_contracts where id = new.contract_id;
  if c.id is null then raise exception 'Contract not found'; end if;
  if tg_op = 'UPDATE' and c.project_id <> old.project_id then raise exception 'A line cannot move to another project'; end if;
  new.company_id := c.company_id; new.project_id := c.project_id; new.updated_at := now();
  if new.payment_id is not null and (tg_op = 'INSERT' or new.payment_id is distinct from old.payment_id
       or new.amount <> old.amount or new.contract_id <> old.contract_id or new.kind <> old.kind) then
    if new.kind <> 'payment' then raise exception 'Only a payment line can point at a payment'; end if;
    select * into p from public.payments where id = new.payment_id for update;
    if p.id is null or p.company_id <> c.company_id or p.payment_type <> 'inbound' or p.state <> 'posted' then
      raise exception 'That payment cannot be used on this statement';
    end if;
    if p.currency_code = c.currency_code then
      select coalesce(sum(l.amount), 0) into v_used from public.project_contract_lines l where l.payment_id = p.id and l.id <> new.id;
      if v_used + new.amount > p.amount + 0.005 then
        raise exception 'Only % of this payment is left to place', to_char(greatest(p.amount - v_used, 0), 'FM999,999,999,990.00');
      end if;
    end if;
    new.from_books := true;
  end if;
  return new;
end $$;
drop trigger if exists trg_project_contract_line_guard on public.project_contract_lines;
create trigger trg_project_contract_line_guard before insert or update on public.project_contract_lines
  for each row execute function public.project_contract_line_guard();

-- a returned cheque leaves its payment cancelled: the statement line lets go of it and is flagged
create or replace function public.payment_leaves_statement() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.project_contract_lines set payment_id = null where payment_id = new.id;
  return null;
end $$;
drop trigger if exists trg_payment_leaves_statement on public.payments;
create trigger trg_payment_leaves_statement after update of state on public.payments
  for each row when (new.state <> 'posted' and old.state = 'posted') execute function public.payment_leaves_statement();

-- who reads a statement: Projects, Contracting, Accounting or Sales, with amounts visible;
-- someone limited to their own projects reads only those
create or replace function public.can_read_project_statement(p_company uuid, p_project uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_company in (select public.my_company_ids())
     and public.can_see(p_company, 'costs')
     and (public.can_view_app(p_company, '{accounting,sales}'::text[])
          or (public.can_view_app(p_company, '{projects,site}'::text[])
              and exists (select 1 from public.projects p where p.id = p_project and p.company_id = p_company
                            and (not public.my_own_only('projects') or p.user_id = auth.uid() or p.user_id is null))))
$$;
revoke all on function public.can_read_project_statement(uuid, uuid) from public, anon;
grant execute on function public.can_read_project_statement(uuid, uuid) to authenticated;

do $$
declare t text;
begin
  foreach t in array array['project_contracts','project_contract_lines','project_statements'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.my_company_ids()))', t || '_r', t);
    execute format('drop policy if exists %I on public.%I', t || '_w', t);
    execute format('create policy %I on public.%I for all using (public.can_write_company(company_id)) with check (public.can_write_company(company_id))', t || '_w', t);
    execute format('drop policy if exists rg_sel on public.%I', t);
    execute format('create policy rg_sel on public.%I as restrictive for select to authenticated using (public.can_read_project_statement(company_id, project_id))', t);
    execute format('drop policy if exists rg_ins on public.%I', t);
    execute format('create policy rg_ins on public.%I as restrictive for insert to authenticated with check (public.can_write_app(company_id, ''{projects,site,accounting,sales}''::text[]) and public.can_read_project_statement(company_id, project_id))', t);
    execute format('drop policy if exists rg_upd on public.%I', t);
    execute format('create policy rg_upd on public.%I as restrictive for update to authenticated using (public.can_write_app(company_id, ''{projects,site,accounting,sales}''::text[])) with check (public.can_write_app(company_id, ''{projects,site,accounting,sales}''::text[]) and public.can_read_project_statement(company_id, project_id))', t);
    execute format('drop policy if exists rg_del on public.%I', t);
    execute format('create policy rg_del on public.%I as restrictive for delete to authenticated using (public.can_write_app(company_id, ''{projects,site,accounting,sales}''::text[]))', t);
    execute format('drop trigger if exists trg_audit on public.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute function public.audit_row()', t);
  end loop;
end $$;

-- Everything a statement is made of, read in one go so that nobody gets a statement with
-- a piece missing because their role cannot open Variations. With p_project it also lists
-- the client's recorded payments that are not (fully) on any statement yet, for those who
-- may read customer payments.
create or replace function public.project_statement_data(p_company uuid, p_project uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_ids uuid[]; v_pay jsonb := null; v_partner uuid;
begin
  if p_company is null or not (p_company in (select public.my_company_ids())) or not public.can_see(p_company, 'costs')
     or not public.can_view_app(p_company, '{projects,site,accounting,sales}'::text[]) then
    raise exception 'Your role cannot open client statements';
  end if;
  select coalesce(array_agg(p.id), '{}') into v_ids from public.projects p
   where p.company_id = p_company and (p_project is null or p.id = p_project)
     and public.can_read_project_statement(p_company, p.id);
  if p_project is not null and cardinality(v_ids) = 0 then raise exception 'This project cannot be opened'; end if;

  if p_project is not null and public.can_view_app(p_company, '{accounting,sales}'::text[]) then
    select partner_id into v_partner from public.projects where id = p_project;
    select coalesce(jsonb_agg(to_jsonb(x) order by x.date, x.id), '[]'::jsonb) into v_pay from (
      select p.id, p.date, p.amount, p.currency_code, p.method, p.reference, p.memo, p.receipt_no,
             p.amount - coalesce(u.used, 0) as remaining
        from public.payments p
        left join lateral (
          select sum(case when c.currency_code = p.currency_code then l.amount else p.amount end) as used
            from public.project_contract_lines l join public.project_contracts c on c.id = l.contract_id
           where l.payment_id = p.id) u on true
       where p.company_id = p_company and p.partner_id = v_partner and p.payment_type = 'inbound' and p.state = 'posted'
         and p.amount - coalesce(u.used, 0) > 0.005) x;
  end if;

  return jsonb_build_object(
    'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'code', p.code, 'client', pt.name, 'partner_id', p.partner_id,
                   'is_active', p.is_active, 'date_start', p.date_start, 'client_contract_ref', p.client_contract_ref,
                   'contract_value', p.contract_value, 'original_value', p.original_value) order by p.name), '[]'::jsonb)
                   from public.projects p left join public.partners pt on pt.id = p.partner_id where p.id = any(v_ids)),
    'setups', (select coalesce(jsonb_agg(to_jsonb(s)), '[]'::jsonb) from public.project_statements s where s.project_id = any(v_ids)),
    'contracts', (select coalesce(jsonb_agg(to_jsonb(c) order by c.sequence, c.created_at), '[]'::jsonb) from public.project_contracts c where c.project_id = any(v_ids)),
    'lines', (select coalesce(jsonb_agg(to_jsonb(l) order by l.line_date, l.created_at), '[]'::jsonb) from public.project_contract_lines l where l.project_id = any(v_ids)),
    'variations', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'project_id', v.project_id, 'number', v.number, 'description', v.description,
                     'amount', v.amount, 'vdate', v.vdate, 'contract_id', v.contract_id) order by v.vdate, v.number), '[]'::jsonb)
                     from public.project_variations v where v.project_id = any(v_ids) and v.state = 'approved'),
    'payments', v_pay);
end $$;
revoke all on function public.project_statement_data(uuid, uuid) from public, anon;
grant execute on function public.project_statement_data(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

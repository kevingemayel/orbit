-- 263: Branch on journal voucher lines
-- ---------------------------------------------------------------------------
-- A branch is a site, workshop or office a cost belongs to. Journal voucher
-- lines carry it (journal_lines.branch_id), so the accountant can read, say,
-- transport spent at each workshop across group 61.
-- An account can require it (accounts.requires_branch): the voucher will not
-- save a line on that account without a branch. ALGECO S.A.R.L turns it on
-- for purchases (601...), accountant request 2026-12-11.
-- Branches belong to one company. RLS mirrors partner_account_aux (249):
-- read by members, written from the Accounting app, deleted with Manage.
-- ---------------------------------------------------------------------------
create table if not exists public.branches (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code       text,
  name       text not null,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists branches_company_idx on public.branches (company_id);
alter table public.branches enable row level security;

drop policy if exists br_r   on public.branches;
drop policy if exists br_w   on public.branches;
drop policy if exists br_ins on public.branches;
drop policy if exists br_upd on public.branches;
drop policy if exists br_del on public.branches;
create policy br_r  on public.branches for select
  using (company_id in (select public.my_company_ids()));
create policy br_w  on public.branches for all
  using (public.can_write_company(company_id))
  with check (public.can_write_company(company_id));
create policy br_ins on public.branches as restrictive for insert
  with check (public.can_write_app(company_id, '{accounting}'::text[]));
create policy br_upd on public.branches as restrictive for update
  using (public.can_write_app(company_id, '{accounting}'::text[]))
  with check (public.can_write_app(company_id, '{accounting}'::text[]));
create policy br_del on public.branches as restrictive for delete
  using (public.can_manage_app(company_id, '{accounting}'::text[]));
grant select, insert, update, delete on public.branches to authenticated;

do $$ begin
  if exists (select 1 from pg_proc where proname = 'audit_row') and not exists (select 1 from pg_trigger where tgname = 'trg_audit' and tgrelid = 'public.branches'::regclass) then
    execute 'create trigger trg_audit after insert or update or delete on public.branches for each row execute function public.audit_row()';
  end if;
end $$;

alter table public.journal_lines add column if not exists branch_id uuid references public.branches(id) on delete restrict;
create index if not exists journal_lines_branch_idx on public.journal_lines (branch_id) where branch_id is not null;
alter table public.accounts add column if not exists requires_branch boolean not null default false;

update public.accounts set requires_branch = true
 where company_id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and code like '601%' and not requires_branch;

-- 249: numbered auxiliaries for per-contact accounts (Dolphin-style)
-- ---------------------------------------------------------------------------
-- Accounts kept per contact (4515 owners, 421 employees, 44210 agreements,
-- 4011 suppliers) take the CONTACT as their auxiliary. Dolphin gave each such
-- auxiliary a number (Mr Jean 1358, Mr Jack 1359, ...). This table carries that
-- number so the Statement of Account can pick/search one auxiliary by its number
-- and show only that owner's / employee's / supplier's statement.
--
-- The number is per account: the same contact can be 1358 under 4515 and have a
-- different number under 4011. One number is unique within an account.
-- RLS mirrors public.accounts exactly (accounting app): read scoped to
-- my_company_ids, writes gated by can_write_app / can_manage_app.
-- ---------------------------------------------------------------------------

create table if not exists public.partner_account_aux (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.companies(id) on delete cascade,
  account_id  uuid not null references public.accounts(id)  on delete cascade,
  partner_id  uuid not null references public.partners(id)  on delete cascade,
  aux_no      text not null,
  created_by  uuid,
  created_at  timestamptz default now(),
  updated_at  timestamptz default now(),
  unique (company_id, account_id, partner_id),
  unique (company_id, account_id, aux_no)
);

create index if not exists partner_account_aux_acct_idx on public.partner_account_aux (company_id, account_id);

alter table public.partner_account_aux enable row level security;

drop policy if exists paa_r   on public.partner_account_aux;
drop policy if exists paa_w   on public.partner_account_aux;
drop policy if exists paa_ins on public.partner_account_aux;
drop policy if exists paa_upd on public.partner_account_aux;
drop policy if exists paa_del on public.partner_account_aux;

create policy paa_r  on public.partner_account_aux for select
  using (company_id in (select public.my_company_ids()));
create policy paa_w  on public.partner_account_aux for all
  using (public.can_write_company(company_id))
  with check (public.can_write_company(company_id));
create policy paa_ins on public.partner_account_aux as restrictive for insert
  with check (public.can_write_app(company_id, '{accounting}'::text[]));
create policy paa_upd on public.partner_account_aux as restrictive for update
  using (public.can_write_app(company_id, '{accounting}'::text[]))
  with check (public.can_write_app(company_id, '{accounting}'::text[]));
create policy paa_del on public.partner_account_aux as restrictive for delete
  using (public.can_manage_app(company_id, '{accounting}'::text[]));

grant select, insert, update, delete on public.partner_account_aux to authenticated;

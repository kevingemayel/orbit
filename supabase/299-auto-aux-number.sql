-- 299: a new customer or supplier gets its auxiliary number at once (Dolphin-style)
--
-- Companies that number their contacts under a per-contact account (ALGECO: 4111
-- clients, 4011 suppliers) saw a newly created contact missing from the voucher's
-- Auxiliary list: it had no number under the account and no entries yet.
-- Now, when a contact is created as a customer (or newly marked one), it is numbered
-- under every receivable per-contact account of its company that already holds
-- numbered auxiliaries; a supplier the same under payable ones. The number is the
-- next one in the company's single sequence (Dolphin numbers all auxiliaries in one
-- run: client 1988, then supplier 1989). Companies that do not number auxiliaries
-- are not touched. A number set by hand later can still be changed in Statement of
-- Account, Auxiliary numbers.

create or replace function public.partner_auto_aux_no()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  a record;
  nxt int;
begin
  if new.company_id is null or coalesce(new.is_active, true) = false then return new; end if;
  if not (coalesce(new.is_customer, false) or coalesce(new.is_vendor, false)) then return new; end if;
  -- one number per new contact per account; serialise numbering per company
  perform pg_advisory_xact_lock(hashtext('aux_no:' || new.company_id::text));
  for a in
    select ac.id
      from accounts ac
     where ac.company_id = new.company_id
       and ac.aux_kind = 'contacts'
       and coalesce(ac.is_active, true)
       and ((coalesce(new.is_customer, false) and (tg_op = 'INSERT' or not coalesce(old.is_customer, false)) and ac.type_code like '%receivable%')
         or (coalesce(new.is_vendor, false) and (tg_op = 'INSERT' or not coalesce(old.is_vendor, false)) and ac.type_code like '%payable%'))
       and exists (select 1 from partner_account_aux x where x.account_id = ac.id)
       and not exists (select 1 from partner_account_aux x where x.account_id = ac.id and x.partner_id = new.id)
  loop
    select coalesce(max(x.aux_no::int), 0) + 1 into nxt
      from partner_account_aux x
     where x.company_id = new.company_id and x.aux_no ~ '^\d{1,9}$';
    insert into partner_account_aux (company_id, account_id, partner_id, aux_no)
    values (new.company_id, a.id, new.id, nxt::text)
    on conflict do nothing;
  end loop;
  return new;
end $$;

drop trigger if exists trg_partner_auto_aux_no on public.partners;
create trigger trg_partner_auto_aux_no
  after insert on public.partners
  for each row execute function public.partner_auto_aux_no();
-- an existing contact is numbered only when it newly becomes a customer or supplier,
-- so editing an old contact never renumbers it
drop trigger if exists trg_partner_auto_aux_no_upd on public.partners;
create trigger trg_partner_auto_aux_no_upd
  after update of is_customer, is_vendor on public.partners
  for each row
  when ((new.is_customer and not coalesce(old.is_customer, false)) or (new.is_vendor and not coalesce(old.is_vendor, false)))
  execute function public.partner_auto_aux_no();

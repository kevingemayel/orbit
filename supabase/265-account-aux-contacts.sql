-- 265: which contacts are an account's auxiliaries
-- ---------------------------------------------------------------------------
-- An account kept per contact (421, 4011, 4111, 4515, 4619 ...) offered every
-- contact of the company, so suppliers showed under customers and the reverse.
-- Its auxiliaries are now: the contacts numbered under it (partner_account_aux)
-- and the contacts that already have entries on it. This returns those pairs,
-- one row each, so the screens need not read every journal line to find them.
-- Runs as the caller: journal_lines RLS decides what they may see.
-- ---------------------------------------------------------------------------
create or replace function public.account_aux_contacts(p_company uuid)
returns table (account_id uuid, partner_id uuid)
language sql
stable
security invoker
set search_path to 'public'
as $function$
  select distinct l.account_id, l.partner_id
    from public.journal_lines l
    join public.accounts a on a.id = l.account_id and a.aux_kind = 'contacts'
   where l.company_id = p_company and l.partner_id is not null
  union
  select x.account_id, x.partner_id from public.partner_account_aux x where x.company_id = p_company
$function$;
revoke all on function public.account_aux_contacts(uuid) from public, anon;
grant execute on function public.account_aux_contacts(uuid) to authenticated;

-- ============================================================================
-- 296-ar-followups-from-mail.sql  -  payment chasing emails become follow-ups.
--
-- Chasing a client for money happens by email ("CAD - Unpaid progress
-- certificates and imminent stoppage of work", "Invoice 5422 - Villa Faqra -
-- Settlement of Outstanding Balance"), but Orbit's collection follow-ups
-- (Accounting > Customers > Follow-ups) held one row, typed by hand.
--
-- Now an email we send to a client about an unpaid or outstanding payment is
-- logged as a follow-up (autolink step 21):
--   * the client: the contact of the first outside recipient (their email or
--     their company's email domain), in any company of the group; the follow-up
--     belongs to the client's company (CAD is billed by ALGECO BENIN, mailed
--     from ALGECO S.A.R.L)
--   * the invoice, when its number is in the subject
--   * channel email, the subject as the note, next action 7 days later,
--     status "escalated" for a formal or demand notice or a stoppage warning
-- One follow-up per email. Replies count too (each chase is a follow-up).
-- A client with no email yet is found by a word of their name in the
-- domain (hawilo.org -> Khodor Hawilo). Emails between colleagues never do. Nothing is posted. Safe to re-run.
-- ============================================================================

alter table public.ar_followups add column if not exists email_id uuid references public.email_messages(id) on delete set null;
create unique index if not exists ar_followups_email on public.ar_followups (email_id) where email_id is not null;

create or replace function public.email_capture_arfollowup(p_email uuid) returns uuid
  language plpgsql security definer set search_path = public as $fn$
declare e public.email_messages; ours text; ext text; dom text; pid uuid; pco uuid; cnt int; inv uuid; fid uuid; subj text;
begin
  select * into e from public.email_messages where id = p_email;
  if not found or e.direction <> 'out' then return null; end if;
  subj := coalesce(e.subject, '');
  if subj !~* '(unpaid|impay|outstanding (payment|balance|amount|invoice)|settlement of (the )?outstanding|request for payment|payment request|payment reminder|reminder.{0,20}payment|relance|overdue|demand notice|pending payment|late payment|retard de paiement)' then
    return null;
  end if;
  ours := lower(split_part(e.mailbox, '@', 2));
  select lower(x) into ext from unnest(e.to_emails) x where lower(split_part(x, '@', 2)) <> ours limit 1;
  if ext is null then return null; end if;
  dom := split_part(ext, '@', 2);
  -- the client: by their address, else by their company's domain, in any company of the group
  select count(*), (array_agg(p.id))[1], (array_agg(p.company_id))[1] into cnt, pid, pco
    from public.partners p
   where p.company_id in (select public.email_sister_companies(e.company_id)) and lower(p.email) = ext and coalesce(p.is_active, true);
  if cnt <> 1 and dom not in (select x from public.email_public_domains() x) then
    select count(distinct d.partner_id), (array_agg(d.partner_id))[1], (array_agg(d.company_id))[1] into cnt, pid, pco
      from public.email_domains d
     where d.company_id in (select public.email_sister_companies(e.company_id)) and d.domain = dom;
    -- the same client in several companies: keep the one that has open invoices
    if cnt > 1 then
      select d.partner_id, d.company_id into pid, pco
        from public.email_domains d
       where d.company_id in (select public.email_sister_companies(e.company_id)) and d.domain = dom
       order by (select count(*) from public.invoices i where i.partner_id = d.partner_id and i.move_type = 'out_invoice'
                  and i.state = 'posted' and coalesce(i.amount_residual, 0) > 0) desc
       limit 1;
      cnt := 1;
    end if;
  end if;
  -- a client without an email yet: a word of their name in the domain (hawilo.org -> Khodor Hawilo)
  if (coalesce(cnt, 0) <> 1 or pid is null) and dom not in (select x from public.email_public_domains() x) then
    select count(*), (array_agg(p.id))[1], (array_agg(p.company_id))[1] into cnt, pid, pco
      from public.partners p
     where p.company_id in (select public.email_sister_companies(e.company_id)) and coalesce(p.is_active, true)
       and exists (select 1 from regexp_split_to_table(lower(p.name), '[^a-z0-9]+') w
                    where length(w) >= 5 and w not in (select x from public.email_generic_words() x)
                      and w not in ('group', 'groupe', 'company', 'societe', 'trading', 'general', 'international', 'engineering', 'contracting', 'construction')
                      and strpos(replace(split_part(dom, '.', 1), '-', ''), w) > 0);
  end if;
  if coalesce(cnt, 0) <> 1 or pid is null then return null; end if;
  select coalesce(pco, company_id) into pco from public.partners where id = pid;
  -- the invoice named in the subject
  select i.id into inv from public.invoices i
   where i.company_id = pco and i.partner_id = pid and i.move_type = 'out_invoice' and coalesce(i.number, '') <> ''
     and strpos(upper(subj), upper(i.number)) > 0
   limit 1;
  insert into public.ar_followups(company_id, partner_id, invoice_id, followup_date, channel, note, next_action_date, status, email_id)
  values (pco, pid, inv, coalesce(e.sent_at::date, current_date), 'email',
          left('Email: ' || subj, 500), coalesce(e.sent_at::date, current_date) + 7,
          case when subj ~* '(formal notice|demand notice|mise en demeure|stoppage|suspension)' then 'escalated' else 'open' end, e.id)
  on conflict (email_id) where email_id is not null do nothing
  returning id into fid;
  return fid;
end $fn$;
revoke all on function public.email_capture_arfollowup(uuid) from public, anon;

do $patch$
declare src text;
begin
  src := pg_get_functiondef('public.email_autolink_more(uuid)'::regprocedure);
  if position('email_capture_arfollowup' in src) = 0 then
    src := replace(src, '  -- 18. the conversation', '  -- 21. a payment chase we send to a client: a collection follow-up (296)
  perform public.email_capture_arfollowup(e.id);

  -- 18. the conversation');
    execute src;
  end if;
end $patch$;

-- @chunk
select count(public.email_capture_arfollowup(id)) from public.email_messages where direction = 'out';

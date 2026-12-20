-- ============================================================================
-- 292-email-suggestions.sql  -  a best guess for each email in To review.
--
-- About half the emails Orbit could not link on its own come from a person or a
-- company whose earlier emails ARE linked (by hand or by a rule). Linking still
-- had to be done by hand, one search per email.
--
-- Now each email waiting for review carries up to three suggestions, best first:
--   * the records earlier emails with the same outside person are linked to
--     ("4 earlier emails with x@y.com are linked to it"); a project, tender or
--     order only when it holds at least half of that person's linked emails of its kind
--   * the same for the sender's company domain (gmail.com and the like excluded)
--   * the contact whose name is in the sender's domain (kfouryengineering.com ->
--     Kfoury Engineering)
-- Mail > To review shows the first one with a Link button; the email shows all
-- three. Suggestions are only kept for records of a few stable kinds (contact,
-- project, tender, purchase order, shipment, lead, sales order), never for a
-- trip, a transfer or an applicant, which belong to one email only. Suggestions
-- are refreshed when an email arrives and when someone links an email by hand.
-- Nothing is linked without a person pressing Link. Safe to re-run.
-- ============================================================================

alter table public.email_messages add column if not exists suggestions jsonb;

create or replace function public.email_record_name(p_entity text, p_id uuid) returns text
 language sql stable security definer set search_path = public as $fn$
  select case p_entity
    when 'partner' then (select name from public.partners where id = p_id)
    when 'project' then (select coalesce(nullif(code, '') || ' ', '') || name from public.projects where id = p_id)
    when 'tender' then (select number || coalesce(' ' || nullif(name, number), '') from public.tenders where id = p_id)
    when 'purchase_order' then (select number from public.purchase_orders where id = p_id)
    when 'shipment' then (select number from public.shipments where id = p_id)
    when 'lead' then (select name from public.crm_leads where id = p_id)
    when 'sale_order' then (select number from public.sale_orders where id = p_id)
  end
$fn$;

-- words too common in project names to point to one
create or replace function public.email_generic_words() returns setof text language sql immutable as $fn$
  select unnest(array['villa', 'villas', 'building', 'buildings', 'project', 'projects', 'tower', 'towers', 'center',
    'centre', 'school', 'hospital', 'house', 'residence', 'residential', 'hotel', 'office', 'offices', 'warehouse',
    'parking', 'university', 'medical', 'street', 'renovation', 'extension', 'phase', 'block', 'complex', 'mall',
    'apartment', 'apartments', 'facade', 'facades', 'aluminum', 'aluminium', 'glass', 'glazing', 'works', 'package',
    'quotation', 'offer', 'order', 'invoice', 'payment', 'request', 'revised', 'revision', 'final', 'drawings',
    'drawing', 'shop', 'sample', 'samples', 'meeting', 'minutes', 'variation', 'orders', 'status', 'update',
    'urgent', 'reminder', 'follow', 'please', 'thanks', 'regards', 'dear', 'tender', 'bidding', 'technical',
    'commercial', 'supply', 'installation', 'doors', 'windows', 'curtain', 'cladding', 'steel', 'handles',
    'number', 'units', 'level', 'floor', 'floors', 'garden', 'gardens', 'views', 'heights', 'plaza', 'park',
    'square', 'district', 'church', 'mosque', 'bank', 'headquarters', 'lebanon', 'beirut', 'cameroon', 'benin',
    'invitation', 'training', 'renewal', 'transfer', 'shipment', 'container', 'calculation', 'notes'])
$fn$;

create or replace function public.email_suggest(p_email uuid) returns jsonb
 language plpgsql security definer set search_path = public as $fn$
declare e public.email_messages; ours text; who text; dom text; res jsonb;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return null; end if;
  if e.status <> 'new' then
    if e.suggestions is not null then update public.email_messages set suggestions = null where id = e.id; end if;
    return null;
  end if;
  ours := lower(split_part(e.mailbox, '@', 2));
  -- the outside person: the sender of a received email, the first outside recipient of a sent one
  if e.direction = 'in' then who := lower(e.from_email);
  else select lower(x) into who from unnest(e.to_emails || e.cc_emails) x where lower(split_part(x, '@', 2)) <> ours limit 1;
  end if;
  if coalesce(who, '') = '' or split_part(who, '@', 2) = ours then
    update public.email_messages set suggestions = null where id = e.id and suggestions is not null;
    return null;
  end if;
  dom := split_part(who, '@', 2);
  if dom in (select x from public.email_public_domains() x) then dom := null; end if;

  with hist as (
    select l.entity, l.entity_id,
           count(distinct p.id) filter (where (p.direction = 'in' and lower(p.from_email) = who)
                                           or (p.direction = 'out' and who = any (p.to_emails || p.cc_emails))) n_who,
           count(distinct p.id) filter (where dom is not null and (
                  (p.direction = 'in' and lower(split_part(p.from_email, '@', 2)) = dom)
               or (p.direction = 'out' and exists (select 1 from unnest(p.to_emails || p.cc_emails) x where lower(split_part(x, '@', 2)) = dom)))) n_dom
      from public.email_messages p
      join public.email_links l on l.email_id = p.id
     where p.company_id = e.company_id and p.id <> e.id
       and l.entity in ('partner', 'project', 'tender', 'purchase_order', 'shipment', 'lead', 'sale_order')
       and ((p.direction = 'in' and (lower(p.from_email) = who or (dom is not null and lower(split_part(p.from_email, '@', 2)) = dom)))
         or (p.direction = 'out' and exists (select 1 from unnest(p.to_emails || p.cc_emails) x
                                              where lower(x) = who or (dom is not null and lower(split_part(x, '@', 2)) = dom))))
     group by 1, 2
  ), hist_kept as (
    -- a person who writes about many projects (a supplier's rep, a consultant) says
    -- nothing about which one: a project, tender or order is only suggested when it
    -- holds at least half of that person's (or domain's) linked emails of its kind
    select h.entity, h.entity_id, h.n_who, h.n_dom from (
      select h.*, sum(h.n_who) over (partition by h.entity) t_who, sum(h.n_dom) over (partition by h.entity) t_dom from hist h) h
     where h.entity = 'partner'
        or (h.n_who >= 2 and h.n_who * 2 >= h.t_who)
        or (h.n_who = 0 and h.n_dom >= 2 and h.n_dom * 2 >= h.t_dom)
  ), byname as (
    -- the contact whose name is in the domain, when nothing in the history points to one
    select 'partner'::text entity, pp.id entity_id, 0::bigint n_who, 0::bigint n_dom, 1 n_name
      from public.partners pp join public.companies co on co.id = e.company_id
     where dom is not null and pp.org_id = co.org_id and coalesce(pp.is_active, true)
       and length(split_part(lower(regexp_replace(pp.name, '[^A-Za-z0-9 ]', '', 'g')), ' ', 1)) >= 4
       and split_part(lower(regexp_replace(pp.name, '[^A-Za-z0-9 ]', '', 'g')), ' ', 1) not in
           ('hotel', 'group', 'groupe', 'company', 'societe', 'ste', 'sarl', 'the', 'glass', 'alum', 'aluminum', 'aluminium',
            'steel', 'trading', 'general', 'international', 'engineering', 'consulting', 'construction', 'bank', 'banque',
            'cabinet', 'agence', 'atelier', 'maison', 'office', 'studio', 'design', 'build', 'home', 'info', 'mail', 'sales')
       and replace(split_part(dom, '.', 1), '-', '') like '%' || split_part(lower(regexp_replace(pp.name, '[^A-Za-z0-9 ]', '', 'g')), ' ', 1) || '%'
       and (pp.company_id is null or pp.company_id = e.company_id)
     limit 3
  ), subjw as (
    -- distinctive words of the subject ("Rmeileh" in "Villa Rmeileh-Variation Orders")
    select distinct w from regexp_split_to_table(lower(coalesce(e.subject, '')), '[^[:alnum:]]+') w
     where length(w) >= 5 and w !~ '^[0-9]+$' and w not in (select x from public.email_generic_words() x)
       -- our own name ("Algeco") is in half the subjects
       and position(w in ours) = 0
       and w not in (select lower(x) from public.companies co, regexp_split_to_table(co.name, '[^[:alnum:]]+') x where co.id = e.company_id)
  ), subjhit as (
    select 'project'::text entity, p.id entity_id from public.projects p
     where p.company_id in (select public.email_sister_companies(e.company_id)) and coalesce(p.is_active, true)
       and exists (select 1 from subjw where lower(p.name) ~ ('\m' || subjw.w || '\M'))
    union
    select 'tender', t.id from public.tenders t
     where t.company_id in (select public.email_sister_companies(e.company_id)) and coalesce(t.status, '') not in ('lost', 'cancelled')
       and exists (select 1 from subjw where lower(t.name) ~ ('\m' || subjw.w || '\M'))
  ), cand as (
    select entity, entity_id, n_who, n_dom, 0 n_name, 0 n_subj from hist_kept
    union all
    select b.*, 0 from byname b where not exists (select 1 from hist_kept h where h.entity = 'partner')
    union all
    -- a word that fits more than three records identifies none
    select s.entity, s.entity_id, 0, 0, 0, 1 from subjhit s where (select count(*) from subjhit) <= 3
  ), scored as (
    select c.entity, c.entity_id, sum(c.n_who) n_who, sum(c.n_dom) n_dom, sum(c.n_name) n_name, sum(c.n_subj) n_subj,
           sum(3 * c.n_who + c.n_dom + 2 * c.n_name + 4 * c.n_subj) score
      from cand c
     where not exists (select 1 from public.email_links x where x.email_id = e.id and x.entity = c.entity and x.entity_id = c.entity_id)
     group by 1, 2
  )
  select jsonb_agg(jsonb_build_object('entity', s.entity, 'id', s.entity_id, 'name', public.email_record_name(s.entity, s.entity_id),
           'why', case when s.n_subj > 0 then 'Its name is in the subject'
                       when s.n_who > 0 then s.n_who || case when s.n_who = 1 then ' earlier email' else ' earlier emails' end || ' with ' || who || ' linked to it'
                       when s.n_dom > 0 then s.n_dom || case when s.n_dom = 1 then ' earlier email' else ' earlier emails' end || ' with @' || dom || ' linked to it'
                       else 'Its name is in the sender''s domain ' || dom end)
           order by s.score desc)
    into res
    from (select * from scored where public.email_record_name(entity, entity_id) is not null order by score desc limit 3) s;

  update public.email_messages set suggestions = res where id = e.id and suggestions is distinct from res;
  return res;
end $fn$;

-- after the rules have run on a new email
create or replace function public.email_suggest_after_ingest() returns trigger
 language plpgsql security definer set search_path = public as $fn$
begin
  if new.status = 'new' then perform public.email_suggest(new.id); end if;
  return null;
end $fn$;
-- named zz so it fires after the autolink triggers on the same row
drop trigger if exists zz_email_suggest on public.email_messages;
create constraint trigger zz_email_suggest after insert on public.email_messages
  deferrable initially deferred for each row execute function public.email_suggest_after_ingest();

-- a link made by hand refreshes the suggestions of the other emails with that person
create or replace function public.email_suggest_after_link() returns trigger
 language plpgsql security definer set search_path = public as $fn$
declare e public.email_messages; ours text; who text; x uuid;
begin
  if coalesce(new.how, '') <> 'manual' then return null; end if;
  select * into e from public.email_messages where id = new.email_id;
  if not found then return null; end if;
  ours := lower(split_part(e.mailbox, '@', 2));
  if e.direction = 'in' then who := lower(e.from_email);
  else select lower(y) into who from unnest(e.to_emails) y where lower(split_part(y, '@', 2)) <> ours limit 1; end if;
  if coalesce(who, '') = '' or split_part(who, '@', 2) = ours then return null; end if;
  for x in select m.id from public.email_messages m
            where m.company_id = e.company_id and m.status = 'new' and m.id <> e.id
              and (lower(m.from_email) = who or who = any (m.to_emails))
            order by m.sent_at desc limit 100 loop
    perform public.email_suggest(x);
  end loop;
  return null;
end $fn$;
drop trigger if exists zz_email_suggest_link on public.email_links;
create trigger zz_email_suggest_link after insert on public.email_links
  for each row execute function public.email_suggest_after_link();

-- a status change away from review drops the suggestions
create or replace function public.email_suggest_clear() returns trigger
 language plpgsql set search_path = public as $fn$
begin
  if new.status <> 'new' and new.suggestions is not null then new.suggestions := null; end if;
  return new;
end $fn$;
drop trigger if exists email_suggest_clear on public.email_messages;
create trigger email_suggest_clear before update of status on public.email_messages
  for each row execute function public.email_suggest_clear();

-- @chunk
-- the queue as it stands
select count(public.email_suggest(id)) from public.email_messages where status = 'new';

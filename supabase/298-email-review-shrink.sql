-- 298: shrink Mail > To review: accept strong suggestions, file internal-only chatter, ignore robot senders.
create or replace function public.email_accept_suggestions(p_email uuid) returns int
language plpgsql security definer set search_path to 'public' as $$
declare e public.email_messages; s jsonb; n int := 0; cnt int; k int;
begin
  select * into e from public.email_messages where id = p_email;
  if not found or e.status <> 'new' or e.restricted or coalesce(jsonb_array_length(e.suggestions), 0) = 0 then return 0; end if;
  for s in select x from jsonb_array_elements(e.suggestions) x loop
    -- only partners, and only when it is the single partner suggested
    select count(*) into k from jsonb_array_elements(e.suggestions) y where y->>'entity' = s->>'entity';
    if k <> 1 or s->>'entity' <> 'partner' then continue; end if;  -- projects, tenders, orders: a person confirms (history is too loose)
    cnt := coalesce(nullif(substring(s->>'why' from '^(\d+) earlier'), '')::int, 0);
    if (s->>'entity' = 'partner' and s->>'why' like 'Its name is in the sender''s domain%')
       or (cnt >= 3 and s->>'why' !~* ('@(' || array_to_string(array(select replace(x, '.', '\.') from public.email_public_domains() x), '|') || ')\M'))
       or (cnt >= 5)
    then
      insert into public.email_links(company_id, email_id, entity, entity_id, how, reason)
      values (e.company_id, e.id, s->>'entity', (s->>'id')::uuid, 'auto', 'Sure suggestion: ' || (s->>'why'))
      on conflict do nothing;
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

create or replace function public.email_file_internal(p_email uuid) returns boolean
language plpgsql security definer set search_path to 'public' as $$
declare e public.email_messages; ours text;
begin
  select * into e from public.email_messages where id = p_email;
  if not found or e.status <> 'new' or coalesce(jsonb_array_length(e.suggestions), 0) > 0 then return false; end if;
  ours := lower(split_part(e.mailbox, '@', 2));
  if lower(split_part(e.from_email, '@', 2)) <> ours then return false; end if;
  if exists (select 1 from unnest(coalesce(e.to_emails, '{}') || coalesce(e.cc_emails, '{}')) a where lower(split_part(a, '@', 2)) <> ours) then return false; end if;
  -- internal-only and nothing to link it to: filed as done, still in Mail > All mail
  update public.email_messages set status = 'done' where id = e.id;
  return true;
end $$;

create or replace function public.email_suggest_after_ingest() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.status = 'new' then
    perform public.email_suggest(new.id);
    perform public.email_accept_suggestions(new.id);
    perform public.email_file_internal(new.id);
  end if;
  return null;
end $$;

insert into public.email_rules(company_id, match_on, pattern, action, note)
select c.id, 'sender', '^(no-?reply|donotreply|do-not-reply|notifications?|mailer-daemon|postmaster|alerts?)[@.+-]', 'ignore', 'Robot senders (notifications, bounces)'
from public.companies c where c.name = 'ALGECO S.A.R.L'
and not exists (select 1 from public.email_rules r where r.company_id = c.id and r.note = 'Robot senders (notifications, bounces)');
-- @chunk
update public.email_messages m set status = 'ignored'
where status = 'new' and lower(from_email) ~ '^(no-?reply|donotreply|do-not-reply|notifications?|mailer-daemon|postmaster|alerts?)[@.+-]';
-- @chunk
select count(*) filter (where public.email_accept_suggestions(id) > 0) accepted from public.email_messages where status = 'new';
-- @chunk
select count(*) filter (where public.email_file_internal(id)) filed from public.email_messages where status = 'new';

-- @chunk
-- data: Logwin partner + partner domains (2026-12-20)
insert into partners(org_id,company_id,name,is_company,is_vendor,website)
select '2ffdf0eb-e29b-48c3-8e72-f56b4620586d','a12b6b6c-e821-4b7e-8c64-2504c2c807e1','Logwin Logistics',true,true,'www.logwin-logistics.com'
where not exists (select 1 from partners where company_id='a12b6b6c-e821-4b7e-8c64-2504c2c807e1' and name ilike 'logwin%');
-- @chunk
insert into email_domains(company_id,domain,partner_id,learned_at)
select v.company_id, d.dom, p.id, now() from (values
 ('manenterprise.com','Man Enterprise'),('gutmannme.com','Gutmann Systems Middle Ea'),('gezairi.com','Gezairi'),('tvitec.com','Tvitec Archit. Glass'),
 ('sdpxmetal.com','SDPX Metal (China)'),('metalglas.it','Metalglas Bonomi Srl'),('alfaisalshipping.com','Al Faisal Shipping and Clearance L.L.C'),
 ('feabsgroup.com','FEABS'),('betabat.com','Betabat sarl'),('logwin-logistics.com','Logwin Logistics'),('kinlong.com','Guangdong Kinlong Hardware Products (HK) Co. Ltd')
) d(dom,pname) cross join lateral (select company_id from email_messages m where m.status in ('new','linked') group by company_id) v
join partners p on p.company_id=v.company_id and p.name=d.pname
where not exists (select 1 from email_domains e where e.company_id=v.company_id and e.domain=d.dom)
on conflict do nothing returning domain;

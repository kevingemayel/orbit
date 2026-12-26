-- 318: a company's own website sends its leads and its page views to Orbit
--
-- The website posts to Orbit's /api/web/lead and /api/web/visit. Those two functions
-- are the only callers of web_lead_submit() and web_visit_submit(): both ask for a key
-- that lives only on Orbit's server and in app_secrets, so nobody can go around the
-- checks with the public key. Nothing here can be read without signing in.
--
-- 1. website_connections: which addresses may send for which company, and who is emailed.
-- 2. A lead is an ordinary crm_leads row (same owner, sharing and role rules) with a
--    website status. It has no stage until somebody adds it to the pipeline.
-- 3. website_leads: exactly what was sent, one row per submission_id.
-- 4. crm_lead_history: who changed what on a website lead, written by a trigger.
-- 5. website_page_views: one summary per page view, kept 24 months, never tied to a lead.
-- 6. website_intake_hits: counts requests to slow down abuse. Its key is a one-way code
--    that changes daily, never an IP address, and it is emptied every day.
--
-- The key itself is not in this file: see SETUP.md, "Website leads and visits".

create table if not exists public.website_connections (
  company_id uuid primary key references public.companies(id) on delete cascade,
  origins text[] not null default '{}',
  notify_emails text[] not null default '{}',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.website_connections enable row level security;
revoke all on public.website_connections from anon, authenticated;
grant select on public.website_connections to authenticated;
drop policy if exists website_connections_r on public.website_connections;
create policy website_connections_r on public.website_connections for select to authenticated
  using (company_id in (select public.my_view_company_ids('{crm,website}'::text[])));

alter table public.crm_leads add column if not exists company_name text;
alter table public.crm_leads add column if not exists web_status text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'crm_leads_web_status_ck') then
    alter table public.crm_leads add constraint crm_leads_web_status_ck
      check (web_status is null or web_status in ('new', 'contacted', 'profile_sent', 'won', 'lost'));
  end if;
end $$;
create index if not exists idx_crm_leads_web on public.crm_leads(company_id, created_at desc) where web_status is not null;

create table if not exists public.website_leads (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  lead_id uuid not null unique references public.crm_leads(id) on delete cascade,
  submission_id uuid not null,
  type text not null check (type in ('contact', 'document_request')),
  name text not null,
  company text,
  email text,
  phone text,
  message text,
  document text,
  page_url text,
  language text check (language is null or language in ('en', 'fr', 'ar')),
  submitted_at timestamptz not null default now(),
  received_at timestamptz not null default now(),
  matched_by text check (matched_by is null or matched_by in ('email', 'phone')),
  -- the email about it: tried again until it goes out
  alert_attempts int not null default 0,
  alert_claimed_at timestamptz,
  alert_sent_at timestamptz,
  alert_error text,
  unique (company_id, submission_id)
);
create index if not exists idx_website_leads_alert on public.website_leads(received_at) where alert_sent_at is null;

create table if not exists public.crm_lead_history (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  lead_id uuid not null references public.crm_leads(id) on delete cascade,
  at timestamptz not null default now(),
  actor uuid,
  actor_name text,
  what text not null,
  old_value text,
  new_value text
);
create index if not exists idx_crm_lead_history_lead on public.crm_lead_history(lead_id, at desc);

alter table public.website_leads enable row level security;
alter table public.crm_lead_history enable row level security;
revoke all on public.website_leads, public.crm_lead_history from anon, authenticated;
grant select on public.website_leads, public.crm_lead_history to authenticated;
-- Whoever may open the lead may read these. Asking crm_leads itself carries every rule it
-- has (role, own records, private client lists), and its policies never look back here.
drop policy if exists website_leads_r on public.website_leads;
create policy website_leads_r on public.website_leads for select to authenticated
  using (exists (select 1 from public.crm_leads l where l.id = lead_id));
drop policy if exists crm_lead_history_r on public.crm_lead_history;
create policy crm_lead_history_r on public.crm_lead_history for select to authenticated
  using (exists (select 1 from public.crm_leads l where l.id = lead_id));

create table if not exists public.website_page_views (
  company_id uuid not null references public.companies(id) on delete cascade,
  view_id uuid not null,
  visit_id uuid not null,
  visitor_id uuid not null,
  page text not null,
  language text,
  referrer text,
  utm_source text,
  utm_medium text,
  utm_campaign text,
  device text check (device is null or device in ('mobile', 'tablet', 'desktop')),
  country text check (country is null or country ~ '^[A-Z]{2}$'),
  started_at timestamptz not null,
  active_seconds int not null default 0,
  max_scroll_percent int not null default 0,
  sections jsonb not null default '[]'::jsonb,
  exit_section text,
  left_site boolean not null default false,
  actions jsonb not null default '[]'::jsonb,
  received_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (company_id, view_id)
);
create index if not exists idx_website_views_when on public.website_page_views(company_id, started_at);
create index if not exists idx_website_views_visit on public.website_page_views(company_id, visit_id);
create index if not exists idx_website_views_old on public.website_page_views(started_at);
alter table public.website_page_views enable row level security;
revoke all on public.website_page_views from anon, authenticated;
grant select on public.website_page_views to authenticated;
drop policy if exists website_page_views_r on public.website_page_views;
create policy website_page_views_r on public.website_page_views for select to authenticated
  using (company_id in (select public.my_view_company_ids('{website}'::text[])));

create table if not exists public.website_intake_hits (
  bucket text not null,
  slot timestamptz not null,
  n int not null default 0,
  primary key (bucket, slot)
);
alter table public.website_intake_hits enable row level security;   -- no policies: definer functions only
revoke all on public.website_intake_hits from anon, authenticated;
-- @chunk
-- ---------------------------------------------------------------- helpers
create or replace function public.web_intake_key_ok(p_secret text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce(length(p_secret) >= 32 and p_secret = (select value from public.app_secrets where key = 'web_intake_secret'), false)
$$;

-- Counts one request; false once this bucket is over its limit for the current window.
create or replace function public.web_intake_allow(p_bucket text, p_limit int, p_seconds int)
returns boolean language plpgsql security definer set search_path to 'public' as $$
declare v int;
begin
  insert into public.website_intake_hits as h (bucket, slot, n)
  values (p_bucket, to_timestamp(floor(extract(epoch from now()) / p_seconds) * p_seconds), 1)
  on conflict (bucket, slot) do update set n = h.n + 1
  returning n into v;
  return v <= p_limit;
end $$;

-- A text field, trimmed: null when empty. Anything that is not text raises 'invalid:<field>',
-- anything too long 'too_long:<field>'.
create or replace function public.web_text(p jsonb, p_field text, p_max int)
returns text language plpgsql immutable set search_path to 'public' as $$
declare v jsonb := p -> p_field; s text;
begin
  if v is null or jsonb_typeof(v) = 'null' then return null; end if;
  if jsonb_typeof(v) <> 'string' then raise exception using message = 'invalid:' || p_field; end if;
  s := nullif(btrim(v #>> '{}', E' \t\r\n'), '');
  if length(s) > p_max then raise exception using message = 'too_long:' || p_field; end if;
  return s;
end $$;

create or replace function public.web_uuid(p jsonb, p_field text)
returns uuid language plpgsql immutable set search_path to 'public' as $$
declare s text := public.web_text(p, p_field, 60);
begin
  if s is null then raise exception using message = 'required:' || p_field; end if;
  if s !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception using message = 'invalid:' || p_field; end if;
  return s::uuid;
end $$;

-- The sender's own clock, trusted only when it is close to ours.
create or replace function public.web_time(p text)
returns timestamptz language plpgsql stable set search_path to 'public' as $$
declare t timestamptz;
begin
  begin t := p::timestamptz; exception when others then return now(); end;
  if t is null or t > now() + interval '10 minutes' or t < now() - interval '7 days' then return now(); end if;
  return t;
end $$;

create or replace function public.web_int(p jsonb, p_max int)
returns int language sql immutable set search_path to 'public' as $$
  select case when jsonb_typeof(p) = 'number' then least(greatest(round((p #>> '{}')::numeric), 0), p_max)::int else 0 end
$$;

create or replace function public.web_refusal(p_message text)
returns jsonb language sql immutable set search_path to 'public' as $$
  select jsonb_build_object('ok', false, 'error', split_part(p_message, ':', 1), 'field', split_part(p_message, ':', 2),
    'message', case split_part(p_message, ':', 1)
      when 'required' then 'Please fill in: ' || replace(split_part(p_message, ':', 2), '_', ' ') || '.'
      when 'too_long' then 'This is too long: ' || replace(split_part(p_message, ':', 2), '_', ' ') || '.'
      else 'Please check: ' || replace(split_part(p_message, ':', 2), '_', ' ') || '.' end)
$$;

-- The addresses allowed to send, for the endpoints' cross-origin answer.
create or replace function public.web_origins(p_secret text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.web_intake_key_ok(p_secret) then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_object_agg(lower(o), c.company_id)
                     from public.website_connections c, unnest(c.origins) o where c.is_active), '{}'::jsonb);
end $$;

-- The contact or client a visitor already is: the email decides, then the phone number.
-- One number is written many ways: 03 123 456, +961 3 123 456 and 009613123456 agree from
-- the end, once leading zeros are gone, over at least 7 digits.
create or replace function public.web_same_phone(a text, b text)
returns boolean language sql immutable set search_path to 'public' as $$
  select length(x) >= 7 and length(y) >= 7 and (right(x, length(y)) = y or right(y, length(x)) = x)
    from (select ltrim(regexp_replace(coalesce(a, ''), '\D', '', 'g'), '0') x, ltrim(regexp_replace(coalesce(b, ''), '\D', '', 'g'), '0') y) z
$$;
create or replace function public.web_match_partner(p_company uuid, p_email text, p_phone text, out partner uuid, out matched text)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if p_email is not null then
    select p.id into partner from public.partners p
     where p.company_id = p_company and lower(btrim(p.email)) = p_email and coalesce(p.is_active, true)
     order by p.is_customer desc nulls last, p.is_company desc nulls last, p.created_at limit 1;
    if partner is not null then matched := 'email'; return; end if;
  end if;
  if p_phone is not null then
    select p.id into partner from public.partners p
     where p.company_id = p_company and coalesce(p.is_active, true)
       and (public.web_same_phone(p_phone, p.phone) or public.web_same_phone(p_phone, p.mobile))
     order by p.is_customer desc nulls last, p.is_company desc nulls last, p.created_at limit 1;
    if partner is not null then matched := 'phone'; end if;
  end if;
end $$;

revoke all on function public.web_intake_key_ok(text), public.web_intake_allow(text, int, int), public.web_text(jsonb, text, int),
  public.web_uuid(jsonb, text), public.web_time(text), public.web_int(jsonb, int), public.web_refusal(text), public.web_same_phone(text, text),
  public.web_match_partner(uuid, text, text), public.web_origins(text) from public, anon, authenticated;
grant execute on function public.web_origins(text) to anon;
-- @chunk
-- ---------------------------------------------------------------- a lead arrives
create or replace function public.web_lead_submit(p_secret text, p_origin text, p_client text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_co uuid; v_sub uuid; v_type text; v_name text; v_company text; v_email text; v_phone text; v_msg text;
  v_doc text; v_url text; v_lang text; v_partner uuid; v_by text; v_owner uuid; v_lead uuid;
  v_busy text := 'Too many messages were sent just now. Please try again in a few minutes.';
begin
  if not public.web_intake_key_ok(p_secret) then raise exception 'unauthorized'; end if;
  select c.company_id into v_co from public.website_connections c
   where c.is_active and lower(p_origin) = any (select lower(o) from unnest(c.origins) o);
  if v_co is null then return jsonb_build_object('ok', false, 'error', 'origin', 'message', 'This website is not connected to Orbit.'); end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid', 'field', 'body', 'message', 'The request is not valid JSON.');
  end if;
  if not public.web_intake_allow('lead-try:' || coalesce(nullif(p_client, ''), '-'), 60, 600) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited', 'message', v_busy);
  end if;
  -- bots fill the hidden field: they get the usual thank you and nothing is saved
  if btrim(coalesce(p_data ->> 'oa_hp', '')) <> '' then
    return jsonb_build_object('ok', true, 'duplicate', false, 'submission_id', left(p_data ->> 'submission_id', 60));
  end if;

  begin
  v_sub := public.web_uuid(p_data, 'submission_id');
  -- the same submission sent twice at the same moment waits here for the first one
  perform pg_advisory_xact_lock(hashtextextended(v_co::text || v_sub::text, 0));
  if exists (select 1 from public.website_leads where company_id = v_co and submission_id = v_sub) then
    return jsonb_build_object('ok', true, 'duplicate', true, 'submission_id', v_sub);
  end if;

  v_type := coalesce(public.web_text(p_data, 'type', 40), '');
  if v_type not in ('contact', 'document_request') then raise exception using message = 'invalid:type'; end if;
  v_name := public.web_text(p_data, 'name', 200);
  if v_name is null then raise exception using message = 'required:name'; end if;
  v_company := public.web_text(p_data, 'company', 200);
  v_email := lower(public.web_text(p_data, 'email', 254));
  -- a phone typed on an Arabic keyboard is the same number
  v_phone := translate(public.web_text(p_data, 'phone', 50), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789');
  if v_email is null and v_phone is null then raise exception using message = 'required:email_or_phone'; end if;
  if v_email is not null and v_email !~ '^[^@\s<>,;"]+@[^@\s<>,;"]+\.[^@\s<>,;".]+$' then raise exception using message = 'invalid:email'; end if;
  if v_phone is not null and (v_phone !~ '^[0-9+(). /-]+$' or length(regexp_replace(v_phone, '\D', '', 'g')) not between 6 and 15) then
    raise exception using message = 'invalid:phone';
  end if;
  v_msg := public.web_text(p_data, 'message', 5000);
  v_doc := public.web_text(p_data, 'document', 200);
  if v_type = 'document_request' and v_doc is null then raise exception using message = 'required:document'; end if;
  v_url := left(public.web_text(p_data, 'page_url', 20000), 1000);
  if v_url is not null and v_url !~* '^https?://' then v_url := null; end if;
  v_lang := lower(left(public.web_text(p_data, 'language', 20), 2));
  if v_lang not in ('en', 'fr', 'ar') then v_lang := null; end if;
  exception when raise_exception then
    if sqlerrm ~ '^(required|invalid|too_long):' then return public.web_refusal(sqlerrm); end if;
    raise;
  end;

  -- after the checks, so somebody correcting a form is not locked out by their own mistakes
  if not public.web_intake_allow('lead:' || coalesce(nullif(p_client, ''), '-'), 10, 600)
     or not public.web_intake_allow('lead-all:' || v_co, 200, 3600) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited', 'message', v_busy);
  end if;

  select m.partner, m.matched into v_partner, v_by from public.web_match_partner(v_co, v_email, v_phone) m;
  -- a known client's lead goes to the person who looks after that client; otherwise the
  -- trigger on crm_leads gives it the company's usual owner
  if v_partner is not null then select owner_id into v_owner from public.partners where id = v_partner; end if;

  insert into public.crm_leads (company_id, name, contact_name, company_name, email, phone, source, partner_id, user_id, web_status, is_active)
  values (v_co, coalesce(v_company, v_name), v_name, v_company, coalesce(v_email, ''), coalesce(v_phone, ''), 'Website', v_partner, v_owner, 'new', true)
  returning id, user_id into v_lead, v_owner;
  insert into public.website_leads (company_id, lead_id, submission_id, type, name, company, email, phone, message, document, page_url, language, submitted_at, matched_by)
  values (v_co, v_lead, v_sub, v_type, v_name, v_company, v_email, v_phone, v_msg, v_doc, v_url, v_lang, public.web_time(p_data ->> 'submitted_at'), v_by);
  insert into public.crm_lead_history (company_id, lead_id, actor_name, what, new_value) values (v_co, v_lead, 'Website', 'received', 'new');

  -- telling people can fail; the lead stays
  begin
    if v_owner is not null then
      insert into public.notifications (company_id, user_id, kind, title, body, link_action, link_id, actor_name)
      values (v_co, v_owner, 'handoff', 'New website lead: ' || left(v_name, 100),
              left(case when v_type = 'document_request' then 'Asked for ' || v_doc else coalesce(v_msg, 'Contact form') end, 200), 'crm.web', v_lead, 'Website');
    end if;
  exception when others then null;
  end;
  begin
    -- pg_net sends after this transaction commits, so the function finds the row
    perform net.http_post(
      url     := 'https://orbit.spacework.ai/api/send-web-leads',
      headers := jsonb_build_object('Content-Type', 'application/json',
                   'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
      body    := '{}'::jsonb);
  exception when others then null;   -- the cron tries again
  end;
  return jsonb_build_object('ok', true, 'duplicate', false, 'submission_id', v_sub);
end $$;

-- ---------------------------------------------------------------- a page view arrives
create or replace function public.web_visit_submit(p_secret text, p_origin text, p_client text, p_country text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_co uuid; v_claimed uuid; v_view uuid; v_visit uuid; v_visitor uuid; v_page text; v_lang text; v_ref text; v_dev text; v_exit text;
  v_utm jsonb; v_sections jsonb; v_actions jsonb;
begin
  if not public.web_intake_key_ok(p_secret) then raise exception 'unauthorized'; end if;
  select c.company_id into v_co from public.website_connections c
   where c.is_active and lower(p_origin) = any (select lower(o) from unnest(c.origins) o);
  if v_co is null then return jsonb_build_object('ok', false, 'error', 'origin', 'message', 'This website is not connected to Orbit.'); end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid', 'field', 'body', 'message', 'The request is not valid JSON.');
  end if;
  if not public.web_intake_allow('visit:' || coalesce(nullif(p_client, ''), '-'), 300, 600)
     or not public.web_intake_allow('visit-all:' || v_co, 20000, 3600) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited', 'message', 'Too many requests.');
  end if;

  begin
  -- a site speaks for its own company only
  v_claimed := public.web_uuid(p_data, 'company_id');
  if v_claimed <> v_co then raise exception using message = 'invalid:company_id'; end if;

  v_visitor := public.web_uuid(p_data, 'visitor_id');
  v_visit := public.web_uuid(p_data, 'visit_id');
  v_view := public.web_uuid(p_data, 'view_id');
  v_page := public.web_text(p_data, 'page', 200);
  if v_page is null then raise exception using message = 'required:page'; end if;
  v_lang := lower(left(public.web_text(p_data, 'language', 20), 2));
  v_ref := public.web_text(p_data, 'referrer', 2000);
  -- the address without its query: that part can carry somebody's search or email
  v_ref := case when v_ref ~* '^https?://' then left(split_part(split_part(v_ref, '?', 1), '#', 1), 300) end;
  v_dev := lower(public.web_text(p_data, 'device', 20));
  if v_dev not in ('mobile', 'tablet', 'desktop') then v_dev := null; end if;
  v_exit := public.web_text(p_data, 'exit_section', 100);
  v_utm := case when jsonb_typeof(p_data -> 'utm') = 'object' then p_data -> 'utm' else '{}'::jsonb end;

  if jsonb_typeof(coalesce(p_data -> 'sections', '[]')) <> 'array' then raise exception using message = 'invalid:sections'; end if;
  if jsonb_typeof(coalesce(p_data -> 'actions', '[]')) <> 'array' then raise exception using message = 'invalid:actions'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('name', left(btrim(e ->> 'name'), 100), 'seconds', public.web_int(e -> 'seconds', 86400),
                                               'longest_pause_seconds', public.web_int(e -> 'longest_pause_seconds', 86400)) order by i), '[]'::jsonb)
    into v_sections from jsonb_array_elements(coalesce(p_data -> 'sections', '[]')) with ordinality x(e, i)
   where i <= 50 and jsonb_typeof(e) = 'object' and jsonb_typeof(e -> 'name') = 'string' and btrim(e ->> 'name') <> '';
  select coalesce(jsonb_agg(jsonb_build_object('name', e ->> 'name', 'at', public.web_time(e ->> 'at')) order by i), '[]'::jsonb)
    into v_actions from jsonb_array_elements(coalesce(p_data -> 'actions', '[]')) with ordinality x(e, i)
   where i <= 50 and jsonb_typeof(e) = 'object'
     and e ->> 'name' in ('Call', 'WhatsApp', 'Email', 'Social link', 'Company profile or catalog', 'Form sent');

  exception when raise_exception then
    if sqlerrm ~ '^(required|invalid|too_long):' then return public.web_refusal(sqlerrm); end if;
    raise;
  end;

  -- sent again: the later picture wins. Time on a page only grows, so an older copy that
  -- arrives late is the one with less of it. Another visitor cannot overwrite the view.
  insert into public.website_page_views as v (company_id, view_id, visit_id, visitor_id, page, language, referrer, utm_source, utm_medium, utm_campaign,
      device, country, started_at, active_seconds, max_scroll_percent, sections, exit_section, left_site, actions)
  values (v_co, v_view, v_visit, v_visitor, v_page, v_lang, v_ref,
      left(nullif(btrim(v_utm ->> 'source'), ''), 100), left(nullif(btrim(v_utm ->> 'medium'), ''), 100), left(nullif(btrim(v_utm ->> 'campaign'), ''), 150),
      v_dev, case when upper(p_country) ~ '^[A-Z]{2}$' and upper(p_country) not in ('XX', 'T1') then upper(p_country) end,
      public.web_time(p_data ->> 'started_at'), public.web_int(p_data -> 'active_seconds', 86400), public.web_int(p_data -> 'max_scroll_percent', 100),
      v_sections, v_exit, coalesce(p_data -> 'left_site' = 'true'::jsonb, false), v_actions)
  on conflict (company_id, view_id) do update
     set active_seconds = excluded.active_seconds, max_scroll_percent = greatest(v.max_scroll_percent, excluded.max_scroll_percent),
         sections = excluded.sections, exit_section = excluded.exit_section, left_site = excluded.left_site, actions = excluded.actions, updated_at = now()
   where v.visitor_id = excluded.visitor_id and v.visit_id = excluded.visit_id
     and excluded.active_seconds >= v.active_seconds and jsonb_array_length(excluded.actions) >= jsonb_array_length(v.actions);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.web_lead_submit(text, text, text, jsonb), public.web_visit_submit(text, text, text, text, jsonb) from public, authenticated;
grant execute on function public.web_lead_submit(text, text, text, jsonb), public.web_visit_submit(text, text, text, text, jsonb) to anon;
-- @chunk
-- ---------------------------------------------------------------- working a website lead
-- Won and Lost mean the same here and in the pipeline: won is certain, lost leaves the board.
create or replace function public.trg_web_lead_status()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.web_status is null then return new; end if;
  if new.stage_id is distinct from old.stage_id and new.web_status is not distinct from old.web_status
     and exists (select 1 from public.crm_stages s where s.id = new.stage_id and s.is_won) then
    new.web_status := 'won';
  end if;
  if new.web_status is distinct from old.web_status then
    if new.web_status = 'won' then new.probability := 100; end if;
    if new.web_status = 'lost' then new.is_active := false;
    elsif old.web_status = 'lost' then new.is_active := true; end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_web_lead_status on public.crm_leads;
create trigger trg_web_lead_status before update on public.crm_leads for each row
  when (new.web_status is not null) execute function public.trg_web_lead_status();

create or replace function public.trg_web_lead_history()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v_who text := case when auth.uid() is null then 'Orbit' else coalesce((select nullif(btrim(full_name), '') from public.profiles where id = auth.uid()),
                          (select split_part(email, '@', 1) from auth.users where id = auth.uid()), 'Someone') end;
        v_what text;
begin
  if new.web_status is distinct from old.web_status then
    insert into public.crm_lead_history(company_id, lead_id, actor, actor_name, what, old_value, new_value)
    values (new.company_id, new.id, auth.uid(), v_who, 'status', old.web_status, new.web_status);
  end if;
  if new.user_id is distinct from old.user_id then
    insert into public.crm_lead_history(company_id, lead_id, actor, actor_name, what, old_value, new_value)
    values (new.company_id, new.id, auth.uid(), v_who, 'assigned',
      (select coalesce(nullif(btrim(p.full_name), ''), split_part(u.email, '@', 1)) from auth.users u left join public.profiles p on p.id = u.id where u.id = old.user_id),
      (select coalesce(nullif(btrim(p.full_name), ''), split_part(u.email, '@', 1)) from auth.users u left join public.profiles p on p.id = u.id where u.id = new.user_id));
  end if;
  if new.stage_id is distinct from old.stage_id then
    insert into public.crm_lead_history(company_id, lead_id, actor, actor_name, what, old_value, new_value)
    values (new.company_id, new.id, auth.uid(), v_who, 'pipeline',
      (select name from public.crm_stages where id = old.stage_id), (select name from public.crm_stages where id = new.stage_id));
  end if;
  -- only that these changed: the old text is not kept, so erasing a person leaves nothing behind
  foreach v_what in array array['notes', 'contact', 'client'] loop
    if (v_what = 'notes' and coalesce(new.notes, '') is distinct from coalesce(old.notes, ''))
       or (v_what = 'client' and new.partner_id is distinct from old.partner_id)
       or (v_what = 'contact' and (coalesce(new.contact_name, ''), coalesce(new.company_name, ''), coalesce(new.email, ''), coalesce(new.phone, ''))
             is distinct from (coalesce(old.contact_name, ''), coalesce(old.company_name, ''), coalesce(old.email, ''), coalesce(old.phone, ''))) then
      insert into public.crm_lead_history(company_id, lead_id, actor, actor_name, what) values (new.company_id, new.id, auth.uid(), v_who, v_what);
    end if;
  end loop;
  return null;
end $$;
drop trigger if exists trg_web_lead_history on public.crm_leads;
create trigger trg_web_lead_history after update on public.crm_leads for each row
  when (new.web_status is not null) execute function public.trg_web_lead_history();
revoke all on function public.trg_web_lead_status(), public.trg_web_lead_history() from public, anon, authenticated;

-- Who is emailed about a new website lead: set by whoever manages the CRM.
create or replace function public.set_website_lead_emails(p_company uuid, p_emails text[])
returns text[] language plpgsql security definer set search_path to 'public' as $$
declare v text[];
begin
  if not public.can_manage_app(p_company, '{crm}'::text[]) then raise exception 'Only someone who manages the CRM can change who is emailed.'; end if;
  select coalesce(array_agg(distinct e), '{}') into v from (select lower(btrim(x)) e from unnest(coalesce(p_emails, '{}')) x) y where e <> '';
  if exists (select 1 from unnest(v) e where e !~ '^[^@\s<>,;"]+@[^@\s<>,;"]+\.[^@\s<>,;".]+$' or length(e) > 254) then raise exception 'One of the email addresses is not valid.'; end if;
  if cardinality(v) > 10 then raise exception 'Choose up to 10 addresses.'; end if;
  update public.website_connections set notify_emails = v where company_id = p_company;
  if not found then raise exception 'This company has no connected website.'; end if;
  return v;
end $$;
revoke all on function public.set_website_lead_emails(uuid, text[]) from public, anon;
grant execute on function public.set_website_lead_emails(uuid, text[]) to authenticated;

-- ---------------------------------------------------------------- the email about a new lead
-- Same shape as the Ask alerts (264): claims what it returns for two minutes, so the
-- instant call and the cron never send one twice.
create or replace function public.web_leads_for_send(p_secret text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare k text; ids uuid[];
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  with c as (
    update public.website_leads w set alert_claimed_at = now(), alert_attempts = alert_attempts + 1
     where w.alert_sent_at is null and w.alert_attempts < 12
       and (w.alert_claimed_at is null or w.alert_claimed_at < now() - make_interval(mins => 2 * greatest(w.alert_attempts, 1)))
       and exists (select 1 from public.website_connections s where s.company_id = w.company_id and cardinality(s.notify_emails) > 0)
    returning w.id)
  select array_agg(id) into ids from c;
  if ids is null then return '[]'::jsonb; end if;
  return (select jsonb_agg(jsonb_build_object('id', w.id, 'lead_id', w.lead_id, 'company', coalesce(nullif(c.profile ->> 'trade_name', ''), c.name),
      'type', w.type, 'name', w.name, 'from_company', w.company, 'email', w.email, 'phone', w.phone, 'message', w.message, 'document', w.document,
      'page_url', w.page_url, 'language', w.language, 'received_at', w.received_at, 'known_client', w.matched_by is not null, 'recipients', to_jsonb(s.notify_emails)) order by w.received_at)
    from public.website_leads w join public.companies c on c.id = w.company_id join public.website_connections s on s.company_id = w.company_id
   where w.id = any(ids));
end $$;
create or replace function public.web_leads_mark(p_secret text, p_sent uuid[], p_failed uuid[], p_error text)
returns int language plpgsql security definer set search_path to 'public' as $$
declare k text; n int;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  update public.website_leads set alert_sent_at = now(), alert_error = null where id = any(coalesce(p_sent, '{}'));
  get diagnostics n = row_count;
  update public.website_leads set alert_error = left(coalesce(p_error, ''), 500) where id = any(coalesce(p_failed, '{}'));
  return n;
end $$;
revoke all on function public.web_leads_for_send(text), public.web_leads_mark(text, uuid[], uuid[], text) from public, authenticated;
grant execute on function public.web_leads_for_send(text), public.web_leads_mark(text, uuid[], uuid[], text) to anon;
-- @chunk
-- ---------------------------------------------------------------- the analytics screen
-- Runs as the person asking, so the table's own rule decides what they see. A visit's
-- country, device, language and source are those of its first page in the period.
create or replace function public.website_analytics(p_company uuid, p_from date, p_to date, p_tz text default 'UTC')
returns jsonb language plpgsql stable set search_path to 'public' as $$
declare t0 timestamptz; t1 timestamptz; tz text := coalesce((select name from pg_timezone_names where name = p_tz limit 1), 'UTC'); r jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 800 then raise exception 'Pick a valid date range.'; end if;
  t0 := p_from::timestamp at time zone tz; t1 := (p_to + 1)::timestamp at time zone tz;
  with v as materialized (
    select *, row_number() over (partition by visit_id order by started_at, received_at, view_id) first_n,
              row_number() over (partition by visit_id order by started_at desc, received_at desc, view_id desc) last_n
      from public.website_page_views where company_id = p_company and started_at >= t0 and started_at < t1),
  own as (select regexp_replace(lower(o), '^https?://(www\.)?', '') h from public.website_connections c, unnest(c.origins) o where c.company_id = p_company),
  f as (select *, coalesce(utm_source, (select nullif(h, '') from (select regexp_replace(lower(substring(referrer from '(?i)^https?://([^/:]+)')), '^www\.', '') h) q
                                         where h not in (select own.h from own)), 'Direct') src from v where first_n = 1),
  s as (select v.page, x ->> 'name' section, (x ->> 'seconds')::int sec, (x ->> 'longest_pause_seconds')::int pause from v, jsonb_array_elements(v.sections) x),
  a as (select v.visit_id, x ->> 'name' nm from v, jsonb_array_elements(v.actions) x)
  select jsonb_build_object(
    'totals', (select jsonb_build_object('visits', count(distinct visit_id), 'visitors', count(distinct visitor_id), 'views', count(*),
                 'seconds_per_visit', coalesce(round(sum(active_seconds)::numeric / nullif(count(distinct visit_id), 0)), 0),
                 'avg_scroll', coalesce(round(avg(max_scroll_percent)), 0), 'actions', (select count(*) from a)) from v),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('d', d, 'visits', n) order by d), '[]') from
               (select g::date d, count(f.visit_id) n from generate_series(p_from::timestamp, p_to::timestamp, '1 day') g
                 left join f on (f.started_at at time zone tz)::date = g::date group by 1) z),
    'pages', (select coalesce(jsonb_agg(to_jsonb(z) order by z.views desc, z.page), '[]') from
               (select page, count(*) views, count(distinct visit_id) visits, round(avg(active_seconds)) avg_seconds, round(avg(max_scroll_percent)) avg_scroll from v group by page order by 2 desc limit 50) z),
    'sections', (select coalesce(jsonb_agg(to_jsonb(z) order by z.avg_seconds desc), '[]') from
               (select page, section, count(*) views, round(avg(sec)) avg_seconds from s group by 1, 2 order by 4 desc limit 50) z),
    'pauses', (select coalesce(jsonb_agg(to_jsonb(z) order by z.avg_pause desc), '[]') from
               (select page, section, count(*) views, round(avg(pause)) avg_pause, max(pause) longest from s where pause > 0 group by 1, 2 order by 4 desc limit 50) z),
    'exits', (select coalesce(jsonb_agg(to_jsonb(z) order by z.visits desc), '[]') from
               (select page, exit_section section, count(*) visits from v where last_n = 1 and left_site group by 1, 2 order by 3 desc limit 50) z),
    'actions', (select coalesce(jsonb_agg(to_jsonb(z) order by z.n desc), '[]') from (select nm label, count(*) n, count(distinct visit_id) visits from a group by 1) z),
    'countries', (select coalesce(jsonb_agg(to_jsonb(z) order by z.n desc), '[]') from (select country label, count(*) n from f group by 1 order by 2 desc limit 50) z),
    'devices', (select coalesce(jsonb_agg(to_jsonb(z) order by z.n desc), '[]') from (select device label, count(*) n from f group by 1) z),
    'languages', (select coalesce(jsonb_agg(to_jsonb(z) order by z.n desc), '[]') from (select language label, count(*) n from f group by 1) z),
    'sources', (select coalesce(jsonb_agg(to_jsonb(z) order by z.n desc), '[]') from (select src label, count(*) n from f group by 1 order by 2 desc limit 50) z)
  ) into r;
  return r;
end $$;
revoke all on function public.website_analytics(uuid, date, date, text) from public, anon;
grant execute on function public.website_analytics(uuid, date, date, text) to authenticated;

-- ---------------------------------------------------------------- privacy requests reach website leads
-- What a person sent is found by their email wherever Orbit looks for it.
do $do$
declare d text;
begin
  select pg_get_functiondef('public.gdpr_erase(uuid, text, uuid)'::regprocedure) into d;
  if d not like '%website_leads%' then
    if position('  for m in select * from public.privacy_email_map() loop' in d) = 0 then raise exception 'gdpr_erase changed: add website_leads by hand'; end if;
    d := replace(d, '  for m in select * from public.privacy_email_map() loop',
$x$  -- what they sent from a connected website
  update public.website_leads w
     set name = tomb, company = null, email = null, phone = null, message = null, page_url = null
   where w.company_id = p_company and ((em is not null and lower(w.email) = lower(em)) or (p_kind = 'lead' and w.lead_id = p_id));
  get diagnostics n = row_count;
  if n > 0 then
    touched := touched || jsonb_build_object('website_leads', n);
    update public.crm_leads l set name = tomb, contact_name = tomb, company_name = null, email = null, phone = null, notes = null
      from public.website_leads w where w.lead_id = l.id and w.company_id = p_company and w.name = tomb and l.contact_name is distinct from tomb;
  end if;

  for m in select * from public.privacy_email_map() loop$x$);
    execute d;
  end if;
  select pg_get_functiondef('public.gdpr_export(uuid, text, uuid)'::regprocedure) into d;
  if d not like '%website_leads%' then
    if position('  if p_kind = ''partner'' then' || E'\n    out := ' in d) = 0 then raise exception 'gdpr_export changed: add website_leads by hand'; end if;
    d := replace(d, '  if p_kind = ''partner'' then' || E'\n    out := ',
$x$  -- what they sent from a connected website
  select coalesce(jsonb_agg(to_jsonb(w) order by w.received_at), '[]'::jsonb), count(*) into part, n
    from public.website_leads w
   where w.company_id = p_company and ((em is not null and lower(w.email) = lower(em)) or (p_kind = 'lead' and w.lead_id = p_id));
  if n > 0 then
    out := jsonb_set(out, '{records,website_leads}', part, true);
    total := total + n;
  end if;

  if p_kind = 'partner' then
    out := $x$);
    execute d;
  end if;
end $do$;

-- ---------------------------------------------------------------- housekeeping
create or replace function public.website_prune()
returns void language sql security definer set search_path to 'public' as $$
  delete from public.website_page_views where started_at < now() - interval '24 months';
  delete from public.website_intake_hits where slot < now() - interval '1 day';
$$;
revoke all on function public.website_prune() from public, anon, authenticated;
select cron.schedule('website-prune', '50 3 * * *', $$select public.website_prune()$$);
select cron.schedule('web-lead-emails', '*/2 * * * *', $$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/send-web-leads',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{}'::jsonb)
  where exists (select 1 from public.website_leads where alert_sent_at is null and alert_attempts < 12) $$);

-- ALGECO S.A.R.L: algecoltd.com. Who is emailed is set in CRM > Website leads.
insert into public.website_connections (company_id, origins)
select id, array['https://www.algecoltd.com', 'https://algecoltd.com'] from public.companies where id = 'a12b6b6c-e821-4b7e-8c64-2504c2c807e1'
on conflict (company_id) do nothing;

select 'website leads and visits ready' as done;

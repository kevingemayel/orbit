-- 266: application forms that fill the Applicants pipeline directly
-- ---------------------------------------------------------------------------
-- A company describes its job application form once in Orbit (Recruitment >
-- Application forms): sections, questions, help text, choices, required flags,
-- "show this question only when ..." rules and file uploads (CV). Any website
-- renders that form with /js/orbit-apply.js (or the hosted page /apply) and the
-- answers land in public.applicants as a new applicant, CV attached.
--
-- Public side, same pattern as careers/book/rsvp: anon calls SECURITY DEFINER
-- functions only; the tables stay company-scoped under RLS.
--   applicant_form_public(company, key) -> the published form + an upload ticket
--   applicant_submit(company, key, ticket, answers, hp) -> creates the applicant
-- A visitor may upload files only into <org>/applicant/<ticket>/ while that
-- ticket is fresh and unused (storage policy att_applicant_upload).
-- Spam: honeypot, a minimum fill time, per-email and per-company rate limits,
-- size and type caps, and the server re-checks every rule the browser checks.
-- Safe to re-run.
-- ---------------------------------------------------------------------------

create table if not exists public.applicant_forms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  key text not null default 'apply',
  title text not null default 'Job application',
  intro text,
  thanks text,
  questions jsonb not null default '[]'::jsonb,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz
);
create unique index if not exists applicant_forms_key_uq on public.applicant_forms(company_id, lower(key));
alter table public.applicant_forms enable row level security;
drop policy if exists applicant_forms_r on public.applicant_forms;
create policy applicant_forms_r on public.applicant_forms for select
  using (company_id in (select public.my_view_company_ids('{recruitment,employees}'::text[])));
drop policy if exists applicant_forms_w on public.applicant_forms;
create policy applicant_forms_w on public.applicant_forms for all
  using (public.can_write_app(company_id, '{recruitment,employees}'::text[]))
  with check (public.can_write_app(company_id, '{recruitment,employees}'::text[]));

alter table public.applicants add column if not exists answers jsonb not null default '{}'::jsonb;
alter table public.applicants add column if not exists form_id uuid references public.applicant_forms(id) on delete set null;
alter table public.applicants add column if not exists position text;
alter table public.applicants add column if not exists submitted_at timestamptz;
create index if not exists applicants_company_created_idx on public.applicants(company_id, created_at desc);
create index if not exists applicants_company_email_idx on public.applicants(company_id, lower(email));

-- one row per form opened on a website; its id becomes the applicant's id
create table if not exists public.applicant_tickets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  org_id uuid not null,
  form_id uuid not null references public.applicant_forms(id) on delete cascade,
  created_at timestamptz not null default now(),
  used_at timestamptz
);
create index if not exists applicant_tickets_created_idx on public.applicant_tickets(created_at);
alter table public.applicant_tickets enable row level security;   -- no policies: functions only

-- ---------------------------------------------------------------------------
-- the published form, as a website needs it, with a fresh upload ticket
-- ---------------------------------------------------------------------------
create or replace function public.applicant_form_public(p_company uuid, p_key text default 'apply')
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare f public.applicant_forms; v_org uuid; v_t uuid; v_name text;
begin
  select * into f from public.applicant_forms
   where company_id = p_company and lower(key) = lower(coalesce(nullif(btrim(p_key), ''), 'apply')) and is_published;
  if f.id is null then return jsonb_build_object('ok', false, 'error', 'This application form is not available.'); end if;
  select c.org_id, coalesce(nullif(c.profile->>'trade_name', ''), c.name) into v_org, v_name from public.companies c where c.id = p_company;
  -- forget tickets nobody used within a day (their uploads are never linked)
  delete from public.applicant_tickets where used_at is null and created_at < now() - interval '1 day';
  insert into public.applicant_tickets(company_id, org_id, form_id) values (p_company, v_org, f.id) returning id into v_t;
  return jsonb_build_object('ok', true, 'company', v_name, 'title', f.title, 'intro', f.intro, 'thanks', f.thanks,
    'questions', f.questions, 'ticket', v_t, 'upload_prefix', v_org::text || '/applicant/' || v_t::text || '/');
end $function$;

-- may this visitor put a file at this storage path? (used by the storage policy)
create or replace function public.applicant_upload_ok(p_name text)
returns boolean
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare p text[] := string_to_array(coalesce(p_name, ''), '/'); n int;
begin
  if array_length(p, 1) <> 4 or p[2] <> 'applicant' then return false; end if;
  if p[1] !~* '^[0-9a-f-]{36}$' or p[3] !~* '^[0-9a-f-]{36}$' then return false; end if;
  if not exists (select 1 from public.applicant_tickets t
                  where t.id = p[3]::uuid and t.org_id = p[1]::uuid and t.used_at is null
                    and t.created_at > now() - interval '1 day') then return false; end if;
  select count(*) into n from storage.objects o where o.bucket_id = 'attachments' and o.name like p[1] || '/applicant/' || p[3] || '/%';
  return n < 10;
end $function$;
revoke all on function public.applicant_upload_ok(text) from public;
grant execute on function public.applicant_upload_ok(text) to anon, authenticated;

drop policy if exists att_applicant_upload on storage.objects;
create policy att_applicant_upload on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'attachments' and public.applicant_upload_ok(name));

-- ---------------------------------------------------------------------------
-- a question is shown when it has no rule, or the answer it depends on matches
-- ---------------------------------------------------------------------------
create or replace function public.applicant_q_visible(p_q jsonb, p_answers jsonb, p_questions jsonb)
returns boolean
language plpgsql
immutable
set search_path to 'public'
as $function$
declare r jsonb := p_q->'show_if'; dep jsonb; v jsonb; want jsonb;
begin
  if r is null or jsonb_typeof(r) <> 'object' or coalesce(r->>'q', '') = '' then return true; end if;
  select q into dep from jsonb_array_elements(p_questions) q where q->>'id' = r->>'q' limit 1;
  -- the question it depends on must itself be visible
  if dep is not null and dep->'show_if' is not null and dep->'show_if'->>'q' is distinct from p_q->>'id'
     and not public.applicant_q_visible(dep, p_answers, p_questions) then return false; end if;
  v := p_answers->(r->>'q'); want := coalesce(r->'in', '[]'::jsonb);
  if v is null then return false; end if;
  if jsonb_typeof(v) = 'array' then
    return exists (select 1 from jsonb_array_elements_text(v) a where want ? a);
  end if;
  return want ? (v#>>'{}');
end $function$;

-- ---------------------------------------------------------------------------
-- the visitor presses Submit
-- ---------------------------------------------------------------------------
create or replace function public.applicant_submit(p_company uuid, p_key text, p_ticket uuid, p_answers jsonb, p_hp text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  f public.applicant_forms; t public.applicant_tickets; q jsonb; qid text; typ text; v jsonb; s text; lbl text;
  a jsonb := '{}'::jsonb; files jsonb; o record; nfiles int; accept text[]; maxmb numeric;
  v_sec_on boolean := true;
  v_name text; v_first text; v_last text; v_email text; v_phone text; v_pos text; v_job uuid; v_notes text := '';
begin
  if coalesce(btrim(p_hp), '') <> '' then return jsonb_build_object('ok', true); end if;   -- bots fill the hidden field
  select * into f from public.applicant_forms
   where company_id = p_company and lower(key) = lower(coalesce(nullif(btrim(p_key), ''), 'apply')) and is_published;
  if f.id is null then return jsonb_build_object('ok', false, 'error', 'This application form is no longer open.'); end if;
  select * into t from public.applicant_tickets where id = p_ticket and company_id = p_company and form_id = f.id for update;
  if t.id is null or t.created_at < now() - interval '1 day' then
    return jsonb_build_object('ok', false, 'error', 'This page has expired. Please reload it and submit again.');
  end if;
  if t.used_at is not null then return jsonb_build_object('ok', false, 'error', 'This application was already sent.'); end if;
  if now() - t.created_at < interval '5 seconds' then
    return jsonb_build_object('ok', false, 'error', 'Please take a moment to complete the form.');
  end if;
  if (select count(*) from public.applicants where company_id = p_company and source = 'Website' and created_at > now() - interval '1 hour') >= 120 then
    return jsonb_build_object('ok', false, 'error', 'We are receiving too many applications right now. Please try again in an hour.');
  end if;
  if p_answers is null or jsonb_typeof(p_answers) <> 'object' then p_answers := '{}'::jsonb; end if;
  if length(p_answers::text) > 60000 then return jsonb_build_object('ok', false, 'error', 'The application is too long.'); end if;

  for q in select * from jsonb_array_elements(f.questions) loop
    qid := q->>'id'; typ := coalesce(q->>'type', 'text'); lbl := coalesce(q->>'label', qid);
    if typ = 'section' then v_sec_on := public.applicant_q_visible(q, p_answers, f.questions); continue; end if;
    if qid is null or not v_sec_on then continue; end if;
    if not public.applicant_q_visible(q, p_answers, f.questions) then continue; end if;

    if typ = 'file' then
      accept := coalesce((select array_agg(lower(btrim(x))) from unnest(string_to_array(coalesce(q->>'accept', 'pdf,doc,docx'), ',')) x), array['pdf','doc','docx']);
      maxmb := coalesce(nullif(q->>'max_mb', '')::numeric, 10);
      files := '[]'::jsonb; nfiles := 0;
      for o in select name, (metadata->>'size')::bigint sz, metadata->>'mimetype' mime from storage.objects
                where bucket_id = 'attachments' and name like t.org_id::text || '/applicant/' || t.id::text || '/' || qid || '-%' order by created_at loop
        if lower(regexp_replace(o.name, '^.*\.', '')) = any(accept) and coalesce(o.sz, 0) <= maxmb * 1048576 then
          nfiles := nfiles + 1;
          files := files || jsonb_build_array(regexp_replace(o.name, '^.*/' || qid || '-', ''));
          insert into public.media(org_id, company_id, entity, entity_id, path, kind, mime, caption, bytes)
          values (t.org_id, p_company, 'applicant', t.id, o.name,
                  case when o.mime like 'image/%' then 'image' when o.mime = 'application/pdf' then 'pdf' else 'file' end,
                  o.mime, lbl, o.sz);
        end if;
      end loop;
      if nfiles = 0 and coalesce((q->>'required')::boolean, false) then
        raise exception using message = 'need:' || lbl;
      end if;
      if nfiles > 0 then a := a || jsonb_build_object(qid, files); end if;
      continue;
    end if;

    v := p_answers->qid;
    if v is not null and jsonb_typeof(v) = 'array' then
      v := (select coalesce(jsonb_agg(left(btrim(x), 300)), '[]'::jsonb) from jsonb_array_elements_text(v) x where btrim(x) <> '');
      if jsonb_array_length(v) = 0 then v := null; end if;
    elsif v is not null then
      s := btrim(v#>>'{}');
      if s = '' then v := null; else v := to_jsonb(left(s, case when typ = 'textarea' then 8000 else 500 end)); end if;
    end if;
    if v is null then
      if coalesce((q->>'required')::boolean, false) then raise exception using message = 'need:' || lbl; end if;
      continue;
    end if;
    s := v#>>'{}';
    if typ = 'email' and s !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception using message = 'bad:' || lbl; end if;
    if typ = 'number' then
      if s !~ '^-?[0-9]+(\.[0-9]+)?$' then raise exception using message = 'bad:' || lbl; end if;
      if q ? 'min' and s::numeric < (q->>'min')::numeric then raise exception using message = 'bad:' || lbl; end if;
      if q ? 'max' and s::numeric > (q->>'max')::numeric then raise exception using message = 'bad:' || lbl; end if;
    end if;
    if typ = 'date' and s !~ '^\d{4}-\d{2}-\d{2}$' then raise exception using message = 'bad:' || lbl; end if;
    if typ in ('choice', 'dropdown') and not coalesce((q->>'other')::boolean, false)
       and not coalesce(q->'options', '[]'::jsonb) ? s then raise exception using message = 'bad:' || lbl; end if;
    if typ = 'multi' and not coalesce((q->>'other')::boolean, false)
       and exists (select 1 from jsonb_array_elements_text(v) x where not coalesce(q->'options', '[]'::jsonb) ? x) then
      raise exception using message = 'bad:' || lbl;
    end if;
    a := a || jsonb_build_object(qid, v);
    case q->>'maps'
      when 'name' then v_name := s;
      when 'first_name' then v_first := s;
      when 'last_name' then v_last := s;
      when 'email' then v_email := lower(s);
      when 'phone' then v_phone := s;
      when 'position' then v_pos := case when jsonb_typeof(v) = 'array' then (select string_agg(x, ', ') from jsonb_array_elements_text(v) x) else s end;
      else null;
    end case;
  end loop;

  v_name := coalesce(v_name, nullif(btrim(concat_ws(' ', v_first, v_last)), ''), v_email, 'Website applicant');
  if v_email is not null and exists (select 1 from public.applicants where company_id = p_company and lower(email) = v_email and created_at > now() - interval '10 minutes') then
    return jsonb_build_object('ok', false, 'error', 'We already received an application from this email a few minutes ago.');
  end if;
  if v_pos is not null then
    select j.id into v_job from public.hr_jobs j where j.company_id = p_company and lower(j.name) = lower(split_part(v_pos, ',', 1)) limit 1;
  end if;

  insert into public.applicants(id, company_id, name, email, phone, job_id, position, stage, source, applied_date, answers, form_id, submitted_at, notes)
  values (t.id, p_company, left(v_name, 200), v_email, v_phone, v_job, v_pos, 'new', 'Website', current_date, a, f.id, now(), null);
  update public.applicant_tickets set used_at = now() where id = t.id;
  return jsonb_build_object('ok', true, 'thanks', f.thanks);
exception
  when raise_exception then
    if sqlerrm like 'need:%' then return jsonb_build_object('ok', false, 'error', 'Please answer: ' || substr(sqlerrm, 6), 'field', substr(sqlerrm, 6)); end if;
    if sqlerrm like 'bad:%' then return jsonb_build_object('ok', false, 'error', 'Please check your answer to: ' || substr(sqlerrm, 5), 'field', substr(sqlerrm, 5)); end if;
    raise;
end $function$;

revoke all on function public.applicant_form_public(uuid, text) from public;
revoke all on function public.applicant_submit(uuid, text, uuid, jsonb, text) from public;
revoke all on function public.applicant_q_visible(jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.applicant_form_public(uuid, text) to anon, authenticated;
grant execute on function public.applicant_submit(uuid, text, uuid, jsonb, text) to anon, authenticated;
grant execute on function public.applicant_q_visible(jsonb, jsonb, jsonb) to authenticated;

-- the careers embed (job_apply) also feeds the Applicants pipeline now
create or replace function public.job_apply(p_company uuid, p_job uuid, p_data jsonb)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_id uuid; v_title text; v_hr uuid;
begin
  if p_job is not null and not exists (
    select 1 from public.job_postings where id = p_job and company_id = p_company and is_published = true and coalesce(is_active, true)
  ) then
    raise exception 'unknown job';
  end if;
  insert into public.job_applications(company_id, job_id, name, email, phone, cv_url, message, data)
  values (p_company, p_job,
          nullif(p_data->>'name',''), nullif(p_data->>'email',''), nullif(p_data->>'phone',''),
          nullif(p_data->>'cv_url',''), nullif(p_data->>'message',''), coalesce(p_data,'{}'::jsonb))
  returning id into v_id;
  begin
    select title into v_title from public.job_postings where id = p_job;
    select id into v_hr from public.hr_jobs where company_id = p_company and lower(name) = lower(v_title) limit 1;
    insert into public.applicants(company_id, name, email, phone, job_id, position, stage, source, applied_date, cv_link, notes, submitted_at)
    values (p_company, coalesce(nullif(btrim(p_data->>'name'), ''), nullif(p_data->>'email', ''), 'Website applicant'),
            nullif(lower(btrim(p_data->>'email')), ''), nullif(p_data->>'phone', ''), v_hr, v_title, 'new', 'Careers page', current_date,
            nullif(p_data->>'cv_url', ''), nullif(p_data->>'message', ''), now());
  exception when others then null;   -- the application itself is already safe in job_applications
  end;
  return v_id;
end $function$;

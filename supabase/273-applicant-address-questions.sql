-- 273: address questions on application forms, and retired questions
-- * type "address": the careers form asks country, state and city from lists
--   (orbit.spacework.ai/geo, built from the ODbL countries-states-cities database
--   and GeoNames for Lebanon) then street, building and floor. The answer is kept
--   as one object {country, iso, state, city, street, building, floor, lat, lng}.
-- * a question with "retired": true is no longer asked (left out of the public
--   form and of the checks on submit) but stays on the form, so old answers keep
--   their column and their score.
-- * scoring: on an address, "in" matches the country, state or city, and
--   "near": {lat, lng, km} gives the points when the city is within km of a place.
-- Additive: functions only, no table changes.

CREATE OR REPLACE FUNCTION public.applicant_form_questions(p_company uuid, p_questions jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with open_jobs as (
    select coalesce(jsonb_agg(title order by sort nulls last, title), '[]'::jsonb) o
      from (select distinct on (lower(btrim(title))) btrim(title) title, sort from public.job_postings
             where company_id = p_company and is_published and coalesce(is_active, true) and btrim(coalesce(title, '')) <> ''
             order by lower(btrim(title)), sort nulls last) t
  )
  select coalesce(jsonb_agg(case when q->>'options_from' = 'openings' and jsonb_array_length((select o from open_jobs)) > 0
                                  then q || jsonb_build_object('options', (select o from open_jobs)) else q end order by n), '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) with ordinality as x(q, n)
   where not coalesce((q->>'retired')::boolean, false)
$function$;

CREATE OR REPLACE FUNCTION public.applicant_submit(p_company uuid, p_key text, p_ticket uuid, p_answers jsonb, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- a question that lists the open positions checks the answer against today's list
  f.questions := public.applicant_form_questions(p_company, f.questions);
  if length(p_answers::text) > 60000 then return jsonb_build_object('ok', false, 'error', 'The application is too long.'); end if;

  for q in select * from jsonb_array_elements(f.questions) loop
    qid := q->>'id'; typ := coalesce(q->>'type', 'text'); lbl := coalesce(q->>'label', qid);
    if typ = 'section' then v_sec_on := public.applicant_q_visible(q, p_answers, f.questions); continue; end if;
    if qid is null or not v_sec_on then continue; end if;
    if not public.applicant_q_visible(q, p_answers, f.questions) then continue; end if;

    if typ = 'address' then
      -- country, state, city, street, building, floor (+ the city's coordinates when picked from the list)
      v := p_answers->qid;
      if v is not null and jsonb_typeof(v) = 'object' then
        v := (select coalesce(jsonb_object_agg(e.k, case when e.k in ('lat', 'lng') then to_jsonb(round((e.val#>>'{}')::numeric, 4))
                                                        else to_jsonb(left(btrim(e.val#>>'{}'), 200)) end), '{}'::jsonb)
                from jsonb_each(v) e(k, val)
               where e.k in ('country', 'iso', 'state', 'city', 'street', 'building', 'floor', 'lat', 'lng')
                 and jsonb_typeof(e.val) in ('string', 'number') and btrim(e.val#>>'{}') <> ''
                 and (e.k not in ('lat', 'lng') or (e.val#>>'{}') ~ '^-?[0-9]{1,3}(\.[0-9]+)?$'));
        if v = '{}'::jsonb then v := null; end if;
      else v := null; end if;
      if coalesce((q->>'required')::boolean, false) and (v is null or not (v ? 'country') or not (v ? 'city')) then
        raise exception using message = 'need:' || lbl;
      end if;
      if v is not null then a := a || jsonb_build_object(qid, v); end if;
      continue;
    end if;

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

CREATE OR REPLACE FUNCTION public.applicant_score(p_questions jsonb, p_base numeric, p_answers jsonb)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare q jsonb; r jsonb; v jsonb; s text; n numeric; tot numeric := coalesce(p_base, 0); d date;
begin
  for q in select * from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) loop
    r := q->'score';
    if r is null or jsonb_typeof(r) <> 'object' or coalesce((r->>'points')::numeric, 0) = 0 then continue; end if;
    v := p_answers->(q->>'id');
    if v is null then continue; end if;
    if jsonb_typeof(v) = 'object' then
      -- an address: 'in' matches its country, state or city; 'near' gives the points within km of a place
      if r ? 'in' and (r->'in' ? coalesce(v->>'city', '') or r->'in' ? coalesce(v->>'state', '') or r->'in' ? coalesce(v->>'country', '')) then
        tot := tot + (r->>'points')::numeric;
      elsif r ? 'near' and (v->>'lat') ~ '^-?[0-9.]+$' and (v->>'lng') ~ '^-?[0-9.]+$'
        and 6371 * 2 * asin(sqrt(power(sin(radians((v->>'lat')::float8 - (r->'near'->>'lat')::float8) / 2), 2)
              + cos(radians((r->'near'->>'lat')::float8)) * cos(radians((v->>'lat')::float8))
              * power(sin(radians((v->>'lng')::float8 - (r->'near'->>'lng')::float8) / 2), 2)))
            <= coalesce((r->'near'->>'km')::float8, 0) then
        tot := tot + (r->>'points')::numeric;
      end if;
      continue;
    end if;
    if r ? 'in' then
      if (jsonb_typeof(v) = 'array' and exists (select 1 from jsonb_array_elements_text(v) a where r->'in' ? btrim(a)))
         or (jsonb_typeof(v) <> 'array' and r->'in' ? btrim(v#>>'{}')) then
        tot := tot + (r->>'points')::numeric;
      end if;
      continue;
    end if;
    s := regexp_replace(coalesce(v#>>'{}', ''), '[^0-9.\-]', '', 'g');
    if r ? 'age_lt' then
      begin d := (v#>>'{}')::date; exception when others then d := null; end;
      if d is not null and extract(year from age(current_date, d)) < (r->>'age_lt')::numeric then tot := tot + (r->>'points')::numeric; end if;
      continue;
    end if;
    if s !~ '^-?[0-9]+(\.[0-9]+)?$' then continue; end if;
    n := s::numeric;
    if (r ? 'lt' and n < (r->>'lt')::numeric) or (r ? 'gt' and n > (r->>'gt')::numeric) then tot := tot + (r->>'points')::numeric; end if;
  end loop;
  return tot;
end $function$;

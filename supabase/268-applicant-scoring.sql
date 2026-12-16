-- 268: automatic applicant score from the application form's own rules
-- ---------------------------------------------------------------------------
-- A form can give points per answer (question.score) plus fixed points for
-- everyone (applicant_forms.base_points). Rules, all optional, per question:
--   {"points": 2, "in": ["A","B"]}   answer (or any picked answer) is one of these
--   {"points": 4, "lt": 851}         number answer below this
--   {"points": 1, "gt": 5}           number answer above this
--   {"points": 2, "age_lt": 35}      date answer (birth date) gives an age below this
-- The total is kept on applicants.score; the star rating is score / 2 rounded
-- (capped 0..5) when the form's points add up to 10, else scaled to 5.
-- Every website application is scored on arrival; recompute_applicant_scores(form)
-- re-scores everyone who used that form (used after the rules change).
-- ---------------------------------------------------------------------------
alter table public.applicant_forms add column if not exists base_points numeric not null default 0;
alter table public.applicants add column if not exists score numeric;

create or replace function public.applicant_score(p_questions jsonb, p_base numeric, p_answers jsonb)
returns numeric
language plpgsql
stable
set search_path to 'public'
as $function$
declare q jsonb; r jsonb; v jsonb; s text; n numeric; tot numeric := coalesce(p_base, 0); d date;
begin
  for q in select * from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) loop
    r := q->'score';
    if r is null or jsonb_typeof(r) <> 'object' or coalesce((r->>'points')::numeric, 0) = 0 then continue; end if;
    v := p_answers->(q->>'id');
    if v is null then continue; end if;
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

-- the most a form can give, to turn a score into stars
create or replace function public.applicant_score_max(p_questions jsonb, p_base numeric)
returns numeric
language sql
immutable
set search_path to 'public'
as $function$
  select coalesce(p_base, 0) + coalesce(sum(greatest(0, (q->'score'->>'points')::numeric)), 0)
    from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) q where q->'score' ? 'points'
$function$;

create or replace function public.applicant_stars(p_score numeric, p_max numeric)
returns int
language sql
immutable
set search_path to 'public'
as $function$
  select case when p_score is null or coalesce(p_max, 0) <= 0 then null
              else least(5, greatest(0, round(p_score * 5 / p_max)))::int end
$function$;

-- score and rate whoever used a form; rating follows the score
create or replace function public.recompute_applicant_scores(p_form uuid)
returns int
language plpgsql
security invoker
set search_path to 'public'
as $function$
declare f public.applicant_forms; n int; mx numeric;
begin
  select * into f from public.applicant_forms where id = p_form;
  if f.id is null then return 0; end if;
  mx := public.applicant_score_max(f.questions, f.base_points);
  if mx <= f.base_points then
    update public.applicants set score = null where form_id = f.id and score is not null;
    return 0;
  end if;
  update public.applicants a
     set score = public.applicant_score(f.questions, f.base_points, a.answers)
   where a.form_id = f.id;
  update public.applicants a set rating = public.applicant_stars(a.score, mx) where a.form_id = f.id and a.score is not null;
  get diagnostics n = row_count;
  return n;
end $function$;
revoke all on function public.recompute_applicant_scores(uuid) from public, anon;
grant execute on function public.recompute_applicant_scores(uuid) to authenticated;

-- score on arrival: website applications (applicant_submit sets form_id and answers)
create or replace function public.applicants_autoscore()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare f public.applicant_forms; mx numeric;
begin
  if new.form_id is null or (tg_op = 'UPDATE' and new.answers is not distinct from old.answers and new.form_id is not distinct from old.form_id) then return new; end if;
  select * into f from public.applicant_forms where id = new.form_id;
  mx := public.applicant_score_max(f.questions, f.base_points);
  if f.id is null or mx <= f.base_points then return new; end if;
  new.score := public.applicant_score(f.questions, f.base_points, new.answers);
  if coalesce(new.rating, 0) = 0 then new.rating := public.applicant_stars(new.score, mx); end if;
  return new;
end $function$;
drop trigger if exists trg_applicants_autoscore on public.applicants;
create trigger trg_applicants_autoscore before insert or update of answers, form_id on public.applicants
  for each row execute function public.applicants_autoscore();

-- ============================================================================
-- 294-submittal-revisions.sql  -  one submittal, many revisions, in a chain.
--
-- "New revision" made a brand-new submittal with a new number and no tie to the
-- one it replaced, so the history of a drawing (R00 code C, R01 code B, R02
-- code A) was scattered over unrelated rows. A revision sent by email (the
-- Sahab calculation note went out as REV.03) was not recorded at all.
--
-- Now:
--   * submittals.supersedes_id: each revision points to the one it replaces,
--     and keeps the same number (ALG-SUB/0008 R03 -> ALG-SUB/0008 R04).
--   * submittal_revisions(id): the whole chain, oldest first, for the form.
--   * email_capture_submittal_rev = autolink step 20: an email we send whose
--     subject carries a submittal's own reference (or a consultant's number
--     that only one current submittal has) with a higher revision ("REV.04",
--     "R04", "Rev 4") records that revision: submitted on the email's date,
--     the email linked, the previous one marked superseded.
-- Safe to re-run.
-- ============================================================================

alter table public.submittals add column if not exists supersedes_id uuid references public.submittals(id) on delete set null;
create index if not exists submittals_supersedes on public.submittals (supersedes_id);

-- the number in a revision label: R03 -> 3, 01 -> 1, REV.4 -> 4; letters (A, B) have none
create or replace function public.submittal_rev_no(r text) returns int
  language sql immutable as $fn$
  select nullif(substring(coalesce(r, '') from '([0-9]{1,3})\s*$'), '')::int
$fn$;

-- the label of revision n written like the previous one: R03 -> R04, 01 -> 02, A -> R01
create or replace function public.submittal_rev_label(prev text, n int) returns text
  language sql immutable as $fn$
  select case when coalesce(prev, '') ~ '[0-9]+\s*$'
    then regexp_replace(prev, '[0-9]+(\s*)$', lpad(n::text, greatest(length(substring(prev from '([0-9]+)\s*$')), 1), '0') || '\1')
    else 'R' || lpad(n::text, 2, '0') end
$fn$;

-- every revision of a submittal's chain, oldest first
create or replace function public.submittal_revisions(p_id uuid) returns setof public.submittals
  language sql stable security invoker set search_path = public as $fn$
  with recursive up as (
    select s.*, 0 depth from public.submittals s where s.id = p_id
    union all
    select p.*, up.depth + 1 from public.submittals p join up on p.id = up.supersedes_id where up.depth < 50
  ), root as (
    select id from up order by depth desc limit 1
  ), down as (
    select s.*, 0 depth from public.submittals s where s.id = (select id from root)
    union all
    select c.*, down.depth + 1 from public.submittals c join down on c.supersedes_id = down.id where down.depth < 50
  )
  select id, company_id, project_id, number, title, doc_type, revision, status, consultant, ref, submitted_date,
         response_date, due_date, notes, created_at, response_code, client_ref, response_ref, response_comments,
         reviewer, resubmit_due, email_id, updated_at, supersedes_id
    from down order by depth
$fn$;
grant execute on function public.submittal_revisions(uuid) to authenticated;

-- step 20: a revision we send by email
create or replace function public.email_capture_submittal_rev(p_email uuid) returns uuid
  language plpgsql security definer set search_path = public as $fn$
declare e public.email_messages; oid uuid; subj text; n int; s public.submittals; cnt int; nid uuid; own boolean;
begin
  select * into e from public.email_messages where id = p_email;
  if not found then return null; end if;
  own := e.direction = 'out' or lower(split_part(coalesce(e.from_email, ''), '@', 2)) = lower(split_part(coalesce(e.mailbox, ''), '@', 2));
  if not own or coalesce(e.subject, '') ~* '^\s*(re|aw|tr|antw)\s*:' then return null; end if;
  subj := upper(e.subject);
  n := nullif(substring(subj from '(?:\mREV(?:ISION)?\.?\s*|\mR)0*([0-9]{1,3})\M'), '')::int;
  if n is null then return null; end if;
  select org_id into oid from public.companies where id = e.company_id;
  -- the current revision (nothing supersedes it) that the subject names
  select count(*), (array_agg(x.id))[1] into cnt, nid
    from public.submittals x join public.companies c on c.id = x.company_id
   where c.org_id = oid and x.status <> 'superseded'
     and not exists (select 1 from public.submittals y where y.supersedes_id = x.id)
     and ((length(public.submittal_base_ref(x.ref)) >= 8 and strpos(subj, public.submittal_base_ref(x.ref)) > 0)
       or (length(x.client_ref) >= 6 and strpos(subj, upper(x.client_ref)) > 0
           and (select count(*) from public.submittals z join public.companies cz on cz.id = z.company_id
                 where cz.org_id = oid and upper(z.client_ref) = upper(x.client_ref) and z.status <> 'superseded') = 1));
  if cnt <> 1 then return null; end if;
  select * into s from public.submittals where id = nid;
  if coalesce(public.submittal_rev_no(s.revision), -1) >= n then return null; end if;
  -- the same email seen twice (two folders) records the revision once
  if exists (select 1 from public.submittals where supersedes_id = s.id) then return null; end if;

  insert into public.submittals(company_id, project_id, number, title, doc_type, revision, status, consultant, ref,
         submitted_date, due_date, client_ref, reviewer, email_id, supersedes_id, notes)
  values (s.company_id, s.project_id, s.number,
          regexp_replace(s.title, '(REV\.?\s*|\mR)0*[0-9]{1,3}\M', '\1' || lpad(n::text, 2, '0'), 'i'),
          s.doc_type, public.submittal_rev_label(s.revision, n), 'submitted', s.consultant,
          case when s.ref ~* '[-_ ]?R(EV)?[-_. ]?\d{1,3}$' then regexp_replace(s.ref, '\d{1,3}$', lpad(n::text, 2, '0')) else s.ref end,
          coalesce(e.sent_at::date, current_date), (coalesce(e.sent_at::date, current_date) + 14), s.client_ref, s.reviewer, e.id, s.id,
          'Sent by email "' || left(coalesce(e.subject, ''), 150) || '" of ' || to_char(e.sent_at, 'DD Mon YYYY') || '.' ||
            case when s.response_comments is not null then E'\nComments to address (previous revision): ' || s.response_comments else '' end)
  returning id into nid;
  update public.submittals set status = 'superseded' where id = s.id;
  insert into public.email_links(email_id, company_id, entity, entity_id, reason)
  values (e.id, e.company_id, 'submittal', nid, 'Submittal ' || coalesce(s.ref, s.number) || ' revision ' || n)
  on conflict do nothing;
  return nid;
end $fn$;
revoke all on function public.email_capture_submittal_rev(uuid) from public, anon;

do $patch$
declare src text;
begin
  src := pg_get_functiondef('public.email_autolink_more(uuid)'::regprocedure);
  if position('email_capture_submittal_rev' in src) = 0 then
    src := replace(src, '  -- 18. the conversation', '  -- 20. a submittal revision we send by email (294)
  perform public.email_capture_submittal_rev(e.id);

  -- 18. the conversation');
    execute src;
  end if;
end $patch$;

-- @chunk
-- the mail already in Orbit
select count(public.email_capture_submittal_rev(e.id)) from (
  select id from public.email_messages
   where (direction = 'out' or lower(split_part(from_email, '@', 2)) = lower(split_part(mailbox, '@', 2)))
     and subject ~* '(\mREV|\mR[0-9])' order by sent_at) e;

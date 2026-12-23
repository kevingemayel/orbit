-- 304: employee numbers that follow the company's own numbering, and a live time clock
--
-- 1. Employee numbers. Orbit gave a new employee EMP- plus a head count, so a deleted
--    employee meant the same number twice, and a company whose accountant numbers staff
--    in the ledger (one auxiliary per person under salaries payable) had two numbers for
--    one person. Now the number is given by the database when the employee is created:
--    either the next in the company's own run, or the next auxiliary number under the
--    salaries payable account, in the same single sequence customers and suppliers use (299).
-- 2. Time clock. Punches from an online clock (HikCentral Connect, also sold as
--    Hik-Connect for Teams) are fetched on a schedule and become the time sheet days
--    payroll already works from (302). Nobody has to export and import a file.

-- ---------------------------------------------------------------- employee numbers
alter table public.companies
  add column if not exists employee_no_from text not null default 'own',
  add column if not exists employee_no_prefix text not null default 'EMP-',
  add column if not exists employee_no_padding int not null default 4;
alter table public.companies drop constraint if exists companies_employee_no_from_check;
alter table public.companies add constraint companies_employee_no_from_check check (employee_no_from in ('own','aux'));
alter table public.companies drop constraint if exists companies_employee_no_padding_check;
alter table public.companies add constraint companies_employee_no_padding_check check (employee_no_padding between 0 and 9);

alter table public.hr_employees
  add column if not exists partner_id uuid references public.partners(id) on delete set null;   -- the person's auxiliary in the ledger
create unique index if not exists hr_employees_no_once on public.hr_employees(company_id, employee_no) where employee_no <> '';

create or replace function public.person_key(p text) returns text
language sql immutable set search_path = public as $$
  select btrim(regexp_replace(regexp_replace(lower(regexp_replace(normalize(coalesce(p, ''), NFD), E'[\\u0300-\\u036f]', '', 'g')), '[^a-z ]+', ' ', 'g'), ' +', ' ', 'g'));
$$;

create or replace function public.employee_auto_no() returns trigger
language plpgsql security definer set search_path = public as $$
declare co public.companies; acct uuid; pid uuid; nxt bigint; no text;
begin
  new.employee_no := nullif(btrim(coalesce(new.employee_no, '')), '');
  if new.employee_no is not null or new.company_id is null then return new; end if;
  select * into co from companies where id = new.company_id;
  if co.employee_no_from = 'aux' then
    select a.id into acct from accounts a where a.id = co.salary_payable_account_id and a.aux_kind = 'contacts';
  end if;
  if acct is not null then
    perform pg_advisory_xact_lock(hashtext('aux_no:' || new.company_id::text));   -- the lock 299 takes
    -- someone the accountant numbered before HR created them keeps that number
    if person_key(new.name) <> '' then
      select x.partner_id, x.aux_no into pid, no
        from partner_account_aux x join partners p on p.id = x.partner_id
       where x.account_id = acct and person_key(p.name) = person_key(new.name)
         and not exists (select 1 from hr_employees e where e.company_id = new.company_id and (e.partner_id = x.partner_id or e.employee_no = x.aux_no))
       order by x.created_at limit 1;
    end if;
    if pid is null then
      select greatest(
          coalesce((select max(x.aux_no::int) from partner_account_aux x where x.company_id = new.company_id and x.aux_no ~ '^\d{1,9}$'), 0),
          coalesce((select max(e.employee_no::int) from hr_employees e where e.company_id = new.company_id and e.employee_no ~ '^\d{1,9}$'), 0)) + 1 into nxt;
      no := nxt::text;
      insert into partners(org_id, company_id, name, is_customer, is_vendor) values (co.org_id, new.company_id, new.name, false, false) returning id into pid;
      insert into partner_account_aux(company_id, account_id, partner_id, aux_no) values (new.company_id, acct, pid, no);
    end if;
    new.partner_id := pid; new.employee_no := no;
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtext('employee_no:' || new.company_id::text));
  select coalesce(max(substr(e.employee_no, length(co.employee_no_prefix) + 1)::int), 0) + 1 into nxt
    from hr_employees e
   where e.company_id = new.company_id and left(e.employee_no, length(co.employee_no_prefix)) = co.employee_no_prefix
     and substr(e.employee_no, length(co.employee_no_prefix) + 1) ~ '^\d{1,9}$';
  new.employee_no := co.employee_no_prefix || lpad(nxt::text, greatest(co.employee_no_padding, length(nxt::text)), '0');
  return new;
end $$;
drop trigger if exists trg_employee_auto_no on public.hr_employees;
create trigger trg_employee_auto_no before insert on public.hr_employees
  for each row execute function public.employee_auto_no();

-- ---------------------------------------------------------------- time clock
create table if not exists public.hr_clock_sources (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id) on delete cascade,
  company_ids uuid[] not null,                 -- one clock account may cover several companies
  name text not null default 'Time clock',
  kind text not null default 'hikcentral' check (kind in ('hikcentral')),
  base_url text not null,
  app_key text not null,
  app_secret text not null,
  time_zone text not null default 'UTC',
  is_active boolean not null default true,
  last_run_at timestamptz, last_ok_at timestamptz, last_error text, last_count int,
  last_sample jsonb,                            -- the shape of what the clock answered, no values: to diagnose a failed read
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create table if not exists public.hr_clock_punches (
  id bigint generated always as identity primary key,
  source_id uuid not null references public.hr_clock_sources(id) on delete cascade,
  person_key text not null,
  person_name text not null,
  punched_at timestamp not null,               -- wall-clock time where the person punched
  device text,
  created_at timestamptz not null default now(),
  unique (source_id, person_key, punched_at)
);
create index if not exists idx_clock_punches_day on public.hr_clock_punches(source_id, punched_at);
-- the keys and the raw punches are never read by a browser: definer functions only
alter table public.hr_clock_sources enable row level security;
alter table public.hr_clock_punches enable row level security;
revoke all on public.hr_clock_sources, public.hr_clock_punches from anon, authenticated;

alter table public.hr_payslip_runs add column if not exists times_at timestamptz;   -- when the time sheets were last worked into the drafts

-- whoever prepares payroll in every company the clock covers
create or replace function public.clock_may(p_companies uuid[]) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and coalesce(array_length(p_companies, 1), 0) > 0
     and not exists (select 1 from unnest(p_companies) c
                      where not coalesce(c in (select my_company_ids()) and can_write_app(c, '{employees}'::text[]) and can_see(c, 'salaries'), false));
$$;
revoke all on function public.clock_may(uuid[]) from public, anon;

-- Punches of a source from a day on become time sheet days. The clock's own times are
-- always kept; the times payroll uses follow them unless a person corrected that day.
create or replace function public.clock_apply(p_source uuid, p_from date) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  with emp as (
    select e.id, e.company_id, k.key
      from hr_clock_sources s
      join hr_employees e on e.company_id = any(s.company_ids) and coalesce(e.is_active, true)
      cross join lateral (select distinct person_key(x) as key from unnest(string_to_array(coalesce(e.clock_name, ''), ';') || e.name) x) k
     where s.id = p_source and k.key <> ''
  ), one as (      -- a name two employees of one company share belongs to nobody until a person says
    select key, company_id, (array_agg(id))[1] as id from emp group by key, company_id having count(distinct id) = 1
  ), d as (
    select o.company_id, o.id as employee_id, p.punched_at::date as work_date,
           min(p.punched_at)::time as tin,
           case when max(p.punched_at) - min(p.punched_at) >= interval '10 minutes' then max(p.punched_at)::time end as tout
      from hr_clock_punches p join one o on o.key = p.person_key
     where p.source_id = p_source and p.punched_at >= p_from
     group by 1, 2, 3
  )
  insert into hr_time_days as t (company_id, employee_id, work_date, clock_in, clock_out, time_in, time_out)
  select company_id, employee_id, work_date, tin, tout, tin, tout from d
  on conflict (company_id, employee_id, work_date) do update
    set clock_in = excluded.clock_in, clock_out = excluded.clock_out,
        time_in = case when t.edited then t.time_in else excluded.time_in end,
        time_out = case when t.edited then t.time_out else excluded.time_out end,
        kind = case when t.edited then t.kind else 'work' end
    where t.clock_in is distinct from excluded.clock_in or t.clock_out is distinct from excluded.clock_out;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.clock_apply(uuid, date) from public, anon, authenticated;

create or replace function public.clock_sources(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not clock_may(array[p_company]) then raise exception 'Your role cannot manage the time clock.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'name', s.name, 'base_url', s.base_url, 'app_key', s.app_key, 'time_zone', s.time_zone, 'company_ids', s.company_ids,
      'is_active', s.is_active, 'last_run_at', s.last_run_at, 'last_ok_at', s.last_ok_at, 'last_error', s.last_error, 'last_count', s.last_count,
      'unmatched', coalesce((select jsonb_agg(u order by u->>'name') from (
          select jsonb_build_object('name', max(p.person_name), 'last', max(p.punched_at)) u
            from hr_clock_punches p
           where p.source_id = s.id and p.punched_at > now() - interval '45 days'
             and not exists (select 1 from hr_employees e where e.company_id = any(s.company_ids) and coalesce(e.is_active, true)
                  and (person_key(e.name) = p.person_key or exists (select 1 from unnest(string_to_array(coalesce(e.clock_name, ''), ';')) x where person_key(x) = p.person_key)))
           group by p.person_key) q), '[]'::jsonb)) order by s.created_at)
    from hr_clock_sources s where p_company = any(s.company_ids)), '[]'::jsonb);
end $$;

create or replace function public.clock_source_save(p_id uuid, p_company uuid, p_companies uuid[], p_name text, p_base_url text, p_app_key text, p_app_secret text, p_time_zone text, p_active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare s hr_clock_sources; v_org uuid; url text := lower(rtrim(btrim(coalesce(p_base_url, '')), '/')); rid uuid;
begin
  if not (p_company = any(coalesce(p_companies, '{}'))) then raise exception 'Keep this company in the list.'; end if;
  if not clock_may(p_companies) then raise exception 'Your role cannot manage the time clock in every company you chose.'; end if;
  select org_id into v_org from companies where id = p_company;
  if exists (select 1 from companies where id = any(p_companies) and org_id is distinct from v_org) then raise exception 'All companies must belong to the same group.'; end if;
  if url !~ '^https://([a-z0-9-]+\.)+(hikcentralconnect|hik-connect)\.com$' then raise exception 'The address must look like https://xxx.hikcentralconnect.com'; end if;
  if btrim(coalesce(p_app_key, '')) = '' then raise exception 'Enter the app key.'; end if;
  if not exists (select 1 from pg_timezone_names where name = p_time_zone) then raise exception 'Unknown time zone.'; end if;
  if p_id is null then
    if btrim(coalesce(p_app_secret, '')) = '' then raise exception 'Enter the secret key.'; end if;
    insert into hr_clock_sources(org_id, company_ids, name, base_url, app_key, app_secret, time_zone, is_active)
    values (v_org, p_companies, coalesce(nullif(btrim(p_name), ''), 'Time clock'), url, btrim(p_app_key), btrim(p_app_secret), p_time_zone, coalesce(p_active, true)) returning id into rid;
  else
    select * into s from hr_clock_sources where id = p_id for update;
    if s.id is null or not clock_may(s.company_ids) then raise exception 'Time clock not found.'; end if;
    -- a saved secret is never sent to a new address or under a new key
    if (url <> s.base_url or btrim(p_app_key) <> s.app_key) and btrim(coalesce(p_app_secret, '')) = '' then raise exception 'Enter the secret key again when the address or the app key changes.'; end if;
    update hr_clock_sources set company_ids = p_companies, name = coalesce(nullif(btrim(p_name), ''), name), base_url = url, app_key = btrim(p_app_key),
      app_secret = coalesce(nullif(btrim(p_app_secret), ''), app_secret), time_zone = p_time_zone, is_active = coalesce(p_active, true), last_error = null where id = p_id;
    rid := p_id;
  end if;
  return rid;
end $$;

create or replace function public.clock_source_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from hr_clock_sources where id = p_id and clock_may(company_ids)) then raise exception 'Time clock not found.'; end if;
  delete from hr_clock_sources where id = p_id;      -- the time sheet days it made stay
end $$;

-- "this name on the clock is that employee": remembered, and their days fill in at once
create or replace function public.clock_name_assign(p_source uuid, p_name text, p_employee uuid) returns int
language plpgsql security definer set search_path = public as $$
declare s hr_clock_sources; e hr_employees;
begin
  select * into s from hr_clock_sources where id = p_source;
  if s.id is null or not clock_may(s.company_ids) then raise exception 'Time clock not found.'; end if;
  select * into e from hr_employees where id = p_employee and company_id = any(s.company_ids);
  if e.id is null then raise exception 'Choose an employee of a company this clock covers.'; end if;
  if person_key(p_name) = '' then raise exception 'That name has no letters to match on.'; end if;
  update hr_employees set clock_name = concat_ws('; ', nullif(btrim(coalesce(clock_name, '')), ''), btrim(replace(p_name, ';', ' '))) where id = e.id;
  return clock_apply(p_source, (date_trunc('month', now()) - interval '1 month')::date);
end $$;

create or replace function public.clock_sync_ring(p_source uuid) returns void
language sql security definer set search_path = public as $$
  select net.http_post(
    url := 'https://orbit.spacework.ai/api/clock-sync',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', (select value from app_secrets where key = 'reminder_cron_secret')),
    body := jsonb_build_object('source', p_source), timeout_milliseconds := 60000);
$$;
revoke all on function public.clock_sync_ring(uuid) from public, anon, authenticated;

create or replace function public.clock_sync_now(p_source uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from hr_clock_sources where id = p_source and clock_may(company_ids)) then raise exception 'Time clock not found.'; end if;
  perform clock_sync_ring(p_source);
end $$;

-- ---- for /api/clock-sync only, which proves itself with the scheduler's secret
create or replace function public.clock_secret_ok(p_secret text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(length(p_secret) > 0 and p_secret = (select value from app_secrets where key = 'reminder_cron_secret'), false);
$$;
revoke all on function public.clock_secret_ok(text) from public, anon, authenticated;

create or replace function public.clock_due(p_secret text, p_source uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not clock_secret_ok(p_secret) then raise exception 'not allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'base_url', base_url, 'app_key', app_key, 'app_secret', app_secret, 'time_zone', time_zone,
      -- two days back each time: a clock that was offline sends its punches late
      'since', coalesce(last_ok_at - interval '2 days', date_trunc('month', now()))))
    from hr_clock_sources where is_active and (p_source is null or id = p_source)), '[]'::jsonb);
end $$;

create or replace function public.clock_ingest(p_secret text, p_source uuid, p_rows jsonb, p_error text default null, p_sample jsonb default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n int := 0; days int := 0; d0 date;
begin
  if not clock_secret_ok(p_secret) then raise exception 'not allowed'; end if;
  if not exists (select 1 from hr_clock_sources where id = p_source) then return '{}'::jsonb; end if;
  insert into hr_clock_punches(source_id, person_key, person_name, punched_at, device)
  select distinct on (person_key(r->>'name'), (r->>'at')::timestamp) p_source, person_key(r->>'name'), left(btrim(r->>'name'), 200), (r->>'at')::timestamp, left(r->>'device', 200)
    from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) r
   where person_key(r->>'name') <> '' and r->>'at' ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$'
  on conflict do nothing;
  get diagnostics n = row_count;
  select min((r->>'at')::timestamp)::date into d0 from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) r where r->>'at' ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$';
  if d0 is not null then days := clock_apply(p_source, d0); end if;
  update hr_clock_sources set last_run_at = now(), last_error = left(p_error, 500), last_count = case when p_error is null then n else last_count end,
      last_ok_at = case when p_error is null then now() else last_ok_at end, last_sample = coalesce(p_sample, last_sample)
   where id = p_source;
  return jsonb_build_object('punches', n, 'days', days);
end $$;

do $$ declare f text; begin
  foreach f in array array['clock_sources(uuid)', 'clock_source_save(uuid,uuid,uuid[],text,text,text,text,text,boolean)', 'clock_source_delete(uuid)', 'clock_name_assign(uuid,text,uuid)', 'clock_sync_now(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['clock_due(text,uuid)', 'clock_ingest(text,uuid,jsonb,text,jsonb)'] loop
    execute 'revoke all on function public.' || f || ' from public'; execute 'grant execute on function public.' || f || ' to anon';
  end loop;
end $$;

-- every half hour, and only when a clock is connected
select cron.schedule('clock-sync', '12,42 * * * *', $cron$ select public.clock_sync_ring(id) from public.hr_clock_sources where is_active $cron$);

notify pgrst, 'reload schema';

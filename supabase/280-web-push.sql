-- 280: Push notifications on the phone (Web Push).
-- Kevin, 2026-12-19: "How can I get notified on my iPhone if I add orbit to my
-- home screen". Every bell notification can now also go out as a push to the
-- devices where its reader turned notifications on (My profile > Phone
-- notifications). An iPhone needs iOS 16.4+ with Orbit added to the Home Screen.
--
-- Flow: a row lands in notifications -> a statement trigger works out who it is
-- for (the same rule as the bell: the named login, or everyone in the company
-- for a company-wide notice), keeps only people with a device and a matching
-- preference, queues one push_queue row per person and rings
-- /api/send-push through pg_net. That function claims the queue with the shared
-- cron secret, encrypts and sends each push, then marks it. A cron every two
-- minutes retries whatever did not go out.
--
-- New: website applicants now raise a bell notification (and so a push) for the
-- people who run Recruitment (Work or Manage) and the owners.
--
-- Nothing here is readable by other people: a device row is visible only to its
-- own login, the queue only to the secret-checked functions.

create extension if not exists pg_net;
create extension if not exists pg_cron;

-- One row per browser/phone that said yes. endpoint is the push service URL.
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  device text default '',
  created_at timestamptz not null default now(),
  last_ok_at timestamptz,
  last_error text,
  fails int not null default 0
);
create index if not exists push_subscriptions_user on public.push_subscriptions(user_id);
alter table public.push_subscriptions enable row level security;
drop policy if exists push_subscriptions_own on public.push_subscriptions;
create policy push_subscriptions_own on public.push_subscriptions for select using (user_id = auth.uid());
drop policy if exists push_subscriptions_del on public.push_subscriptions;
create policy push_subscriptions_del on public.push_subscriptions for delete using (user_id = auth.uid());
-- inserts and updates go through push_subscribe (a phone that changes hands moves to the new login)

-- What each person wants pushed. No row = the defaults: everything addressed
-- to you plus approvals; company-wide reminders (overdue invoices, backups) off.
create table if not exists public.push_prefs (
  user_id uuid primary key references auth.users(id) on delete cascade default auth.uid(),
  company_wide boolean not null default false,
  off_kinds text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.push_prefs enable row level security;
drop policy if exists push_prefs_own on public.push_prefs;
create policy push_prefs_own on public.push_prefs for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create table if not exists public.push_queue (
  id uuid primary key default gen_random_uuid(),
  notification_id uuid not null references public.notifications(id) on delete cascade,
  user_id uuid not null,
  created_at timestamptz not null default now(),
  attempts int not null default 0,
  claimed_at timestamptz,
  sent_at timestamptz,
  last_error text,
  unique (notification_id, user_id)
);
create index if not exists push_queue_pending on public.push_queue(created_at) where sent_at is null;
alter table public.push_queue enable row level security;   -- no policies: definer functions only

grant select, delete on public.push_subscriptions to authenticated;
grant select, insert, update, delete on public.push_prefs to authenticated;

-- This device says yes (or re-confirms its keys).
create or replace function public.push_subscribe(p_endpoint text, p_p256dh text, p_auth text, p_device text)
returns uuid
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v uuid;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if p_endpoint is null or p_endpoint !~ '^https://' or length(p_endpoint) > 1000 then raise exception 'bad endpoint'; end if;
  if coalesce(p_p256dh, '') !~ '^[A-Za-z0-9_-]{80,100}$' or coalesce(p_auth, '') !~ '^[A-Za-z0-9_-]{16,32}$' then raise exception 'bad keys'; end if;
  insert into public.push_subscriptions(user_id, endpoint, p256dh, auth, device)
  values (auth.uid(), p_endpoint, p_p256dh, p_auth, left(coalesce(p_device, ''), 120))
  on conflict (endpoint) do update
     set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth,
         device = excluded.device, fails = 0, last_error = null
  returning id into v;
  return v;
end;
$function$;
revoke all on function public.push_subscribe(text, text, text, text) from public, anon;
grant execute on function public.push_subscribe(text, text, text, text) to authenticated;

-- A push to yourself, to check the phone is set up. It also shows in the bell, already read.
create or replace function public.push_test(p_company uuid)
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare n int;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if p_company is null or p_company not in (select public.my_company_ids()) then raise exception 'no access'; end if;
  select count(*) into n from public.push_subscriptions where user_id = auth.uid();
  if n = 0 then return 0; end if;
  insert into public.notifications(company_id, user_id, kind, title, body, actor_name, is_read)
  values (p_company, auth.uid(), 'push_test', 'Orbit notifications work', 'This is a test. New applicants, Claude chats, approvals and your tasks will show up like this.', 'Orbit', true);
  return n;
end;
$function$;
revoke all on function public.push_test(uuid) from public, anon;
grant execute on function public.push_test(uuid) to authenticated;

-- Who gets a push for the notifications just inserted.
create or replace function public.push_enqueue()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare n int;
begin
  if not exists (select 1 from public.push_subscriptions) then return null; end if;
  insert into public.push_queue(notification_id, user_id)
  select x.nid, x.uid
    from (
      -- addressed to one login
      select nt.id nid, nt.user_id uid, nt.kind, true personal
        from new_notifs nt
       where nt.user_id is not null
      union
      -- company-wide: everyone the bell shows it to
      select nt.id, m.user_id, nt.kind, false
        from new_notifs nt
        join public.companies c on c.id = nt.company_id
        join public.org_members m on m.org_id = c.org_id
       where nt.user_id is null and nt.employee_id is null
         and coalesce(m.status, 'active') = 'active'
         and (m.expires_at is null or m.expires_at > now())
         and (m.company_ids is null or cardinality(m.company_ids) = 0 or c.id = any(m.company_ids))
    ) x
    join new_notifs nt on nt.id = x.nid
    left join public.push_prefs p on p.user_id = x.uid
   where (not coalesce(nt.is_read, false) or nt.kind = 'push_test')
     and (x.uid is distinct from auth.uid() or nt.kind = 'push_test')   -- your own action never pings you
     and exists (select 1 from public.push_subscriptions s where s.user_id = x.uid)
     and not (x.kind = any(coalesce(p.off_kinds, '{}')))
     and (x.personal or x.kind like 'approval%' or coalesce(p.company_wide, false))
  on conflict do nothing;
  get diagnostics n = row_count;
  if n > 0 then
    begin
      -- pg_net sends after this transaction commits, so the function finds the rows
      perform net.http_post(
        url     := 'https://orbit.spacework.ai/api/send-push',
        headers := jsonb_build_object('Content-Type', 'application/json',
                     'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
        body    := '{}'::jsonb);
    exception when others then null;   -- never block the insert; the cron retries
    end;
  end if;
  return null;
exception when others then
  return null;   -- a push problem must never stop a notification being written
end;
$function$;
revoke all on function public.push_enqueue() from public, anon, authenticated;

drop trigger if exists trg_push_enqueue on public.notifications;
create trigger trg_push_enqueue after insert on public.notifications
  referencing new table as new_notifs
  for each statement execute function public.push_enqueue();

-- Pending pushes with what the message needs. Claims them for two minutes so
-- the instant call and the cron never send the same one twice.
create or replace function public.push_for_send(p_secret text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare k text; ids uuid[];
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  -- older than a day is no longer news
  update public.push_queue set sent_at = now(), last_error = 'expired'
   where sent_at is null and created_at < now() - interval '1 day';
  with c as (
    update public.push_queue set claimed_at = now(), attempts = attempts + 1
     where id in (select id from public.push_queue
                   where sent_at is null and attempts < 5
                     and (claimed_at is null or claimed_at < now() - interval '2 minutes')
                   order by created_at limit 300)
    returning id)
  select array_agg(id) into ids from c;
  if ids is null then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', q.id,
      'user_id', q.user_id,
      'notification_id', n.id,
      'kind', n.kind,
      'title', left(coalesce(n.title, ''), 120),
      'body', left(coalesce(n.body, ''), 240),
      'company', c.name,
      'link_id', n.link_id,
      'subs', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth)), '[]'::jsonb)
                 from public.push_subscriptions s where s.user_id = q.user_id),
      'companies', (select count(distinct c2.id) from public.org_members m2 join public.companies c2 on c2.org_id = m2.org_id
                     where m2.user_id = q.user_id and coalesce(m2.status, 'active') = 'active'
                       and (m2.company_ids is null or cardinality(m2.company_ids) = 0 or c2.id = any(m2.company_ids)))
    ) order by q.created_at)
    from public.push_queue q
    join public.notifications n on n.id = q.notification_id
    join public.companies c on c.id = n.company_id
    where q.id = any(ids)
  ), '[]'::jsonb);
end;
$function$;
revoke all on function public.push_for_send(text) from public;
grant execute on function public.push_for_send(text) to anon, authenticated;

-- Results: queue rows sent / to retry, devices that answered, devices the push
-- service says are gone (the person removed Orbit or turned notifications off).
create or replace function public.push_mark(p_secret text, p_sent uuid[], p_failed uuid[], p_ok_subs uuid[], p_gone_subs uuid[], p_bad_subs uuid[], p_error text)
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare k text; n int;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  update public.push_queue set sent_at = now(), last_error = null where id = any(coalesce(p_sent, '{}'));
  get diagnostics n = row_count;
  update public.push_queue set claimed_at = null, last_error = left(coalesce(p_error, ''), 500) where id = any(coalesce(p_failed, '{}'));
  update public.push_subscriptions set last_ok_at = now(), fails = 0, last_error = null where id = any(coalesce(p_ok_subs, '{}'));
  update public.push_subscriptions set fails = fails + 1, last_error = left(coalesce(p_error, ''), 300) where id = any(coalesce(p_bad_subs, '{}'));
  delete from public.push_subscriptions where id = any(coalesce(p_gone_subs, '{}')) or fails >= 20;
  return n;
end;
$function$;
revoke all on function public.push_mark(text, uuid[], uuid[], uuid[], uuid[], uuid[], text) from public;
grant execute on function public.push_mark(text, uuid[], uuid[], uuid[], uuid[], uuid[], text) to anon, authenticated;

-- Retry: every two minutes, and only rings the site when something is waiting.
do $$ begin perform cron.unschedule('push-retry'); exception when others then null; end $$;
select cron.schedule('push-retry', '*/2 * * * *', $cron$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/send-push',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{}'::jsonb)
  where exists (select 1 from public.push_queue where sent_at is null and attempts < 5
                   and created_at > now() - interval '1 day'
                   and (claimed_at is null or claimed_at < now() - interval '2 minutes'));
$cron$);

-- Sent pushes are only a log: keep a week.
do $$ begin perform cron.unschedule('push-prune'); exception when others then null; end $$;
select cron.schedule('push-prune', '40 3 * * *', $cron$ delete from public.push_queue where created_at < now() - interval '7 days' $cron$);

-- A new website applicant tells the people who run Recruitment, and the owners.
create or replace function public.applicant_notify()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_org uuid;
begin
  if coalesce(new.source, '') <> 'Website' then return new; end if;
  select org_id into v_org from public.companies where id = new.company_id;
  if v_org is null then return new; end if;
  insert into public.notifications(company_id, user_id, kind, title, body, link_action, link_id, actor_name)
  select distinct new.company_id, m.user_id, 'applicant',
         left('New applicant: ' || coalesce(nullif(btrim(new.name), ''), 'someone'), 200),
         left(coalesce(nullif(btrim(new.position), ''), 'Application form'), 160),
         'rec.applicants', new.id, 'Website'
    from public.org_members m
    join lateral (
      select rr.permissions, rr.full_access from public.roles rr
       where rr.slug = m.role and (rr.org_id = m.org_id or rr.org_id is null)
       order by (rr.org_id is not null) desc limit 1) ro on true
   where m.org_id = v_org
     and m.user_id is not null
     and coalesce(m.status, 'active') = 'active'
     and (m.expires_at is null or m.expires_at > now())
     and (m.company_ids is null or cardinality(m.company_ids) = 0 or new.company_id = any(m.company_ids))
     and (coalesce(ro.full_access, false) or public.perm_level(ro.permissions, 'recruitment') in ('W', 'M'));
  return new;
exception when others then
  return new;   -- never lose an application over a notification
end;
$function$;
revoke all on function public.applicant_notify() from public, anon, authenticated;

drop trigger if exists trg_applicant_notify on public.applicants;
create trigger trg_applicant_notify after insert on public.applicants
  for each row execute function public.applicant_notify();

select 'push' t, (select count(*) from public.push_subscriptions) subs, (select count(*) from public.push_queue) queued;

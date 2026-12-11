-- 264: Ask inbox email alerts.
-- The bell alert only helps someone who already has Orbit open. People who
-- work the Ask inbox want to know the moment a request (or a reply to one)
-- comes in, so each new requester message also queues one email to every
-- person who opted in for that organisation, and pg_net calls the site's
-- /api/send-ask-alerts function straight away. A cron every 10 minutes
-- retries anything that did not go out (site down, Resend error).
--
-- Opt-in, not "every administrator": an owner who works the inbox wants mail,
-- an admin who never does would only get noise. Rows in ask_alert_recipients
-- are the opt-in. Nothing here is readable or writable by clients: the queue
-- is read only by the secret-checked RPCs below (same shared secret as the
-- other scheduled mail, reminder_cron_secret in app_secrets).

create extension if not exists pg_net;
create extension if not exists pg_cron;

create table if not exists public.ask_alert_recipients (
  org_id uuid not null references public.orgs(id) on delete cascade,
  user_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (org_id, user_id)
);
alter table public.ask_alert_recipients enable row level security;   -- no policies: definer functions only

create table if not exists public.ask_email_alerts (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.ask_requests(id) on delete cascade,
  created_at timestamptz not null default now(),
  attempts int not null default 0,
  last_error text,
  claimed_at timestamptz,
  sent_at timestamptz
);
-- One pending alert per request: a burst of messages becomes one email.
create unique index if not exists ask_email_alerts_pending on public.ask_email_alerts(request_id) where sent_at is null;
alter table public.ask_email_alerts enable row level security;        -- no policies: definer functions only

-- Queue an alert and ring the site. Runs as the trigger owner.
create or replace function public.ask_queue_email_alert()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare rid uuid;
begin
  if tg_table_name = 'ask_messages' then
    if new.author_kind <> 'requester' then return new; end if;
    rid := new.request_id;
  else
    rid := new.id;
  end if;
  if not exists (select 1 from public.ask_requests r join public.companies c on c.id = r.company_id
                   join public.ask_alert_recipients a on a.org_id = c.org_id
                  where r.id = rid) then
    return new;
  end if;
  insert into public.ask_email_alerts(request_id) values (rid)
  on conflict (request_id) where sent_at is null do nothing;
  begin
    -- pg_net sends after this transaction commits, so the function finds the row.
    perform net.http_post(
      url     := 'https://orbit.spacework.ai/api/send-ask-alerts',
      headers := jsonb_build_object('Content-Type', 'application/json',
                   'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
      body    := '{}'::jsonb);
  exception when others then null;   -- never block the person asking; the cron retries
  end;
  return new;
end;
$function$;
revoke all on function public.ask_queue_email_alert() from public, anon, authenticated;

drop trigger if exists trg_ask_email_alert on public.ask_messages;
create trigger trg_ask_email_alert after insert on public.ask_messages
  for each row execute function public.ask_queue_email_alert();
-- A request created with files only has no first message, so the request itself counts too.
drop trigger if exists trg_ask_email_alert on public.ask_requests;
create trigger trg_ask_email_alert after insert on public.ask_requests
  for each row execute function public.ask_queue_email_alert();

-- Pending alerts with what the email needs. Claims what it returns for two
-- minutes, so the instant call and the cron never send the same alert twice.
create or replace function public.ask_alerts_for_send(p_secret text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare k text; ids uuid[];
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  with c as (
    update public.ask_email_alerts set claimed_at = now(), attempts = attempts + 1
     where sent_at is null and attempts < 6
       and (claimed_at is null or claimed_at < now() - interval '2 minutes')
    returning id)
  select array_agg(id) into ids from c;
  if ids is null then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', e.id,
      'request_id', r.id,
      'subject', r.subject,
      'requester', r.requester_name,
      'company', c.name,
      'is_new', not exists (select 1 from public.ask_messages x where x.request_id = r.id and x.author_kind in ('admin', 'assistant')),
      'messages', (select coalesce(jsonb_agg(jsonb_build_object('at', m.created_at, 'text', left(m.body, 2000)) order by m.created_at), '[]'::jsonb)
                     from public.ask_messages m
                    where m.request_id = r.id and m.author_kind = 'requester'
                      and m.created_at > coalesce((select max(y.created_at) from public.ask_messages y
                                                    where y.request_id = r.id and y.author_kind in ('admin', 'assistant')), '-infinity')),
      'files', (select count(*) from public.media md where md.entity = 'ask' and md.entity_id = r.id),
      'recipients', (select coalesce(jsonb_agg(distinct u.email), '[]'::jsonb)
                       from public.ask_alert_recipients a join auth.users u on u.id = a.user_id
                      where a.org_id = c.org_id and u.email is not null and u.id <> r.requester_id)
    ) order by e.created_at)
    from public.ask_email_alerts e
    join public.ask_requests r on r.id = e.request_id
    join public.companies c on c.id = r.company_id
    where e.id = any(ids)
  ), '[]'::jsonb);
end;
$function$;
revoke all on function public.ask_alerts_for_send(text) from public;
grant execute on function public.ask_alerts_for_send(text) to anon, authenticated;

create or replace function public.ask_alerts_mark(p_secret text, p_sent uuid[], p_failed uuid[], p_error text)
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare k text; n int;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  update public.ask_email_alerts set sent_at = now(), last_error = null
   where id = any(coalesce(p_sent, '{}'));
  get diagnostics n = row_count;
  update public.ask_email_alerts set claimed_at = null, last_error = left(coalesce(p_error, ''), 500)
   where id = any(coalesce(p_failed, '{}'));
  return n;
end;
$function$;
revoke all on function public.ask_alerts_mark(text, uuid[], uuid[], text) from public;
grant execute on function public.ask_alerts_mark(text, uuid[], uuid[], text) to anon, authenticated;

-- Retry: every minute, but only rings the site when something is waiting.
do $$ begin perform cron.unschedule('ask-email-alerts'); exception when others then null; end $$;
select cron.schedule('ask-email-alerts', '* * * * *', $cron$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/send-ask-alerts',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{}'::jsonb)
  where exists (select 1 from public.ask_email_alerts where sent_at is null and attempts < 6);
$cron$);

-- Kevin (owner of Spacework Group) asked for the instant alert, 2026-12-11.
insert into public.ask_alert_recipients(org_id, user_id)
select '2ffdf0eb-e29b-48c3-8e72-f56b4620586d', 'c88045a4-a1aa-4e21-b7ac-b029cdb17b0e'
where exists (select 1 from public.orgs where id = '2ffdf0eb-e29b-48c3-8e72-f56b4620586d')
on conflict do nothing;

select 'ask email alerts ready' as done;

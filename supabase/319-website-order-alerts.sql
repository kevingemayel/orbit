-- 319: tell the shop when a website order arrives.
--
-- galvetti_place_order (246) saves an order from Galvetti's or Solid Work's website as a
-- draft quotation, and nobody was told. Each new one now gives:
--   1. an email to the shop's own address, sent by /api/send-order-alerts through Resend;
--   2. a notification in Orbit for owners and whoever works on sales, which 280 also
--      sends to phones that have notifications turned on.
-- How orders are saved does not change. Whatever goes wrong here, the order still stands.
-- Additive, safe to run again.

-- @chunk
-- Which shops are told, and where. No policies: only the functions below read these tables.
create table if not exists public.website_order_alert_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  notify_emails text[] not null default '{}'
);
create table if not exists public.website_order_alerts (
  order_id uuid primary key references public.sale_orders(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  attempts int not null default 0,
  sent_at timestamptz,
  last_error text
);
create index if not exists website_order_alerts_due on public.website_order_alerts(created_at) where sent_at is null;
alter table public.website_order_alert_settings enable row level security;
alter table public.website_order_alerts enable row level security;
revoke all on public.website_order_alert_settings, public.website_order_alerts from public, anon, authenticated;

-- @chunk
-- Runs when the order's transaction commits: the order is saved first, then its lines and
-- its total, so an ordinary trigger would see an empty order. Only website orders carry a
-- track_token.
create or replace function public.website_order_alert()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare o public.sale_orders%rowtype; v_org uuid; v_customer text;
begin
  if not exists (select 1 from public.website_order_alert_settings where company_id = new.company_id) then return null; end if;
  select * into o from public.sale_orders where id = new.id;
  if o.id is null then return null; end if;
  begin
    insert into public.website_order_alerts(order_id, company_id) values (o.id, o.company_id) on conflict do nothing;
    if not found then return null; end if;
    perform net.http_post(
      url     := 'https://orbit.spacework.ai/api/send-order-alerts',
      headers := jsonb_build_object('Content-Type', 'application/json',
                   'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
      body    := '{}'::jsonb);
  exception when others then
    raise warning 'website order alert, email: %', sqlerrm;   -- the order must stand
  end;
  begin
    select org_id into v_org from public.companies where id = o.company_id;
    select name into v_customer from public.partners where id = o.partner_id;
    insert into public.notifications(company_id, user_id, kind, title, body, link_action, link_id, actor_name)
    select distinct o.company_id, m.user_id, 'website_order',
           left('New website order ' || coalesce(o.number, ''), 200),
           left(concat_ws(' - ', nullif(btrim(v_customer), ''),
                concat_ws(' ', o.currency_code, to_char(coalesce(o.amount_total, 0), 'FM999,999,999,990.00'))), 160),
           'so.list', o.id, 'Website'
      from public.org_members m
      join lateral (
        select rr.permissions, rr.full_access from public.roles rr
         where rr.slug = m.role and (rr.org_id = m.org_id or rr.org_id is null)
         order by (rr.org_id is not null) desc limit 1) ro on true
     where m.org_id = v_org
       and m.user_id is not null
       and coalesce(m.status, 'active') = 'active'
       and (m.expires_at is null or m.expires_at > now())
       and (m.company_ids is null or cardinality(m.company_ids) = 0 or o.company_id = any(m.company_ids))
       and (coalesce(ro.full_access, false) or public.perm_level(ro.permissions, 'sales') in ('W', 'M'));
  exception when others then
    raise warning 'website order alert, notification: %', sqlerrm;
  end;
  return null;
exception when others then
  return null;
end;
$function$;
revoke all on function public.website_order_alert() from public, anon, authenticated;

drop trigger if exists trg_website_order_alert on public.sale_orders;
create constraint trigger trg_website_order_alert after insert on public.sale_orders
  deferrable initially deferred
  for each row when (new.track_token is not null)
  execute function public.website_order_alert();

-- @chunk
-- Emails still to send, with what each one says. What it returns is claimed, and waits
-- longer after each failed try, so the instant call and the cron never send one twice.
create or replace function public.website_order_alerts_for_send(p_secret text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare k text; ids uuid[];
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  with due as (
    select a.order_id from public.website_order_alerts a
      join public.website_order_alert_settings s on s.company_id = a.company_id and cardinality(s.notify_emails) > 0
     where a.sent_at is null and a.attempts < 12
       and (a.claimed_at is null or a.claimed_at < now() - make_interval(mins => 2 * greatest(a.attempts, 1)))
     order by a.created_at limit 20
     for update of a skip locked),
  c as (
    update public.website_order_alerts a set claimed_at = now(), attempts = a.attempts + 1
      from due where a.order_id = due.order_id
    returning a.order_id)
  select array_agg(order_id) into ids from c;
  if ids is null then return '[]'::jsonb; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', o.id, 'number', o.number, 'company', coalesce(nullif(c.profile ->> 'trade_name', ''), c.name),
      'customer', p.name, 'email', p.email, 'phone', p.phone, 'note', o.note,
      'currency', o.currency_code, 'total', o.amount_total,
      'lines', (select coalesce(jsonb_agg(jsonb_build_object('name', l.name, 'qty', l.quantity, 'amount', l.price_subtotal) order by l.sequence, l.id), '[]'::jsonb)
                  from public.sale_order_lines l where l.order_id = o.id),
      'recipients', to_jsonb(s.notify_emails)) order by a.created_at), '[]'::jsonb)
    from public.website_order_alerts a
    join public.sale_orders o on o.id = a.order_id
    join public.companies c on c.id = a.company_id
    join public.website_order_alert_settings s on s.company_id = a.company_id
    left join public.partners p on p.id = o.partner_id
   where a.order_id = any(ids));
end $$;
create or replace function public.website_order_alerts_mark(p_secret text, p_sent uuid[], p_failed uuid[], p_error text)
returns int language plpgsql security definer set search_path to 'public' as $$
declare k text; n int;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  update public.website_order_alerts set sent_at = now(), last_error = null where order_id = any(coalesce(p_sent, '{}'));
  get diagnostics n = row_count;
  update public.website_order_alerts set last_error = left(coalesce(p_error, ''), 500) where order_id = any(coalesce(p_failed, '{}'));
  return n;
end $$;
revoke all on function public.website_order_alerts_for_send(text), public.website_order_alerts_mark(text, uuid[], uuid[], text) from public, authenticated;
grant execute on function public.website_order_alerts_for_send(text), public.website_order_alerts_mark(text, uuid[], uuid[], text) to anon;

-- @chunk
select cron.schedule('website-order-emails', '*/2 * * * *', $$
  select net.http_post(
    url     := 'https://orbit.spacework.ai/api/send-order-alerts',
    headers := jsonb_build_object('Content-Type', 'application/json',
                 'x-cron-secret', (select value from public.app_secrets where key = 'reminder_cron_secret')),
    body    := '{}'::jsonb)
  where exists (select 1 from public.website_order_alerts where sent_at is null and attempts < 12) $$);

-- The two shops. Running this again keeps an address changed since.
insert into public.website_order_alert_settings(company_id, notify_emails)
select id, array['solid@spacework.ai'] from public.companies where id = '3453d30e-4310-4acc-b5dd-879b62615560'
on conflict (company_id) do nothing;
insert into public.website_order_alert_settings(company_id, notify_emails)
select s.company_id, array['info@galvetti.com'] from public.sites s where s.slug = 'galvetti'
on conflict (company_id) do nothing;

select c.name, s.notify_emails from public.website_order_alert_settings s join public.companies c on c.id = s.company_id;

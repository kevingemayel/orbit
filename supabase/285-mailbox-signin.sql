-- 285: connect a mailbox by the owner's own Microsoft sign-in (delegated Mail.Read)
-- instead of tenant-wide admin consent. The refresh token is kept server-side only.
-- @chunk
create table if not exists public.email_oauth_states (
  state text primary key,
  user_id uuid not null,
  created_at timestamptz not null default now(),
  used_at timestamptz
);
create table if not exists public.email_mailbox_tokens (
  mailbox text primary key,
  refresh_token text not null,
  account text,
  connected_by uuid,
  connected_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.email_oauth_states enable row level security;
alter table public.email_mailbox_tokens enable row level security;
revoke all on public.email_oauth_states from anon, authenticated;
revoke all on public.email_mailbox_tokens from anon, authenticated;
-- @chunk
-- Called by the Inbox "Connect Outlook" button: a one-time state for the sign-in round trip.
create or replace function public.email_connect_start()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare s text; ok boolean;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select exists (select 1 from public.email_sources es join public.companies c on c.id = es.company_id
                 where public.is_org_admin(c.org_id)) into ok;
  if not ok then raise exception 'Only an organisation admin can connect a mailbox'; end if;
  delete from public.email_oauth_states where created_at < now() - interval '1 day';
  s := encode(gen_random_bytes(24), 'hex');
  insert into public.email_oauth_states(state, user_id) values (s, auth.uid());
  return s;
end $$;
revoke all on function public.email_connect_start() from public, anon;
grant execute on function public.email_connect_start() to authenticated;
-- @chunk
-- Called by /api/ms-callback after Microsoft returns: the state proves who started it.
create or replace function public.email_connect_finish(p_state text, p_account text, p_refresh text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare st record; mb text := lower(trim(coalesce(p_account, '')));
begin
  select * into st from public.email_oauth_states where state = p_state for update;
  if not found or st.used_at is not null or st.created_at < now() - interval '20 minutes' then
    return jsonb_build_object('ok', false, 'error', 'This sign-in link has expired. Start again from Orbit.');
  end if;
  update public.email_oauth_states set used_at = now() where state = p_state;
  if coalesce(p_refresh, '') = '' then return jsonb_build_object('ok', false, 'error', 'Microsoft did not return a long-lived token.'); end if;
  if not exists (select 1 from public.email_sources where lower(mailbox) = mb) then
    return jsonb_build_object('ok', false, 'error', 'The mailbox ' || mb || ' is not set up in Orbit. Sign in with the mailbox listed in Orbit.');
  end if;
  insert into public.email_mailbox_tokens(mailbox, refresh_token, account, connected_by, connected_at, updated_at)
  values (mb, p_refresh, p_account, st.user_id, now(), now())
  on conflict (mailbox) do update set refresh_token = excluded.refresh_token, account = excluded.account,
    connected_by = excluded.connected_by, connected_at = now(), updated_at = now();
  update public.email_sources set last_error = null where lower(mailbox) = mb;
  return jsonb_build_object('ok', true, 'mailbox', mb);
end $$;
revoke all on function public.email_connect_finish(text, text, text) from public;
grant execute on function public.email_connect_finish(text, text, text) to anon, authenticated;
-- @chunk
-- Microsoft rotates refresh tokens: mail-sync saves the new one each run.
create or replace function public.email_token_rotate(p_secret text, p_mailbox text, p_refresh text)
returns void language plpgsql security definer set search_path = public as $$
declare k text;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  if coalesce(p_refresh, '') <> '' then
    update public.email_mailbox_tokens set refresh_token = p_refresh, updated_at = now() where mailbox = lower(p_mailbox);
  end if;
end $$;
revoke all on function public.email_token_rotate(text, text, text) from public;
grant execute on function public.email_token_rotate(text, text, text) to anon, authenticated;
-- @chunk
create or replace function public.email_sources_for_sync(p_secret text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k text;
begin
  select value into k from public.app_secrets where key = 'reminder_cron_secret';
  if k is null or p_secret is null or p_secret <> k then raise exception 'unauthorized'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'mailbox', s.mailbox,
            'folder', s.folder, 'since', s.since, 'delta_link', s.delta_link, 'refresh_token', t.refresh_token) order by s.last_sync_at nulls first)
           from public.email_sources s left join public.email_mailbox_tokens t on t.mailbox = lower(s.mailbox)
           where s.enabled), '[]'::jsonb);
end $$;
-- @chunk
-- For the Inbox bar: which mailboxes of my companies are connected, never the token.
create or replace function public.email_connection_status(p_company uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('mailbox', x.mailbox, 'connected', x.connected_at is not null,
           'connected_at', x.connected_at, 'last_sync_at', x.last_sync_at, 'last_error', x.last_error)), '[]'::jsonb)
  from (select lower(s.mailbox) mailbox, max(t.connected_at) connected_at, max(s.last_sync_at) last_sync_at, max(s.last_error) last_error
        from public.email_sources s left join public.email_mailbox_tokens t on t.mailbox = lower(s.mailbox)
        where s.company_id = p_company and s.company_id in (select public.my_company_ids())
        group by lower(s.mailbox)) x;
$$;
revoke all on function public.email_connection_status(uuid) from public, anon;
grant execute on function public.email_connection_status(uuid) to authenticated;

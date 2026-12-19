-- 280: each person's list and spreadsheet settings (shown and hidden columns, widths, order,
-- headings, sort, filters, view) saved with their account, so they follow them to any browser
-- or device. One row per person and screen; only the person can read or change their own rows.
create table if not exists public.user_list_prefs (
  user_id uuid not null references auth.users(id) on delete cascade,
  key text not null check (length(key) between 1 and 200),
  prefs jsonb not null default '{}'::jsonb check (pg_column_size(prefs) < 200000),
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);
alter table public.user_list_prefs enable row level security;
drop policy if exists user_list_prefs_own on public.user_list_prefs;
create policy user_list_prefs_own on public.user_list_prefs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke all on public.user_list_prefs from anon;
grant select, insert, update, delete on public.user_list_prefs to authenticated;

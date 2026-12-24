-- 313: a knowledge article can be kept to chosen people
--
-- Until now everyone whose role opens Knowledge read every article. An article may now be
-- limited: only the people and the roles listed for it can find, open, change or delete it,
-- whatever their role. Everybody else, the organisation's owners included, does not see that
-- it exists, in the list, in the search, through the API or in a backup they take. Its
-- pictures follow it. The person who limits an article is always on its list.
-- If nobody is left on the list, the owners see the article again, so it is never lost.
--
-- Undo: drop policy rg_limited on articles; drop policy media_article_private on media;
-- restore media_visible (308) and backup_build (310); drop table article_access; drop the
-- column articles.limited and the functions below.

alter table public.articles add column if not exists limited boolean not null default false;

create table if not exists public.article_access (
  id uuid primary key default gen_random_uuid(),
  article_id uuid not null references public.articles(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  role text,
  added_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  check (num_nonnulls(user_id, role) = 1),
  unique (article_id, user_id),
  unique (article_id, role)
);
alter table public.article_access enable row level security;
revoke all on public.article_access from anon, authenticated;
grant select on public.article_access to authenticated;

-- The limited articles that are closed to me.
create or replace function public.my_hidden_article_ids()
returns setof uuid language sql stable security definer set search_path to 'public' as $$
  select a.id from public.articles a
   where a.limited
     and not exists (select 1 from public.article_access x where x.article_id = a.id and x.user_id = auth.uid())
     and not exists (select 1 from public.article_access x where x.article_id = a.id and x.role = (public.my_role_in(a.company_id)).slug)
     and (exists (select 1 from public.article_access x where x.article_id = a.id)
          or (public.my_role_in(a.company_id)).slug is distinct from 'owner')
$$;
revoke all on function public.my_hidden_article_ids() from public, anon;
grant execute on function public.my_hidden_article_ids() to authenticated;

drop policy if exists rg_limited on public.articles;
create policy rg_limited on public.articles as restrictive for all to authenticated
  using (not limited or id not in (select public.my_hidden_article_ids()))
  with check (not limited or id not in (select public.my_hidden_article_ids()));

drop policy if exists article_access_r on public.article_access;
create policy article_access_r on public.article_access for select to authenticated
  using (article_id in (select a.id from public.articles a));   -- the policies of articles apply

-- Whoever limits an article stays on its list from the same moment.
create or replace function public.trg_article_limited()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.limited and auth.uid() is not null and (tg_op = 'INSERT' or not old.limited) then
    insert into public.article_access(article_id, company_id, user_id, added_by) values (new.id, new.company_id, auth.uid(), auth.uid()) on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists trg_article_limited on public.articles;
create trigger trg_article_limited after insert or update of limited on public.articles for each row execute function public.trg_article_limited();

-- The whole list at once: people and roles. The person saving it stays on it.
create or replace function public.set_article_access(p_article uuid, p_users uuid[], p_roles text[])
returns void language plpgsql security definer set search_path to 'public' as $$
declare a public.articles;
begin
  select * into a from public.articles where id = p_article for update;
  if a.id is null or not public.can_write_app(a.company_id, '{knowledge}'::text[]) or a.id in (select public.my_hidden_article_ids()) then
    raise exception 'You cannot change who sees this article.' using errcode = '42501';
  end if;
  if exists (select 1 from unnest(coalesce(p_users, '{}')) u where u <> auth.uid() and u not in (select c.user_id from public.client_people(a.company_id) c)
              and not exists (select 1 from public.article_access x where x.article_id = a.id and x.user_id = u)) then
    raise exception 'One of these people cannot open this company.';
  end if;
  delete from public.article_access x where x.article_id = a.id
     and ((x.user_id is not null and x.user_id <> auth.uid() and x.user_id <> all (coalesce(p_users, '{}')))
       or (x.role is not null and x.role <> all (coalesce(p_roles, '{}'))));
  insert into public.article_access(article_id, company_id, user_id, added_by)
    select a.id, a.company_id, u, auth.uid() from (select distinct unnest(coalesce(p_users, '{}') || auth.uid()) u) q where u is not null on conflict do nothing;
  insert into public.article_access(article_id, company_id, role, added_by)
    select a.id, a.company_id, r, auth.uid() from (select distinct unnest(coalesce(p_roles, '{}')) r) q where r <> '' on conflict do nothing;
end $$;
revoke all on function public.set_article_access(uuid, uuid[], text[]) from public, anon;
grant execute on function public.set_article_access(uuid, uuid[], text[]) to authenticated;

-- Its pictures and files.
drop policy if exists media_article_private on public.media;
create policy media_article_private on public.media as restrictive for all to authenticated
  using (entity is distinct from 'article' or entity_id is null or entity_id not in (select public.my_hidden_article_ids()))
  with check (entity is distinct from 'article' or entity_id is null or entity_id not in (select public.my_hidden_article_ids()));

CREATE OR REPLACE FUNCTION public.media_visible(p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.media m
                  where m.path = p_path
                    and m.company_id is not null
                    and m.company_id in (select public.my_company_ids())
                    and (m.entity is distinct from 'ask' or public.ask_can_see(m.entity_id))
                    and (m.entity is distinct from 'email' or public.email_visible(m.entity_id))
                    and not public.media_cost_closed(m.entity, m.entity_id, m.company_id)
                    and not (m.entity = 'article' and m.entity_id is not null and m.entity_id in (select public.my_hidden_article_ids()))
                    and not coalesce(public.media_client_hidden(m.entity, m.entity_id), false));
$function$;

-- A backup taken by hand holds only the articles its taker may read.
CREATE OR REPLACE FUNCTION public.backup_build(p_company uuid)
 RETURNS TABLE(table_count integer, row_count integer, size_bytes bigint, checksum text, manifest jsonb, payload jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  pl record; doc jsonb := '{}'::jsonb; man jsonb := '{}'::jsonb;
  rows_json jsonb; n integer; total integer := 0; tcount integer := 0;
  ids uuid[]; sz bigint; sql text;
  closed boolean := auth.uid() is not null and p_company in (select public.my_cost_closed_ids());
begin
  if not public.can_manage_app(p_company, '{settings}'::text[]) then
    raise exception 'Taking a backup of this company needs Manage in Settings on your role.';
  end if;

  create temp table if not exists _bk_ids (tbl text primary key, ids uuid[]) on commit drop;
  truncate _bk_ids;

  for pl in select * from public.backup_table_plan() loop
    if closed and pl.tbl in (select p.tablename from pg_catalog.pg_policies p where p.schemaname = 'public' and p.policyname = 'rg_cost') then continue; end if;
    begin
      if pl.depth = 0 then
        sql := format('select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb), count(*) from public.%I t where t.company_id = $1', pl.tbl);
        execute sql into rows_json, n using p_company;
        if pl.tbl = 'articles' and auth.uid() is not null then   -- limited articles stay with the people they are for
          select coalesce(jsonb_agg(x), '[]'::jsonb), count(*) into rows_json, n from jsonb_array_elements(rows_json) x where (x->>'id')::uuid not in (select public.my_hidden_article_ids());
        end if;
      else
        select i.ids into ids from _bk_ids i where i.tbl = pl.parent;
        if ids is null or array_length(ids, 1) is null then
          rows_json := '[]'::jsonb; n := 0;
        else
          sql := format('select coalesce(jsonb_agg(to_jsonb(t)), ''[]''::jsonb), count(*) from public.%I t where t.%I = any($1)', pl.tbl, pl.fk_col);
          execute sql into rows_json, n using ids;
        end if;
      end if;
    exception when others then
      rows_json := '[]'::jsonb; n := 0;
    end;

    -- remember this table's own ids so its children can be found next round
    begin
      execute format('select array_agg(x.id) from jsonb_to_recordset($1) as x(id uuid)') into ids using rows_json;
      insert into _bk_ids (tbl, ids) values (pl.tbl, ids) on conflict (tbl) do update set ids = excluded.ids;
    exception when others then
      insert into _bk_ids (tbl, ids) values (pl.tbl, null) on conflict (tbl) do nothing;
    end;

    if n > 0 then
      doc := doc || jsonb_build_object(pl.tbl, rows_json);
      man := man || jsonb_build_object(pl.tbl, n);
      total := total + n; tcount := tcount + 1;
    end if;
  end loop;

  -- the company's own row, so a restore has something to build from
  doc := doc || jsonb_build_object('_company', (select to_jsonb(c) from public.companies c where c.id = p_company));
  doc := doc || jsonb_build_object('_meta', jsonb_build_object(
    'taken_at', now(), 'company_id', p_company, 'format', 1,
    'note', 'Every row of every table belonging to this company. File attachments are stored separately and are not inside this document.'
      || case when closed then ' Left out because your account does not see them: estimate costs, margins, priced item rates and project cost budgets.' else '' end));

  sz := length(doc::text);
  return query select tcount, total, sz, md5(doc::text), man, doc;
end $function$;

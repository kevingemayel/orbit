-- 248: admin on-premises user provisioning
-- ---------------------------------------------------------------------------
-- For teams whose staff use .local / non-deliverable email addresses and so
-- can never receive an email invitation (e.g. an office LAN where everyone is
-- jane@algeco.local). An org admin creates a login-ready account directly,
-- with a password and an explicit company scope, and can reset that password
-- later. No email is ever sent.
--
-- Security: these are gated by the SAME rules as the rest of team management.
--   * can_manage_team(org)  - you must be an admin of that org
--   * caller rank           - you can only create/touch a role BELOW your own
--   * explicit company_ids  - never all-companies, never another org's company
-- A created account is confirmed (so it can sign in at once) and scoped to the
-- companies you choose, so an on-site user never sees a company you did not pick.
-- This mirrors the working shape of an email account exactly (auth.users +
-- auth.identities, bcrypt via extensions.crypt) so GoTrue accepts the sign-in.
-- ---------------------------------------------------------------------------

create or replace function public.admin_create_onprem_user(
  p_org uuid,
  p_login text,
  p_password text,
  p_full_name text,
  p_role text,
  p_company_ids uuid[]
) returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  em      text := lower(btrim(p_login));
  nm      text := btrim(p_full_name);
  trole   public.roles;
  iam_full boolean;
  new_uid uuid := gen_random_uuid();
  bad     int;
begin
  -- 1. permission: same gate as inviting a teammate
  if not public.can_manage_team(p_org) then
    raise exception 'You do not have permission to add people to this team.';
  end if;

  -- 2. a sign-in name we never email, and a usable password + name
  if em = '' or position('@' in em) = 0 then
    raise exception 'Enter a sign-in name that contains @ (for example jane@algeco.local).';
  end if;
  if char_length(coalesce(p_password,'')) < 4 then
    raise exception 'The password must be at least 4 characters.';
  end if;
  if nm = '' then
    raise exception 'Enter the person''s name.';
  end if;

  -- 3. role must exist and sit strictly below the caller (no privilege escalation)
  select * into trole from public.roles
    where slug = p_role and (org_id = p_org or org_id is null)
    order by (org_id is not null) desc limit 1;
  if trole.slug is null then raise exception 'That role does not exist.'; end if;
  iam_full := coalesce((select r.full_access from public.member_role_row(p_org, auth.uid()) r), false);
  if trole.rank >= public._caller_rank(p_org) and not iam_full and not public.is_platform_writer() then
    raise exception 'You can only add people to a role below your own.';
  end if;

  -- 4. company scope must be explicit and entirely inside THIS org
  --    (never all-companies = null, never a company from another org)
  if p_company_ids is null or array_length(p_company_ids,1) is null then
    raise exception 'Choose at least one company for this person.';
  end if;
  select count(*) into bad from unnest(p_company_ids) x
    where x not in (select id from public.companies where org_id = p_org);
  if bad > 0 then raise exception 'Those companies are not part of this organisation.'; end if;

  -- 5. no duplicate login
  if exists (select 1 from auth.users where lower(email) = em) then
    raise exception 'Someone already signs in with that name. Use Reset password instead.';
  end if;

  -- 6. the auth account: confirmed, password set, no email sent.
  --    handle_new_user() fires on this insert and creates the profiles row from
  --    raw_user_meta_data.full_name; the upsert below then pins the active org/company.
  insert into auth.users(
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, reauthentication_token, phone_change, phone_change_token,
    is_sso_user, is_anonymous
  ) values (
    '00000000-0000-0000-0000-000000000000', new_uid, 'authenticated', 'authenticated', em,
    extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('email_verified', true, 'full_name', nm),
    now(), now(), '', '', '', '', '', '', '', '', false, false
  );
  insert into auth.identities(id, provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), new_uid::text, new_uid,
            jsonb_build_object('sub', new_uid::text, 'email', em, 'email_verified', true),
            'email', now(), now(), now());

  insert into public.profiles(id, full_name, active_org_id, active_company_id)
    values (new_uid, nm, p_org, p_company_ids[1])
    on conflict (id) do update
      set full_name = excluded.full_name,
          active_org_id = excluded.active_org_id,
          active_company_id = excluded.active_company_id;

  insert into public.org_members(org_id, user_id, role, status, company_ids, invited_by, joined_at)
    values (p_org, new_uid, p_role, 'active', p_company_ids, auth.uid(), now());

  return jsonb_build_object('user_id', new_uid, 'email', em);
end; $function$;

-- Reset the password of an on-premises (or any) member below your rank.
-- Keyed on the membership id so it reuses the strict _can_admin_member gate:
-- an admin can reset only people ranked below them, and never themselves.
create or replace function public.admin_set_user_password(p_member uuid, p_password text)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare mem public.org_members;
begin
  if char_length(coalesce(p_password,'')) < 4 then
    raise exception 'The password must be at least 4 characters.';
  end if;
  select * into mem from public.org_members where id = p_member;
  if mem.id is null then raise exception 'That member no longer exists.'; end if;
  if not public._can_admin_member(p_member) then
    raise exception 'You can only reset the password of people below your own rank.';
  end if;
  update auth.users
     set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
         recovery_token = '',
         updated_at = now()
   where id = mem.user_id;
end; $function$;

grant execute on function public.admin_create_onprem_user(uuid, text, text, text, text, uuid[]) to authenticated;
grant execute on function public.admin_set_user_password(uuid, text) to authenticated;

-- Tabibi Booking step 2 of the staged release: grant admin to ONE account. No DDL, no function change.
-- Run this ONLY after the new UI is live and 202612100002-step-a and 202612100003 are applied and checked.
-- Replace the placeholder with the email you log in with. It stays in your dashboard.
begin;
do $$
declare
  v_email   text := lower(trim('PUT_YOUR_SITE_LOGIN_EMAIL_HERE'));
  v_uid     uuid;
  v_matches int;
  v_admins  int;
begin
  if v_email like 'put\_%' escape '\' or v_email = '' then
    raise exception 'Replace PUT_YOUR_SITE_LOGIN_EMAIL_HERE with your email first. Nothing was changed.';
  end if;

  if to_regclass('public.provider_applications') is null or to_regclass('public.platform_admins') is null
     or to_regclass('public.doctors') is null or to_regclass('public.pharmacies') is null
     or to_regclass('public.clinics') is null or to_regclass('public.doctor_specialties') is null then
    raise exception 'Missing base table. Nothing was changed.';
  end if;

  if not exists (select 1 from information_schema.columns
                  where table_schema='public' and table_name='provider_applications' and column_name='license_checked_at')
     or not exists (select 1 from information_schema.columns
                  where table_schema='public' and table_name='doctors' and column_name='license_verified_at')
     or not exists (select 1 from information_schema.columns
                  where table_schema='public' and table_name='pharmacies' and column_name='reviewed_at') then
    raise exception 'Expected license/review columns are missing. Nothing was changed.';
  end if;

  if not has_table_privilege('public.platform_admins','INSERT') then
    raise exception 'This connection cannot write platform_admins. Use the SQL editor as the project owner. Nothing was changed.';
  end if;

  select count(*) into v_matches from auth.users
   where lower(email) = v_email and email_confirmed_at is not null;
  if v_matches = 0 then
    raise exception 'No confirmed account with that email. Nothing was changed.';
  elsif v_matches > 1 then
    raise exception 'More than one confirmed account uses that email. Nothing was changed.';
  end if;

  select id into v_uid from auth.users
   where lower(email) = v_email and email_confirmed_at is not null;

  if not exists (select 1 from auth.users where id = v_uid and last_sign_in_at is not null) then
    raise exception 'That account has never signed in. Sign in on the site once, then run this again. Nothing was changed.';
  end if;

  if exists (select 1 from public.platform_admins where user_id <> v_uid) then
    raise exception 'A different admin already exists. Nothing was changed.';
  end if;

  insert into public.platform_admins (user_id) values (v_uid) on conflict (user_id) do nothing;

  select count(*) into v_admins from public.platform_admins;
  if v_admins <> 1 then
    raise exception 'Expected exactly one admin, found %. Nothing was changed.', v_admins;
  end if;
end $$;
do $$
declare n int;
begin
  select count(*) into n from public.platform_admins;
  if n <> 1 then raise exception 'End check: expected exactly one admin, found %. Rolling back.', n; end if;
end $$;
commit;

select (select count(*) from public.platform_admins) as admins,
       (select count(*) from pg_trigger where not tgisinternal and tgname like 'tabibi_guard%') as guard_triggers;

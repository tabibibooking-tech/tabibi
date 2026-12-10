-- READ-ONLY. Changes nothing. Run once, copy the single result cell (or screenshot it) and send it back.
-- Output has no personal records, no keys and no email addresses: only table/policy/column names, rules, and counts.
select jsonb_pretty(jsonb_build_object(
  'postgres', current_setting('server_version'),
  'tables_present', (select coalesce(jsonb_agg(t order by t),'[]') from unnest(array['provider_applications','platform_admins','doctors','clinics','pharmacies','doctor_specialties','availability_slots']) t where to_regclass('public.'||t) is not null),
  'columns_present', (select coalesce(jsonb_object_agg(table_name, cols),'{}') from (
      select table_name, jsonb_agg(column_name order by ordinal_position) cols from information_schema.columns
      where table_schema='public' and table_name in ('provider_applications','pharmacies','doctors','clinics','platform_admins') group by table_name) c),
  'rls_enabled', (select coalesce(jsonb_object_agg(relname, relrowsecurity),'{}') from pg_class where relnamespace='public'::regnamespace and relname in ('provider_applications','platform_admins','doctors','clinics','pharmacies')),
  'policies', (select coalesce(jsonb_agg(jsonb_build_object('table',schemaname||'.'||tablename,'name',policyname,'cmd',cmd,'roles',roles,'using',qual,'check',with_check) order by tablename, policyname),'[]')
      from pg_policies where (schemaname='public' and tablename in ('provider_applications','platform_admins','doctors','clinics','pharmacies','doctor_specialties'))
         or (schemaname='storage' and tablename in ('objects','buckets'))),
  'table_grants', (select coalesce(jsonb_agg(jsonb_build_object('table',table_name,'role',grantee,'privs',privs) order by table_name, grantee),'[]') from (
      select table_name, grantee, string_agg(privilege_type, ',' order by privilege_type) privs from information_schema.role_table_grants
      where table_schema='public' and table_name in ('provider_applications','platform_admins','doctors','clinics','pharmacies') and grantee in ('anon','authenticated','public') group by 1,2) g),
  'column_grants', (select coalesce(jsonb_agg(distinct jsonb_build_object('table',table_name,'role',grantee,'priv',privilege_type)),'[]') from information_schema.column_privileges
      where table_schema='public' and table_name in ('provider_applications','doctors','clinics','pharmacies') and grantee in ('anon','authenticated') and privilege_type in ('UPDATE','INSERT')
        and column_name in ('status','license_verified','is_verified','is_active','license_checked_at','admin_note')),
  'triggers', (select coalesce(jsonb_agg(jsonb_build_object('table',event_object_table,'name',trigger_name) order by 1),'[]') from (select distinct event_object_table, trigger_name from information_schema.triggers where trigger_schema='public' and event_object_table in ('provider_applications','doctors','clinics','pharmacies')) x),
  'functions_existing', (select coalesce(jsonb_agg(proname order by proname),'[]') from pg_proc where pronamespace='public'::regnamespace and (proname in ('is_platform_admin','review_provider_application','review_pharmacy','tabibi_guard_application_review_fields') or proname like 'approve%' or proname like 'review%')),
  'is_platform_admin_body', (select pg_get_functiondef(oid) from pg_proc where pronamespace='public'::regnamespace and proname='is_platform_admin' limit 1),
  'license_bucket', (select coalesce(jsonb_build_object('exists',true,'public',public,'file_size_limit',file_size_limit),'{"exists":false}') from storage.buckets where id='provider-licenses' union all select '{"exists":false}'::jsonb limit 1),
  'other_buckets', (select coalesce(jsonb_agg(jsonb_build_object('id',id,'public',public)),'[]') from storage.buckets where id <> 'provider-licenses'),
  'counts', jsonb_build_object('admins',(select count(*) from public.platform_admins),'applications',(select count(*) from public.provider_applications),'doctors',(select count(*) from public.doctors),'pharmacies',(select count(*) from public.pharmacies))
)) as tabibi_preflight;

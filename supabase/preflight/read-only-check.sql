-- READ-ONLY. Changes nothing. Paste in Supabase SQL Editor and send back the result (one row per check).
select 'tables' as check, string_agg(table_name, ', ' order by table_name) as result
  from information_schema.tables where table_schema='public' and table_name in ('provider_applications','platform_admins','doctors','clinics','pharmacies','doctor_specialties','availability_slots')
union all
select 'provider_applications columns', string_agg(column_name, ', ' order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='provider_applications'
union all
select 'provider_applications policies', string_agg(policyname || ' [' || cmd || ']', '; ' order by policyname) from pg_policies where schemaname='public' and tablename='provider_applications'
union all
select 'platform_admins policies', string_agg(policyname || ' [' || cmd || ']', '; ') from pg_policies where schemaname='public' and tablename='platform_admins'
union all
select 'admins count', count(*)::text from public.platform_admins
union all
select 'license bucket exists', (exists (select 1 from storage.buckets where id='provider-licenses'))::text
union all
select 'name clashes (should be empty)', string_agg(proname, ', ') from pg_proc where pronamespace='public'::regnamespace and proname in ('review_provider_application','review_pharmacy','tabibi_guard_application_review_fields');

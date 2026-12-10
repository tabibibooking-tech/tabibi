-- READ-ONLY. Run after the delta (and after make-admin). One cell back, no emails/ids/keys.
select jsonb_pretty(jsonb_build_object(
  'admins', (select count(*) from public.platform_admins),
  'triggers', (select coalesce(jsonb_agg(distinct jsonb_build_object('table',event_object_table,'name',trigger_name)),'[]') from information_schema.triggers where trigger_schema='public' and trigger_name like 'tabibi_guard%'),
  'review_functions', (select coalesce(jsonb_agg(jsonb_build_object('fn',proname,'security_definer',prosecdef,'who_can_execute',(select coalesce(jsonb_agg(distinct coalesce(nullif(r.rolname,''),'public')),'[]') from aclexplode(coalesce(proacl, acldefault('f',proowner))) a left join pg_roles r on r.oid=a.grantee where a.privilege_type='EXECUTE'))),'[]') from pg_proc where pronamespace='public'::regnamespace and proname in ('review_provider_application','review_pharmacy')),
  'availability_slots_policies', (select coalesce(jsonb_agg(jsonb_build_object('name',policyname,'cmd',cmd,'roles',roles,'using',qual,'check',with_check) order by policyname),'[]') from pg_policies where schemaname='public' and tablename='availability_slots')
)) as tabibi_postcheck;

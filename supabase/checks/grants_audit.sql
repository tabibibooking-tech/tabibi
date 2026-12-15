-- A policy without the matching privilege is a dead feature: Postgres checks the
-- privilege before the policy, so the screen shows an error the doctor reads as
-- "the platform is broken". Three features died this way in one afternoon
-- (booking updates, doctor notifications, doctor specialties).
--
-- Run after any migration that adds a table or a policy. Empty result = clean.
-- has_table_privilege is used rather than the grant catalogue because it accounts
-- for role membership and for grants made to PUBLIC.
with pol as (
  select c.relname as table_name,
         p.polcmd as cmd,
         case when p.polroles = '{0}' then 'public' else r.rolname end as role_name
  from pg_policy p
  join pg_class c on c.oid = p.polrelid
  join pg_namespace n on n.oid = c.relnamespace
  left join pg_roles r on r.oid = any(p.polroles)
  where n.nspname = 'public'
),
need as (
  select distinct table_name, role_name,
         case cmd when 'r' then 'SELECT' when 'a' then 'INSERT'
                  when 'w' then 'UPDATE' when 'd' then 'DELETE'
                  else 'SELECT' end as privilege
  from pol
)
select n.table_name, n.role_name, n.privilege, 'policy needs this privilege' as problem
from need n
where (n.role_name = 'public'
        and not (has_table_privilege('anon', format('public.%I', n.table_name), n.privilege)
                 and has_table_privilege('authenticated', format('public.%I', n.table_name), n.privilege)))
   or (n.role_name <> 'public'
        and not has_table_privilege(n.role_name, format('public.%I', n.table_name), n.privilege))
union all
select c.relname, 'anyone', '-', 'table has no row level security'
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
order by 1,2,3;

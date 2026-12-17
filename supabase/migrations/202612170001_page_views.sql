-- A counter that costs nothing and needs no new account: the site writes one row
-- per page view through the anon key, and only the service role can read them.
create table if not exists public.page_views (
  id bigserial primary key,
  path text not null,
  referrer text,
  lang text,
  utm_source text,
  utm_medium text,
  utm_campaign text,
  utm_content text,
  created_at timestamptz not null default now()
);

create index if not exists page_views_created_idx on public.page_views (created_at desc);
create index if not exists page_views_path_idx on public.page_views (path, created_at desc);

alter table public.page_views enable row level security;

drop policy if exists "Anyone may record a view" on public.page_views;
create policy "Anyone may record a view" on public.page_views
  for insert to anon, authenticated with check (true);

-- No select policy: nobody but the service role reads the traffic.
grant insert on public.page_views to anon, authenticated;
grant select, insert, delete on public.page_views to service_role;
grant usage, select on sequence public.page_views_id_seq to anon, authenticated, service_role;

create or replace function public.tabibi_views_summary(p_days int default 7)
returns table (path text, lang text, utm_source text, views bigint)
language sql
security definer
set search_path to ''
as $fn$
  select v.path, coalesce(v.lang,'-') as lang, coalesce(v.utm_source,'-') as utm_source, count(*) as views
  from public.page_views v
  where v.created_at >= now() - (p_days || ' days')::interval
  group by 1,2,3
  order by 4 desc;
$fn$;

revoke all on function public.tabibi_views_summary(int) from public, anon, authenticated;
grant execute on function public.tabibi_views_summary(int) to service_role;

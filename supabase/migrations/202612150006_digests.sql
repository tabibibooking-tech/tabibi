-- Email is a digest, not a message per booking: a thousand doctors on a free
-- sending tier cannot take one email per appointment. The portal notification
-- stays instant; email summarises.
create or replace function public.tabibi_doctor_digest(p_doctor_id uuid, p_kind text default 'digest')
returns jsonb
language sql
security definer
set search_path to ''
as $fn$
  with doc as (
    select d.id, d.full_name, u.email
    from public.doctors d
    left join auth.users u on u.id = d.user_id
    where d.id = p_doctor_id
  ),
  items as (
    select b.patient_name, b.patient_phone, s.starts_at, b.status
    from public.booking_requests b
    join public.availability_slots s on s.id = b.slot_id
    where b.doctor_id = p_doctor_id
      and b.status = 'confirmed'
      and (
        (p_kind = 'digest' and b.created_at > now() - interval '24 hours')
        or (p_kind = 'tomorrow' and s.starts_at >= date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' + interval '1 day'
            and s.starts_at < date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' + interval '2 days')
      )
    order by s.starts_at
  )
  select case when (select count(*) from items) = 0 then null else
    jsonb_build_object(
      'doctor_id', doc.id,
      'doctor_name', doc.full_name,
      'doctor_email', doc.email,
      'kind', p_kind,
      'items', coalesce((select jsonb_agg(to_jsonb(items)) from items), '[]'::jsonb)
    ) end
  from doc;
$fn$;

revoke all on function public.tabibi_doctor_digest(uuid, text) from public, anon, authenticated;
grant execute on function public.tabibi_doctor_digest(uuid, text) to service_role;

-- Which doctors have something to say right now.
create or replace function public.tabibi_digest_targets(p_kind text default 'digest')
returns setof uuid
language sql
security definer
set search_path to ''
as $fn$
  select d.id
  from public.doctors d
  where d.is_active and d.license_verified
    and (
      (p_kind = 'digest' and exists (
        select 1 from public.booking_requests b
        where b.doctor_id = d.id and b.status = 'confirmed'
          and b.created_at > now() - interval '24 hours'))
      or (p_kind = 'tomorrow' and exists (
        select 1 from public.booking_requests b
        join public.availability_slots s on s.id = b.slot_id
        where b.doctor_id = d.id and b.status = 'confirmed'
          and s.starts_at >= date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' + interval '1 day'
          and s.starts_at < date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' + interval '2 days'))
    );
$fn$;

revoke all on function public.tabibi_digest_targets(text) from public, anon, authenticated;
grant execute on function public.tabibi_digest_targets(text) to service_role;

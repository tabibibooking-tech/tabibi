-- The number that decides whether a doctor renews: his own bookings this month,
-- and what his area and specialty did. Counted from the booking rows themselves,
-- only bookings whose time has passed, cancelled kept apart.
create or replace function public.tabibi_doctor_month_summary(p_doctor_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_doctor public.doctors;
  v_month_start timestamptz;
  v_area_confirmed int;
  v_area_specialty int;
  v_own_confirmed int;
  v_own_cancelled int;
  v_specialty_id uuid;
begin
  select * into v_doctor from public.doctors d
   where d.id = p_doctor_id
     and exists (select 1 from public.doctors x where x.id = d.id and x.user_id = (select auth.uid()));
  if not found then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  -- First moment of the current month in Cairo.
  v_month_start := date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo';

  select ds.specialty_id into v_specialty_id
  from public.doctor_specialties ds where ds.doctor_id = p_doctor_id limit 1;

  select count(*) into v_own_confirmed
  from public.booking_requests b
  join public.availability_slots s on s.id = b.slot_id
  where b.doctor_id = p_doctor_id and b.status = 'confirmed'
    and s.starts_at >= v_month_start and s.starts_at < now();

  select count(*) into v_own_cancelled
  from public.booking_requests b
  join public.availability_slots s on s.id = b.slot_id
  where b.doctor_id = p_doctor_id and b.status = 'cancelled'
    and s.starts_at >= v_month_start;

  select count(*) into v_area_confirmed
  from public.booking_requests b
  join public.availability_slots s on s.id = b.slot_id
  join public.doctors d on d.id = b.doctor_id
  where v_doctor.area_id is not null and d.area_id = v_doctor.area_id
    and d.is_active and d.license_verified
    and b.status = 'confirmed' and s.starts_at >= v_month_start and s.starts_at < now();

  if v_specialty_id is null then
    v_area_specialty := 0;
  else
    select count(*) into v_area_specialty
    from public.booking_requests b
    join public.availability_slots s on s.id = b.slot_id
    join public.doctors d on d.id = b.doctor_id
    join public.doctor_specialties ds on ds.doctor_id = d.id and ds.specialty_id = v_specialty_id
    where v_doctor.area_id is not null and d.area_id = v_doctor.area_id
      and d.is_active and d.license_verified
      and b.status = 'confirmed' and s.starts_at >= v_month_start and s.starts_at < now();
  end if;

  return jsonb_build_object(
    'month', to_char(v_month_start at time zone 'Africa/Cairo', 'YYYY-MM'),
    'own_confirmed', v_own_confirmed,
    'own_cancelled', v_own_cancelled,
    'area_confirmed', coalesce(v_area_confirmed, 0),
    'area_specialty_confirmed', coalesce(v_area_specialty, 0),
    'area_name', (select name_ar from public.areas where id = v_doctor.area_id),
    'specialty_name', (select name_ar from public.specialties where id = v_specialty_id)
  );
end;
$fn$;

revoke all on function public.tabibi_doctor_month_summary(uuid) from public, anon;
grant execute on function public.tabibi_doctor_month_summary(uuid) to authenticated;

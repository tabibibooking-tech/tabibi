-- The monthly email's payload: the same numbers the doctor sees in his portal,
-- read with the service role because there is no signed-in user when a batch
-- send runs.
create or replace function public.tabibi_month_digest(p_doctor_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_doctor public.doctors;
  v_month_start timestamptz;
  v_specialty_id uuid;
  v_own_confirmed int;
  v_own_cancelled int;
  v_area_confirmed int;
  v_area_specialty int;
  v_email text;
begin
  select * into v_doctor from public.doctors d where d.id = p_doctor_id;
  if not found then return null; end if;
  select u.email into v_email from auth.users u where u.id = v_doctor.user_id;
  if v_email is null then return null; end if;

  v_month_start := date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo';
  select ds.specialty_id into v_specialty_id from public.doctor_specialties ds where ds.doctor_id = p_doctor_id limit 1;

  select count(*) into v_own_confirmed from public.booking_requests b
   join public.availability_slots s on s.id = b.slot_id
   where b.doctor_id = p_doctor_id and b.status = 'confirmed'
     and s.starts_at >= v_month_start and s.starts_at < now();

  select count(*) into v_own_cancelled from public.booking_requests b
   join public.availability_slots s on s.id = b.slot_id
   where b.doctor_id = p_doctor_id and b.status = 'cancelled' and s.starts_at >= v_month_start;

  select count(*) into v_area_confirmed from public.booking_requests b
   join public.availability_slots s on s.id = b.slot_id
   join public.doctors d on d.id = b.doctor_id
   where v_doctor.area_id is not null and d.area_id = v_doctor.area_id
     and d.is_active and d.license_verified
     and b.status = 'confirmed' and s.starts_at >= v_month_start and s.starts_at < now();

  select count(*) into v_area_specialty from public.booking_requests b
   join public.availability_slots s on s.id = b.slot_id
   join public.doctors d on d.id = b.doctor_id
   join public.doctor_specialties ds on ds.doctor_id = d.id and ds.specialty_id = v_specialty_id
   where v_specialty_id is not null and v_doctor.area_id is not null and d.area_id = v_doctor.area_id
     and d.is_active and d.license_verified
     and b.status = 'confirmed' and s.starts_at >= v_month_start and s.starts_at < now();

  return jsonb_build_object(
    'doctor_id', p_doctor_id,
    'doctor_name', v_doctor.full_name,
    'doctor_email', v_email,
    'month', to_char(v_month_start at time zone 'Africa/Cairo', 'YYYY-MM'),
    'own_confirmed', v_own_confirmed,
    'own_cancelled', v_own_cancelled,
    'area_confirmed', v_area_confirmed,
    'area_specialty_confirmed', v_area_specialty,
    'area_name', (select name_ar from public.areas where id = v_doctor.area_id),
    'specialty_name', (select name_ar from public.specialties where id = v_specialty_id)
  );
end;
$fn$;

revoke all on function public.tabibi_month_digest(uuid) from public, anon, authenticated;
grant execute on function public.tabibi_month_digest(uuid) to service_role;

create or replace function public.tabibi_month_digest_targets()
returns setof uuid
language sql
security definer
set search_path to ''
as $fn$
  select d.id from public.doctors d
  where d.is_active and d.license_verified
    and exists (select 1 from auth.users u where u.id = d.user_id);
$fn$;

revoke all on function public.tabibi_month_digest_targets() from public, anon, authenticated;
grant execute on function public.tabibi_month_digest_targets() to service_role;

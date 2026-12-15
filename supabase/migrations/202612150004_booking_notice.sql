-- The facts the notification email needs, assembled in one place so the edge
-- function never has to trust or re-derive them. Service role only: it returns
-- a patient's phone number and a doctor's address.
create or replace function public.tabibi_booking_notice(p_booking_id uuid, p_kind text default 'booking')
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v jsonb;
begin
  select jsonb_build_object(
    'booking_id', b.id,
    'kind', coalesce(p_kind, 'booking'),
    'status', b.status,
    'patient_name', b.patient_name,
    'patient_phone', b.patient_phone,
    'note', b.note,
    'starts_at', s.starts_at,
    'doctor_name', d.full_name,
    'doctor_email', u.email,
    'patient_email', pu.email
  )
  into v
  from public.booking_requests b
  join public.doctors d on d.id = b.doctor_id
  left join public.availability_slots s on s.id = b.slot_id
  left join auth.users u on u.id = d.user_id
  left join auth.users pu on pu.id = b.patient_user_id
  where b.id = p_booking_id;
  return v;
end;
$fn$;

revoke all on function public.tabibi_booking_notice(uuid, text) from public, anon, authenticated;
grant execute on function public.tabibi_booking_notice(uuid, text) to service_role;

-- Booking becomes automatic: a patient who books a published slot gets it
-- confirmed at that moment and the slot is taken. The doctor is no longer a
-- gate; his only action is to cancel, which frees the slot and tells the patient.

-- 1. Atomic booking. A plain insert cannot do this: the insert policy only
--    accepts status 'pending', and two patients racing for one slot both pass
--    a check-then-insert. This locks the slot row, flips it, then writes the
--    confirmed booking.
create or replace function public.tabibi_book_slot(
  p_slot uuid, p_name text, p_phone text, p_note text default null
) returns uuid
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_slot public.availability_slots;
  v_booking uuid;
begin
  if auth.uid() is null then
    raise exception 'sign_in_required' using errcode = 'P0001';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 or coalesce(length(trim(p_phone)), 0) < 7 then
    raise exception 'contact_required' using errcode = 'P0001';
  end if;

  select s.* into v_slot
  from public.availability_slots s
  join public.doctors d on d.id = s.doctor_id
  where s.id = p_slot
    and s.is_available
    and s.starts_at > now()
    and s.starts_at <= now() + interval '14 days'
    and d.is_active
    and d.license_verified
  for update of s;

  if not found then
    raise exception 'slot_unavailable' using errcode = 'P0001';
  end if;

  update public.availability_slots set is_available = false where id = v_slot.id;

  insert into public.booking_requests
    (slot_id, doctor_id, patient_user_id, patient_name, patient_phone, note, status)
  values
    (v_slot.id, v_slot.doctor_id, auth.uid(), trim(p_name), trim(p_phone),
     nullif(trim(coalesce(p_note, '')), ''), 'confirmed')
  returning id into v_booking;

  return v_booking;
end;
$fn$;

revoke all on function public.tabibi_book_slot(uuid, text, text, text) from public;
grant execute on function public.tabibi_book_slot(uuid, text, text, text) to authenticated;

-- 2. Cancelling a booking puts the slot back on sale, unless the time has passed.
create or replace function public.update_booking_status(p_booking_id uuid, p_new_status text)
returns void
language plpgsql
set search_path to ''
as $function$
declare
  v_booking public.booking_requests;
begin
  if p_new_status is null or p_new_status not in ('confirmed','cancelled','completed') then
    raise exception 'Invalid booking status';
  end if;
  update public.booking_requests
  set status = p_new_status, updated_at = now()
  where id = p_booking_id
  returning * into v_booking;
  if not found then raise exception 'Booking request not found or not authorized'; end if;

  if p_new_status = 'cancelled' and v_booking.slot_id is not null then
    update public.availability_slots
    set is_available = true
    where id = v_booking.slot_id and starts_at > now();
  end if;
end;
$function$;

-- 3. A slot that carries a confirmed booking cannot be taken off sale. Hiding it
--    would leave a patient arriving at a closed clinic; the doctor must cancel
--    the booking first, and cancelling tells the patient.
create or replace function public.tabibi_guard_booked_slot()
returns trigger
language plpgsql
security definer
set search_path to ''
as $fn$
begin
  if old.is_available and not new.is_available
     and exists (
       select 1 from public.booking_requests b
       where b.slot_id = old.id and b.status in ('confirmed','pending')
     ) then
    raise exception 'slot_has_booking' using errcode = 'P0001';
  end if;
  return new;
end;
$fn$;

drop trigger if exists tabibi_guard_booked_slot_trg on public.availability_slots;
create trigger tabibi_guard_booked_slot_trg
  before update on public.availability_slots
  for each row execute function public.tabibi_guard_booked_slot();

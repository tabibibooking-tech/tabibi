-- Fixes found by running the booking loop end to end on 2026-12-15.
--
-- 1. Doctors and patients could not change a booking's status: the RLS policy
--    existed but the table-level UPDATE privilege was never granted to the
--    authenticated role, so every confirm, cancel and complete failed with
--    "permission denied for table booking_requests".
grant update on public.booking_requests to authenticated;

-- 2. Once a slot was booked it became is_available = false, and the only
--    public read policy on availability_slots filters on is_available = true.
--    So the patient who booked it could no longer read the slot, and their own
--    booking list showed "الموعد: غير متاح" for their own appointment.
drop policy if exists "Patients can read slots they booked" on public.availability_slots;
create policy "Patients can read slots they booked" on public.availability_slots
  for select using (
    exists (
      select 1 from public.booking_requests b
       where b.slot_id = availability_slots.id
         and b.patient_user_id = auth.uid()
    )
  );

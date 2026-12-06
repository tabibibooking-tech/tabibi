-- Security and policy cleanup for Tabibi Booking.
drop policy if exists "Doctors can view their own slots" on public.availability_slots;
drop policy if exists "Public can view available slots of listed doctors" on public.availability_slots;
create policy "Users can view public slots or their own slots" on public.availability_slots
for select to anon, authenticated using (
  (
    is_available = true and starts_at > now()
    and exists (select 1 from public.doctors d where d.id = doctor_id and d.is_active = true and d.license_verified = true)
  )
  or exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);

drop policy if exists "Patients can view their own booking requests" on public.booking_requests;
drop policy if exists "Doctors can view requests assigned to them" on public.booking_requests;
create policy "Patients and assigned doctors can view booking requests" on public.booking_requests
for select to authenticated using (
  patient_user_id = (select auth.uid())
  or exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);

-- Trigger execution does not require callers to invoke this function via RPC.
revoke execute on function public.sync_slot_after_booking() from public, anon, authenticated;

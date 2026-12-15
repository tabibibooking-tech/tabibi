-- Same class of gap as the notifications table: policies existed, but the
-- signed-in role had no table privilege, so a doctor could not save a specialty.
grant select, insert, delete on public.doctor_specialties to authenticated;
grant select, insert, update, delete on public.doctor_specialties to service_role;
grant select on public.specialties to anon, authenticated;

-- The only insert policy was for admins, so a doctor could not set his own.
drop policy if exists "Doctors set their own specialty" on public.doctor_specialties;
create policy "Doctors set their own specialty" on public.doctor_specialties
  for insert to authenticated
  with check (exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid())));

drop policy if exists "Doctors clear their own specialty" on public.doctor_specialties;
create policy "Doctors clear their own specialty" on public.doctor_specialties
  for delete to authenticated
  using (exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid())));

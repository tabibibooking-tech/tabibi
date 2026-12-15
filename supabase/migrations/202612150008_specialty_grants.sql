-- Same class of gap as the notifications table: policies existed, but the
-- signed-in role had no table privilege, so a doctor could not save a specialty.
grant select, insert, delete on public.doctor_specialties to authenticated;
grant select, insert, update, delete on public.doctor_specialties to service_role;
grant select on public.specialties to anon, authenticated;

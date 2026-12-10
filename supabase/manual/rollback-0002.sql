-- Undo 202612100002: removes the three guard triggers and their functions. Review functions stay (same behavior as 0001).
-- Does not touch data, policies, storage or admins. To remove an admin by mistake, use the dashboard Table editor on platform_admins.
begin;
drop trigger if exists tabibi_guard_application_review_fields on public.provider_applications;
drop trigger if exists tabibi_guard_doctor_license_fields on public.doctors;
drop trigger if exists tabibi_guard_pharmacy_review_fields on public.pharmacies;
drop function if exists public.tabibi_guard_application_review_fields();
drop function if exists public.tabibi_guard_doctor_license_fields();
drop function if exists public.tabibi_guard_pharmacy_review_fields();
commit;

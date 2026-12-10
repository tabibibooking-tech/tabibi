-- Tabibi Booking step 1 of the staged release: guard triggers ONLY. No admin is granted here.
-- Apply this together with (or before) 202612100003. Until an admin exists, nothing can be approved,
-- so this state fails closed: no approval path is open at all.
-- One transaction. Safe to run more than once.
begin;

do $$
begin
  if to_regclass('public.provider_applications') is null or to_regclass('public.platform_admins') is null
     or to_regclass('public.doctors') is null or to_regclass('public.pharmacies') is null
     or to_regclass('public.clinics') is null or to_regclass('public.doctor_specialties') is null then
    raise exception 'Missing base table. Nothing was changed.';
  end if;
end $$;

-- 1. Review fields on an application can only be written by an admin (or the dashboard). Applicants can still edit their own details.
create or replace function public.tabibi_guard_application_review_fields()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not exists (select 1 from public.platform_admins a where a.user_id = auth.uid()) then
    if tg_op = 'INSERT' then
      new.license_checked_at := null; new.license_checked_by := null; new.admin_note := null; new.reviewed_at := null;
    else
      new.license_checked_at := old.license_checked_at; new.license_checked_by := old.license_checked_by;
      new.admin_note := old.admin_note; new.reviewed_at := old.reviewed_at;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.tabibi_guard_application_review_fields() from public, anon, authenticated;
drop trigger if exists tabibi_guard_application_review_fields on public.provider_applications;
create trigger tabibi_guard_application_review_fields before insert or update on public.provider_applications
for each row execute function public.tabibi_guard_application_review_fields();

-- 2. A doctor cannot edit the verification stamp or the verified license number on their own listing.
create or replace function public.tabibi_guard_doctor_license_fields()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not exists (select 1 from public.platform_admins a where a.user_id = auth.uid()) then
    if tg_op = 'INSERT' then
      new.license_verified := false; new.license_verified_at := null; new.license_verified_by := null;
    else
      new.license_verified := old.license_verified; new.license_verified_at := old.license_verified_at;
      new.license_verified_by := old.license_verified_by; new.license_number := old.license_number;
      new.user_id := old.user_id;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.tabibi_guard_doctor_license_fields() from public, anon, authenticated;
drop trigger if exists tabibi_guard_doctor_license_fields on public.doctors;
create trigger tabibi_guard_doctor_license_fields before insert or update on public.doctors
for each row execute function public.tabibi_guard_doctor_license_fields();

-- 3. A pharmacy owner cannot write the admin review note or review time.
create or replace function public.tabibi_guard_pharmacy_review_fields()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not exists (select 1 from public.platform_admins a where a.user_id = auth.uid()) then
    if tg_op = 'INSERT' then
      new.review_note := null; new.reviewed_at := null;
    else
      new.review_note := old.review_note; new.reviewed_at := old.reviewed_at;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.tabibi_guard_pharmacy_review_fields() from public, anon, authenticated;
drop trigger if exists tabibi_guard_pharmacy_review_fields on public.pharmacies;
create trigger tabibi_guard_pharmacy_review_fields before insert or update on public.pharmacies
for each row execute function public.tabibi_guard_pharmacy_review_fields();

do $$
declare n int;
begin
  select count(*) into n from pg_trigger where not tgisinternal and tgname in
    ('tabibi_guard_application_review_fields','tabibi_guard_doctor_license_fields','tabibi_guard_pharmacy_review_fields');
  if n <> 3 then raise exception 'End check: expected 3 guard triggers, found %. Rolling back.', n; end if;
end $$;
commit;

select (select count(*) from public.platform_admins) as admins,
       (select count(*) from pg_trigger where not tgisinternal and tgname like 'tabibi_guard%') as guard_triggers;

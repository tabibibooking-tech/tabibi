-- Bulk availability upserts on (doctor_id, starts_at); the unique index for that
-- already exists as availability_slots_unique_doctor_start, so nothing to add.

-- Anonymous visitors read available slots through a policy that also evaluates
-- "Patients can read slots they booked" for role public; that policy calls this
-- function, and anon had no EXECUTE on it, so the whole public slot list failed
-- with "permission denied for function tabibi_is_my_booked_slot".
grant execute on function public.tabibi_is_my_booked_slot(uuid) to anon, authenticated;

-- The repo migrations that add the review guards had never been applied to the
-- live database: a doctor could update their own row and set license_verified,
-- and an applicant could write their own review fields. Same definitions as
-- 202612100002 / 202612100003, re-stated here so a fresh database gets them too.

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

create or replace function public.tabibi_guard_application_license_swap()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null
     and not exists (select 1 from public.platform_admins a where a.user_id = auth.uid())
     and (new.license_document_path is distinct from old.license_document_path
          or new.license_number is distinct from old.license_number)
     and old.status not in ('rejected', 'needs_info') then
    raise exception 'license_locked' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.tabibi_guard_application_license_swap() from public, anon, authenticated;
drop trigger if exists tabibi_guard_application_license_swap on public.provider_applications;
create trigger tabibi_guard_application_license_swap before update on public.provider_applications
for each row execute function public.tabibi_guard_application_license_swap();

create or replace function public.tabibi_guard_pharmacy_license_swap()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null
     and not exists (select 1 from public.platform_admins a where a.user_id = auth.uid())
     and (new.license_document_path is distinct from old.license_document_path
          or new.license_number is distinct from old.license_number)
     and old.reviewed_at is not null then
    raise exception 'license_locked' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.tabibi_guard_pharmacy_license_swap() from public, anon, authenticated;
drop trigger if exists tabibi_guard_pharmacy_license_swap on public.pharmacies;
create trigger tabibi_guard_pharmacy_license_swap before update on public.pharmacies
for each row execute function public.tabibi_guard_pharmacy_license_swap();


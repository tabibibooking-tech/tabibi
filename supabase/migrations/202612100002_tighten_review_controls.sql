-- DELTA for the production state observed in the Dec 10 read-only check (license columns, private bucket, review functions already present).
-- Not a replacement baseline: on a fresh database run 0001 first, then this file. Do not rerun 0001 on production.
-- Tabibi Booking: DELTA migration. Production already has the license columns, the private bucket and
-- review functions from an earlier run. This file only tightens what that run left open. It does not touch
-- availability_slots, is_platform_admin(), auth settings, existing policies, data, or the storage bucket.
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

-- 4. Re-state the two approval functions (same names the site calls) and lock who can run them.
create or replace function public.review_provider_application(p_application_id uuid, p_decision text, p_note text default null)
returns text language plpgsql security definer set search_path = public as $$
declare a public.provider_applications%rowtype; v_doctor_id uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.platform_admins where user_id = auth.uid()) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve','reject','needs_info') then raise exception 'invalid_decision'; end if;
  select * into a from public.provider_applications where id = p_application_id for update;
  if not found then raise exception 'application_not_found'; end if;
  if p_decision <> 'approve' then
    update public.provider_applications
       set status = case p_decision when 'reject' then 'rejected' else 'needs_info' end,
           admin_note = nullif(trim(coalesce(p_note,'')),''), reviewed_at = now(), updated_at = now()
     where id = a.id;
    return p_decision;
  end if;
  if coalesce(trim(a.license_number),'') = '' then raise exception 'license_number_required'; end if;
  if a.provider_type = 'doctor' then
    insert into public.doctors (user_id, full_name, professional_title, governorate, city, phone_public, bio,
                                license_number, license_verified, license_verified_at, license_verified_by, is_active)
    values (a.user_id, a.display_name, coalesce(nullif(trim(a.professional_title),''),'طبيب'), a.governorate, a.city, a.phone, a.bio,
            a.license_number, true, now(), auth.uid(), true)
    on conflict (user_id) do update set
      full_name = excluded.full_name, professional_title = excluded.professional_title, governorate = excluded.governorate,
      city = excluded.city, phone_public = excluded.phone_public, bio = excluded.bio, license_number = excluded.license_number,
      license_verified = true, license_verified_at = now(), license_verified_by = auth.uid(), is_active = true, updated_at = now()
    returning id into v_doctor_id;
    if a.specialty_id is not null then
      insert into public.doctor_specialties (doctor_id, specialty_id) values (v_doctor_id, a.specialty_id) on conflict do nothing;
    end if;
  else
    insert into public.clinics (owner_user_id, name, slug, address, city, phone, license_number, is_active, is_verified)
    values (a.user_id, a.display_name, 'provider-' || left(a.id::text, 8), a.address, concat_ws(' - ', a.city, a.area), a.phone, a.license_number, true, true)
    on conflict (slug) do update set name = excluded.name, address = excluded.address, city = excluded.city, phone = excluded.phone,
      license_number = excluded.license_number, is_active = true, is_verified = true;
  end if;
  update public.provider_applications
     set status='approved', license_checked_at=now(), license_checked_by=auth.uid(), reviewed_at=now(), updated_at=now()
   where id = a.id;
  return 'approved';
end $$;
revoke all on function public.review_provider_application(uuid,text,text) from public, anon;
grant execute on function public.review_provider_application(uuid,text,text) to authenticated;

create or replace function public.review_pharmacy(p_pharmacy_id uuid, p_decision text, p_note text default null)
returns text language plpgsql security definer set search_path = public as $$
declare p public.pharmacies%rowtype;
begin
  if auth.uid() is null or not exists (select 1 from public.platform_admins where user_id = auth.uid()) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve','reject') then raise exception 'invalid_decision'; end if;
  select * into p from public.pharmacies where id = p_pharmacy_id for update;
  if not found then raise exception 'pharmacy_not_found'; end if;
  if p_decision = 'approve' then
    if coalesce(trim(p.license_number),'') = '' then raise exception 'license_number_required'; end if;
    update public.pharmacies set is_active=true, is_verified=true, review_note=null, reviewed_at=now(), updated_at=now() where id = p.id;
  else
    update public.pharmacies set is_active=false, is_verified=false, review_note=nullif(trim(coalesce(p_note,'')),''), reviewed_at=now(), updated_at=now() where id = p.id;
  end if;
  return p_decision;
end $$;
revoke all on function public.review_pharmacy(uuid,text,text) from public, anon;
grant execute on function public.review_pharmacy(uuid,text,text) to authenticated;

commit;

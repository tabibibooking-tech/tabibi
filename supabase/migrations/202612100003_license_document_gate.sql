-- Tabibi Booking 202612100003: the server-side licence-document gate.
-- Delta for the observed production state. Three things, all server-side:
--   1. An approval is refused unless a licence document actually exists in the private
--      provider-licenses bucket, inside the applicant's own folder.
--   2. While an application is pending (or already approved), the applicant cannot swap the licence
--      number or the document path. What the admin opened is what gets approved.
--   3. Same two rules for pharmacies, locked once a review decision has been recorded.
-- The two review routines keep the same names, signatures, SECURITY DEFINER, search_path, admin check
-- and grants. Rejections still work with no document. One transaction. Safe to run more than once.
begin;

do $$
begin
  if to_regclass('public.provider_applications') is null or to_regclass('public.pharmacies') is null
     or to_regclass('storage.objects') is null or to_regclass('public.platform_admins') is null then
    raise exception 'Missing base object. Nothing was changed.';
  end if;
end $$;

-- Helper: true only when the path is set, the object exists in provider-licenses, and it sits in the
-- owner's own folder. Plain function, so it runs with the privileges of the review routine calling it.
create or replace function public.tabibi_license_document_ok(p_path text, p_owner uuid)
returns boolean language sql stable set search_path = public as $$
  select coalesce(trim(p_path), '') <> ''
     and p_owner is not null
     and exists (
       select 1 from storage.objects o
        where o.bucket_id = 'provider-licenses'
          and o.name = p_path
          and split_part(o.name, '/', 1) = p_owner::text
     );
$$;
revoke all on function public.tabibi_license_document_ok(text, uuid) from public, anon, authenticated;

-- 1. The applicant cannot swap the licence while the application is being reviewed or after approval.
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

-- 2. Same for a pharmacy once a decision has been recorded (reviewed_at is set).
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

create or replace function public.review_provider_application(
  p_application_id uuid,
  p_decision text,
  p_note text default null
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  a public.provider_applications%rowtype;
  v_doctor_id uuid;
begin
  if not public.is_platform_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject', 'needs_info') then
    raise exception 'invalid_decision';
  end if;

  select * into a from public.provider_applications where id = p_application_id for update;
  if not found then
    raise exception 'application_not_found';
  end if;

  if p_decision <> 'approve' then
    update public.provider_applications
       set status = case p_decision when 'reject' then 'rejected' else 'needs_info' end,
           admin_note = nullif(trim(coalesce(p_note, '')), ''),
           reviewed_at = now(),
           updated_at = now()
     where id = a.id;
    return p_decision;
  end if;

  if coalesce(trim(a.license_number), '') = '' then
    raise exception 'license_number_required';
  end if;

  -- Gate: the licence document must exist in the private bucket, in the applicant's own folder.
  if coalesce(trim(a.license_document_path), '') = '' then
    raise exception 'license_document_required';
  end if;
  if not public.tabibi_license_document_ok(a.license_document_path, a.user_id) then
    raise exception 'license_document_missing';
  end if;

  if a.provider_type = 'doctor' then
    insert into public.doctors (
      user_id, full_name, professional_title, governorate, city, phone_public, bio,
      license_number, license_verified, license_verified_at, license_verified_by, is_active
    ) values (
      a.user_id, a.display_name, coalesce(nullif(trim(a.professional_title), ''), 'طبيب'),
      a.governorate, a.city, a.phone, a.bio,
      a.license_number, true, now(), auth.uid(), true
    )
    on conflict (user_id) do update set
      full_name = excluded.full_name,
      professional_title = excluded.professional_title,
      governorate = excluded.governorate,
      city = excluded.city,
      phone_public = excluded.phone_public,
      bio = excluded.bio,
      license_number = excluded.license_number,
      license_verified = true,
      license_verified_at = now(),
      license_verified_by = auth.uid(),
      is_active = true,
      updated_at = now()
    returning id into v_doctor_id;

    if a.specialty_id is not null then
      insert into public.doctor_specialties (doctor_id, specialty_id)
      values (v_doctor_id, a.specialty_id)
      on conflict do nothing;
    end if;
  else
    -- Clinics and hospitals both live in the clinics table: it is the only
    -- facility table in the schema and the public directory reads it.
    insert into public.clinics (
      owner_user_id, name, slug, address, city, phone, license_number, is_active, is_verified
    ) values (
      a.user_id, a.display_name, 'provider-' || left(a.id::text, 8), a.address,
      concat_ws(' - ', a.city, a.area), a.phone, a.license_number, true, true
    )
    on conflict (slug) do update set
      name = excluded.name,
      address = excluded.address,
      city = excluded.city,
      phone = excluded.phone,
      license_number = excluded.license_number,
      is_active = true,
      is_verified = true;
  end if;

  update public.provider_applications
     set status = 'approved',
         license_checked_at = now(),
         license_checked_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   where id = a.id;

  return 'approved';
end;
$$;
revoke all on function public.review_provider_application(uuid, text, text) from public, anon;
grant execute on function public.review_provider_application(uuid, text, text) to authenticated;

create or replace function public.review_pharmacy(
  p_pharmacy_id uuid,
  p_decision text,
  p_note text default null
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  p public.pharmacies%rowtype;
begin
  if not public.is_platform_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject') then
    raise exception 'invalid_decision';
  end if;

  select * into p from public.pharmacies where id = p_pharmacy_id for update;
  if not found then
    raise exception 'pharmacy_not_found';
  end if;

  if p_decision = 'approve' then
    if coalesce(trim(p.license_number), '') = '' then
      raise exception 'license_number_required';
    end if;
    update public.pharmacies
       set is_active = true, is_verified = true, review_note = null,
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  else
    update public.pharmacies
       set is_active = false, is_verified = false,
           review_note = nullif(trim(coalesce(p_note, '')), ''),
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  end if;
  return p_decision;
end;
$$;
revoke all on function public.review_pharmacy(uuid, text, text) from public, anon;
grant execute on function public.review_pharmacy(uuid, text, text) to authenticated;

revoke all on function public.review_provider_application(uuid, text, text) from public, anon;
grant execute on function public.review_provider_application(uuid, text, text) to authenticated;

create or replace function public.review_pharmacy(
  p_pharmacy_id uuid,
  p_decision text,
  p_note text default null
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  p public.pharmacies%rowtype;
begin
  if not public.is_platform_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject') then
    raise exception 'invalid_decision';
  end if;

  select * into p from public.pharmacies where id = p_pharmacy_id for update;
  if not found then
    raise exception 'pharmacy_not_found';
  end if;

  if p_decision = 'approve' then
    if coalesce(trim(p.license_number), '') = '' then
      raise exception 'license_number_required';
    end if;
    -- Gate: the licence document must exist in the private bucket, in the owner's own folder.
    if coalesce(trim(p.license_document_path), '') = '' then
      raise exception 'license_document_required';
    end if;
    if not public.tabibi_license_document_ok(p.license_document_path, p.owner_user_id) then
      raise exception 'license_document_missing';
    end if;
    update public.pharmacies
       set is_active = true, is_verified = true, review_note = null,
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  else
    update public.pharmacies
       set is_active = false, is_verified = false,
           review_note = nullif(trim(coalesce(p_note, '')), ''),
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  end if;
  return p_decision;
end;
$$;
revoke all on function public.review_pharmacy(uuid, text, text) from public, anon;
grant execute on function public.review_pharmacy(uuid, text, text) to authenticated;

revoke all on function public.review_pharmacy(uuid, text, text) from public, anon;
grant execute on function public.review_pharmacy(uuid, text, text) to authenticated;

commit;

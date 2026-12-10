-- Tabibi Booking — provider licensing, applicant status and admin review
-- ملف واحد يتنفذ مرة واحدة من Supabase → SQL Editor. آمن لو اتشغل أكتر من مرة.
--
-- What this file does:
--   1. Adds the license number and license document columns that the site now collects.
--   2. Creates the private storage bucket that holds uploaded licenses, plus its access rules.
--   3. Lets an applicant read and correct their own application (status page).
--   4. Moves approval into the database, so a listing can only be published when a
--      license number exists and an administrator with the admin role approves it.
--   5. Fixes a policy bug that stopped logged-out visitors from reading appointment slots.
--
-- It is additive: no table is dropped, no data is deleted.

begin;

-- ---------------------------------------------------------------------------
-- 1. Admin role table (already used by the site; created here if missing)
-- ---------------------------------------------------------------------------
create table if not exists public.platform_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.platform_admins enable row level security;

drop policy if exists "Admins can read their own admin row" on public.platform_admins;
create policy "Admins can read their own admin row" on public.platform_admins
for select to authenticated using (user_id = (select auth.uid()));

grant select on public.platform_admins to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Provider applications: license number, document and review fields
-- ---------------------------------------------------------------------------
create table if not exists public.provider_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  provider_type text not null default 'doctor',
  display_name text not null,
  professional_title text,
  specialty_id uuid references public.specialties(id) on delete set null,
  phone text,
  governorate text,
  city text,
  area text,
  address text,
  bio text,
  status text not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  reviewed_at timestamptz
);

alter table public.provider_applications add column if not exists license_number text;
alter table public.provider_applications add column if not exists license_document_path text;
alter table public.provider_applications add column if not exists license_document_note text;
alter table public.provider_applications add column if not exists admin_note text;
alter table public.provider_applications add column if not exists license_checked_at timestamptz;
alter table public.provider_applications add column if not exists license_checked_by uuid references auth.users(id) on delete set null;
alter table public.provider_applications add column if not exists reviewed_at timestamptz;
alter table public.provider_applications add column if not exists updated_at timestamptz not null default now();

alter table public.provider_applications enable row level security;
grant select, insert, update on public.provider_applications to authenticated;

drop policy if exists "Applicants can read their own application" on public.provider_applications;
create policy "Applicants can read their own application" on public.provider_applications
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "Applicants can submit their own application" on public.provider_applications;
create policy "Applicants can submit their own application" on public.provider_applications
for insert to authenticated with check (user_id = (select auth.uid()) and status = 'pending');

-- An applicant can only correct an application that was rejected or sent back for
-- information, and correcting it always puts it back in the review queue.
drop policy if exists "Applicants can correct a returned application" on public.provider_applications;
create policy "Applicants can correct a returned application" on public.provider_applications
for update to authenticated
using (user_id = (select auth.uid()) and status in ('rejected', 'needs_info'))
with check (user_id = (select auth.uid()) and status = 'pending');

drop policy if exists "Admins can read every application" on public.provider_applications;
create policy "Admins can read every application" on public.provider_applications
for select to authenticated using (
  exists (select 1 from public.platform_admins a where a.user_id = (select auth.uid()))
);

-- ---------------------------------------------------------------------------
-- 3. Doctor, clinic and pharmacy columns for the license
-- ---------------------------------------------------------------------------
alter table public.doctors add column if not exists license_number text;
alter table public.doctors add column if not exists license_verified_at timestamptz;
alter table public.doctors add column if not exists license_verified_by uuid references auth.users(id) on delete set null;

alter table public.clinics add column if not exists license_number text;

alter table public.pharmacies add column if not exists license_number text;
alter table public.pharmacies add column if not exists license_document_path text;
alter table public.pharmacies add column if not exists permit_confirmed boolean not null default false;
alter table public.pharmacies add column if not exists review_note text;
alter table public.pharmacies add column if not exists reviewed_at timestamptz;

drop policy if exists "Admins can read every pharmacy" on public.pharmacies;
create policy "Admins can read every pharmacy" on public.pharmacies
for select to authenticated using (
  exists (select 1 from public.platform_admins a where a.user_id = (select auth.uid()))
);

-- ---------------------------------------------------------------------------
-- 4. Approval and rejection run inside the database
--    Publishing a listing requires: an admin role, a license number on the
--    application, and one row that is updated together with the application.
-- ---------------------------------------------------------------------------
create or replace function public.is_platform_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.platform_admins where user_id = auth.uid());
$$;
revoke all on function public.is_platform_admin() from public, anon;
grant execute on function public.is_platform_admin() to authenticated;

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

-- ---------------------------------------------------------------------------
-- 5. Appointment slots: rebuild the read policies
--    A policy on this table referenced booking_requests, which anonymous
--    visitors are not allowed to read, so every logged-out visitor got
--    "permission denied" and never saw any slot.
-- ---------------------------------------------------------------------------
do $$
declare pol record;
begin
  for pol in select policyname from pg_policies
              where schemaname = 'public' and tablename = 'availability_slots'
  loop
    execute format('drop policy %I on public.availability_slots', pol.policyname);
  end loop;
end $$;

create policy "Public can read available slots of verified doctors" on public.availability_slots
for select to anon, authenticated using (
  is_available = true
  and starts_at > now()
  and exists (
    select 1 from public.doctors d
    where d.id = availability_slots.doctor_id and d.is_active = true and d.license_verified = true
  )
);

create policy "Doctors can read their own slots" on public.availability_slots
for select to authenticated using (
  exists (select 1 from public.doctors d where d.id = availability_slots.doctor_id and d.user_id = (select auth.uid()))
);

create policy "Doctors can add their own slots" on public.availability_slots
for insert to authenticated with check (
  exists (select 1 from public.doctors d where d.id = availability_slots.doctor_id and d.user_id = (select auth.uid()))
);

create policy "Doctors can update their own slots" on public.availability_slots
for update to authenticated
using (exists (select 1 from public.doctors d where d.id = availability_slots.doctor_id and d.user_id = (select auth.uid())))
with check (exists (select 1 from public.doctors d where d.id = availability_slots.doctor_id and d.user_id = (select auth.uid())));

grant select on public.availability_slots to anon, authenticated;
grant insert, update on public.availability_slots to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Private storage bucket for license documents
--    One folder per account (the folder name is the user id). Applicants can
--    upload and read their own files; only administrators can read everything.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'provider-licenses', 'provider-licenses', false, 5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Applicants upload their own license documents" on storage.objects;
create policy "Applicants upload their own license documents" on storage.objects
for insert to authenticated with check (
  bucket_id = 'provider-licenses'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists "Applicants read their own license documents" on storage.objects;
create policy "Applicants read their own license documents" on storage.objects
for select to authenticated using (
  bucket_id = 'provider-licenses'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists "Admins read every license document" on storage.objects;
create policy "Admins read every license document" on storage.objects
for select to authenticated using (
  bucket_id = 'provider-licenses'
  and exists (select 1 from public.platform_admins a where a.user_id = (select auth.uid()))
);

commit;

-- بعد التنفيذ: تأكد من Storage إن الـ bucket اسمه provider-licenses و Private،
-- ومن Authentication → Providers → Email إن إعداد تأكيد البريد زي ما تحب (شوف README-FIXES.md).

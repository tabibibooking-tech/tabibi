-- Tabibi Booking: license collection, applicant status, approval controls.
-- MINIMAL version. Safe to run more than once. Runs as one transaction: if any line fails, nothing is changed.
-- It does NOT touch: availability_slots policies, is_platform_admin(), auth settings, any existing policy, any data.
-- It only ADDS: columns, new functions, new policies with new names, one private storage bucket.
begin;

-- Stop early with a clear message if the tables this file builds on are missing.
do $$
begin
  if to_regclass('public.provider_applications') is null
     or to_regclass('public.platform_admins') is null
     or to_regclass('public.doctors') is null
     or to_regclass('public.clinics') is null
     or to_regclass('public.pharmacies') is null
     or to_regclass('public.doctor_specialties') is null then
    raise exception 'Missing base table. Run the preflight query and send the result before running this file.';
  end if;
end $$;

-- 1. New columns (additive)
alter table public.provider_applications add column if not exists license_number text;
alter table public.provider_applications add column if not exists license_document_path text;
alter table public.provider_applications add column if not exists license_document_note text;
alter table public.provider_applications add column if not exists admin_note text;
alter table public.provider_applications add column if not exists license_checked_at timestamptz;
alter table public.provider_applications add column if not exists license_checked_by uuid references auth.users(id) on delete set null;
alter table public.provider_applications add column if not exists reviewed_at timestamptz;
alter table public.provider_applications add column if not exists updated_at timestamptz not null default now();

alter table public.doctors add column if not exists license_number text;
alter table public.doctors add column if not exists license_verified_at timestamptz;
alter table public.doctors add column if not exists license_verified_by uuid references auth.users(id) on delete set null;
alter table public.clinics add column if not exists license_number text;
alter table public.pharmacies add column if not exists license_number text;
alter table public.pharmacies add column if not exists license_document_path text;
alter table public.pharmacies add column if not exists permit_confirmed boolean not null default false;
alter table public.pharmacies add column if not exists review_note text;
alter table public.pharmacies add column if not exists reviewed_at timestamptz;

-- 2. Applicant policies (new names; added only if a policy of that name is not there yet)
do $$
begin
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='provider_applications' and policyname='tabibi applicant reads own application') then
    create policy "tabibi applicant reads own application" on public.provider_applications
      for select to authenticated using (user_id = (select auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='provider_applications' and policyname='tabibi applicant corrects returned application') then
    create policy "tabibi applicant corrects returned application" on public.provider_applications
      for update to authenticated
      using (user_id = (select auth.uid()) and status in ('rejected','needs_info'))
      with check (user_id = (select auth.uid()) and status = 'pending');
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='pharmacies' and policyname='tabibi admin reads every pharmacy') then
    create policy "tabibi admin reads every pharmacy" on public.pharmacies
      for select to authenticated using (exists (select 1 from public.platform_admins a where a.user_id = (select auth.uid())));
  end if;
end $$;
grant select, insert, update on public.provider_applications to authenticated;

-- 3. Applicants cannot write the review fields themselves (only an admin or the dashboard can)
create or replace function public.tabibi_guard_application_review_fields()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null
     and not exists (select 1 from public.platform_admins a where a.user_id = auth.uid()) then
    if tg_op = 'INSERT' then
      new.license_checked_at := null; new.license_checked_by := null;
      new.admin_note := null; new.reviewed_at := null;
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

-- 4. Approval runs in the database; only a row in platform_admins can call it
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

-- 5. Private bucket for license photos: each account sees only its own folder, admins see all
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('provider-licenses','provider-licenses', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "tabibi applicant uploads own license" on storage.objects;
create policy "tabibi applicant uploads own license" on storage.objects for insert to authenticated
  with check (bucket_id = 'provider-licenses' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "tabibi applicant reads own license" on storage.objects;
create policy "tabibi applicant reads own license" on storage.objects for select to authenticated
  using (bucket_id = 'provider-licenses' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "tabibi admin reads all licenses" on storage.objects;
create policy "tabibi admin reads all licenses" on storage.objects for select to authenticated
  using (bucket_id = 'provider-licenses' and exists (select 1 from public.platform_admins a where a.user_id = (select auth.uid())));

commit;

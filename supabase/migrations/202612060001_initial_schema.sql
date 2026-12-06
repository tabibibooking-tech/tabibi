-- Tabibi Booking: initial database schema
-- Run in Supabase SQL Editor. Keep service_role keys server-side only.
create extension if not exists pgcrypto;
create extension if not exists btree_gist;

create table if not exists public.specialties (
  id uuid primary key default gen_random_uuid(),
  name_ar text not null unique,
  slug text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.clinics (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  name text not null,
  governorate text,
  city text,
  address text,
  phone text,
  is_verified boolean not null default false,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.doctors (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references auth.users(id) on delete set null,
  clinic_id uuid references public.clinics(id) on delete set null,
  full_name text not null,
  professional_title text,
  bio text,
  governorate text,
  city text,
  consultation_fee numeric(10,2) check (consultation_fee is null or consultation_fee >= 0),
  currency text not null default 'EGP' check (currency = 'EGP'),
  license_verified boolean not null default false,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.doctor_specialties (
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  specialty_id uuid not null references public.specialties(id) on delete restrict,
  primary key (doctor_id, specialty_id)
);

create table if not exists public.availability_slots (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  clinic_id uuid references public.clinics(id) on delete set null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  is_available boolean not null default true,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  unique (doctor_id, starts_at)
);

create table if not exists public.booking_requests (
  id uuid primary key default gen_random_uuid(),
  slot_id uuid not null references public.availability_slots(id) on delete restrict,
  doctor_id uuid not null references public.doctors(id) on delete restrict,
  patient_user_id uuid not null references auth.users(id) on delete restrict,
  patient_name text not null check (length(trim(patient_name)) between 2 and 120),
  patient_phone text not null check (length(trim(patient_phone)) between 7 and 25),
  note text check (note is null or length(note) <= 500),
  status text not null default 'pending' check (status in ('pending','confirmed','cancelled','completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- A time slot can have at most one active booking request.
create unique index if not exists booking_one_active_request_per_slot
  on public.booking_requests(slot_id)
  where status in ('pending','confirmed');

create index if not exists doctors_active_search
  on public.doctors(governorate, city) where is_active = true and license_verified = true;
create index if not exists slots_available_by_doctor_time
  on public.availability_slots(doctor_id, starts_at) where is_available = true;
create index if not exists bookings_by_patient
  on public.booking_requests(patient_user_id, created_at desc);
create index if not exists bookings_by_doctor
  on public.booking_requests(doctor_id, created_at desc);

-- Keep slot visibility in sync without exposing private booking rows to visitors.
create or replace function public.sync_slot_after_booking()
returns trigger
language plpgsql
security definer
set search_path = public
as $
begin
  if tg_op = 'INSERT' then
    update public.availability_slots set is_available = false where id = new.slot_id;
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status in ('pending','confirmed')
     and new.status = 'cancelled' then
    update public.availability_slots set is_available = true where id = new.slot_id;
  end if;
  return new;
end;
$;

drop trigger if exists booking_slot_sync on public.booking_requests;
create trigger booking_slot_sync
after insert or update of status on public.booking_requests
for each row execute function public.sync_slot_after_booking();

alter table public.specialties enable row level security;
alter table public.clinics enable row level security;
alter table public.doctors enable row level security;
alter table public.doctor_specialties enable row level security;
alter table public.availability_slots enable row level security;
alter table public.booking_requests enable row level security;

-- Public directory: only active, verified provider information.
drop policy if exists "Public can view active specialties" on public.specialties;
create policy "Public can view active specialties" on public.specialties
for select to anon, authenticated using (is_active = true);

drop policy if exists "Public can view verified active clinics" on public.clinics;
create policy "Public can view verified active clinics" on public.clinics
for select to anon, authenticated using (is_verified = true and is_active = true);

drop policy if exists "Public can view verified active doctors" on public.doctors;
create policy "Public can view verified active doctors" on public.doctors
for select to anon, authenticated using (license_verified = true and is_active = true);

drop policy if exists "Public can view specialties of listed doctors" on public.doctor_specialties;
create policy "Public can view specialties of listed doctors" on public.doctor_specialties
for select to anon, authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.is_active and d.license_verified)
);

drop policy if exists "Public can view available slots of listed doctors" on public.availability_slots;
create policy "Public can view available slots of listed doctors" on public.availability_slots
for select to anon, authenticated using (
  is_available = true and starts_at > now()
  and exists (select 1 from public.doctors d where d.id = availability_slots.doctor_id and d.is_active and d.license_verified)
);

-- Patients may submit and view only their own booking requests.
drop policy if exists "Patients can create their own booking requests" on public.booking_requests;
create policy "Patients can create their own booking requests" on public.booking_requests
for insert to authenticated
with check (
  patient_user_id = (select auth.uid())
  and status = 'pending'
  and exists (
    select 1 from public.availability_slots s
    join public.doctors d on d.id = s.doctor_id
    where s.id = slot_id and s.doctor_id = doctor_id
      and s.doctor_id = booking_requests.doctor_id
      and s.is_available = true and s.starts_at > now()
      and d.is_active = true and d.license_verified = true
  )
);

drop policy if exists "Patients can view their own booking requests" on public.booking_requests;
create policy "Patients can view their own booking requests" on public.booking_requests
for select to authenticated
using (patient_user_id = (select auth.uid()));

-- Doctors can view requests assigned to their own doctor profile.
drop policy if exists "Doctors can view requests assigned to them" on public.booking_requests;
create policy "Doctors can view requests assigned to them" on public.booking_requests
for select to authenticated
using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);

-- No public/anon booking insertion, no client-side status changes, and no self-verification.
-- Add carefully scoped server-side/admin workflows before enabling provider management.
revoke all on public.booking_requests from anon;
revoke all on public.specialties, public.clinics, public.doctors, public.doctor_specialties, public.availability_slots from anon, authenticated;
grant select on public.specialties (id, name_ar, slug, is_active, created_at) to anon, authenticated;
grant select on public.clinics (id, name, governorate, city, address, phone, is_verified, is_active, created_at, updated_at) to anon, authenticated;
grant select on public.doctors (id, clinic_id, full_name, professional_title, bio, governorate, city, consultation_fee, currency, license_verified, is_active, created_at, updated_at) to anon, authenticated;
grant select on public.doctor_specialties (doctor_id, specialty_id) to anon, authenticated;
grant select on public.availability_slots (id, doctor_id, clinic_id, starts_at, ends_at, is_available, created_at) to anon, authenticated;
grant select, insert on public.booking_requests to authenticated;

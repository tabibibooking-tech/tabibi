-- Tabibi Booking: baseline schema for the current application.
-- Never store service_role keys or patient data in this repository.
create extension if not exists pgcrypto;

create table if not exists public.clinics (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  description text,
  address text,
  city text,
  phone text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.specialties (
  id uuid primary key default gen_random_uuid(),
  name_ar text not null,
  name_en text,
  slug text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.doctors (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  clinic_id uuid references public.clinics(id) on delete set null,
  full_name text not null,
  bio text,
  city text,
  phone_public text,
  consultation_fee numeric(10,2) check (consultation_fee is null or consultation_fee >= 0),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.doctor_specialties (
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  specialty_id uuid not null references public.specialties(id) on delete cascade,
  primary key (doctor_id, specialty_id)
);

create table if not exists public.patient_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  date_of_birth date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.doctor_availability (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  is_available boolean not null default true,
  created_at timestamptz not null default now(),
  constraint availability_valid_time check (ends_at > starts_at)
);

create table if not exists public.appointments (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references auth.users(id) on delete restrict,
  doctor_id uuid not null references public.doctors(id) on delete restrict,
  availability_id uuid references public.doctor_availability(id) on delete set null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'pending' check (status in ('pending','confirmed','cancelled','completed','no_show')),
  patient_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint appointment_valid_time check (ends_at > starts_at)
);

create index if not exists doctors_clinic_id_idx on public.doctors(clinic_id);
create index if not exists doctors_active_idx on public.doctors(is_active);
create index if not exists doctor_specialties_specialty_idx on public.doctor_specialties(specialty_id);
create index if not exists availability_doctor_time_idx on public.doctor_availability(doctor_id, starts_at);
create index if not exists appointments_patient_time_idx on public.appointments(patient_id, starts_at desc);
create index if not exists appointments_doctor_time_idx on public.appointments(doctor_id, starts_at desc);
create index if not exists appointments_status_idx on public.appointments(status);

alter table public.clinics enable row level security;
alter table public.specialties enable row level security;
alter table public.doctors enable row level security;
alter table public.doctor_specialties enable row level security;
alter table public.patient_profiles enable row level security;
alter table public.doctor_availability enable row level security;
alter table public.appointments enable row level security;

drop policy if exists "Active clinics are publicly readable" on public.clinics;
create policy "Active clinics are publicly readable" on public.clinics
for select to anon, authenticated using (is_active = true);
drop policy if exists "Specialties are publicly readable" on public.specialties;
create policy "Specialties are publicly readable" on public.specialties
for select to anon, authenticated using (true);
drop policy if exists "Active doctors are publicly readable" on public.doctors;
create policy "Active doctors are publicly readable" on public.doctors
for select to anon, authenticated using (is_active = true);
drop policy if exists "Doctors can update their own listing" on public.doctors;
create policy "Doctors can update their own listing" on public.doctors
for update to authenticated using ((select auth.uid()) = user_id and is_active = true)
with check ((select auth.uid()) = user_id);
drop policy if exists "Doctor specialties are publicly readable" on public.doctor_specialties;
create policy "Doctor specialties are publicly readable" on public.doctor_specialties
for select to anon, authenticated using (true);
drop policy if exists "Patients can read their own profile" on public.patient_profiles;
create policy "Patients can read their own profile" on public.patient_profiles
for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Patients can create their own profile" on public.patient_profiles;
create policy "Patients can create their own profile" on public.patient_profiles
for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "Patients can update their own profile" on public.patient_profiles;
create policy "Patients can update their own profile" on public.patient_profiles
for update to authenticated using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
drop policy if exists "Available slots for active doctors are public" on public.doctor_availability;
create policy "Available slots for active doctors are public" on public.doctor_availability
for select to anon, authenticated using (
  is_available = true and starts_at > now()
  and exists (select 1 from public.doctors d where d.id = doctor_id and d.is_active = true)
);
drop policy if exists "Doctors manage their own availability" on public.doctor_availability;
create policy "Doctors manage their own availability" on public.doctor_availability
for all to authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
) with check (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);
drop policy if exists "Patients and assigned doctors can read appointments" on public.appointments;
create policy "Patients and assigned doctors can read appointments" on public.appointments
for select to authenticated using (
  patient_id = (select auth.uid())
  or exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);
drop policy if exists "Patients can request appointments for themselves" on public.appointments;
create policy "Patients can request appointments for themselves" on public.appointments
for insert to authenticated with check (
  patient_id = (select auth.uid()) and status = 'pending' and starts_at > now()
  and exists (select 1 from public.doctors d where d.id = doctor_id and d.is_active = true)
);

grant select on public.clinics, public.specialties, public.doctors, public.doctor_specialties, public.doctor_availability to anon, authenticated;
grant select, insert, update on public.patient_profiles to authenticated;
grant select, insert on public.appointments to authenticated;
grant select, insert, update, delete on public.doctor_availability to authenticated;
grant update on public.doctors to authenticated;

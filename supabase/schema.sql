-- TABIBI initial Supabase schema
-- Apply only to a NEW Supabase project after reviewing this file.
-- Never expose service_role keys in browser code.
begin;

create extension if not exists pgcrypto;
create extension if not exists btree_gist;

create type public.app_role as enum ('patient','doctor','admin');
create type public.doctor_review_status as enum ('pending_review','approved','rejected','suspended');
create type public.subscription_status as enum ('pending_activation','trialing','active','past_due','expired','cancelled');
create type public.appointment_status as enum ('requested','confirmed','cancelled','completed','no_show');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'patient',
  full_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Role is initialized as patient. Block role changes from end-user sessions.
create or replace function public.prevent_profile_role_change()
returns trigger language plpgsql set search_path = ''
as $
begin
  if auth.uid() is not null and new.role is distinct from old.role then
    raise exception 'Profile role cannot be changed by the account owner';
  end if;
  return new;
end;
$;

create trigger prevent_profile_role_change
before update on public.profiles
for each row execute function public.prevent_profile_role_change();

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, role, full_name)
  values (new.id, 'patient', coalesce(new.raw_user_meta_data ->> 'full_name',''));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

create table public.specialties (
  id bigint generated always as identity primary key,
  name text not null unique,
  is_active boolean not null default true
);

create table public.doctors (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  specialty_id bigint references public.specialties(id),
  license_number text,
  bio text,
  experience_years integer check (experience_years is null or experience_years between 0 and 80),
  governorate text,
  review_status public.doctor_review_status not null default 'pending_review',
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.clinics (
  id uuid primary key default gen_random_uuid(),
  owner_doctor_id uuid not null references public.doctors(id) on delete cascade,
  name text not null,
  governorate text not null,
  address text not null,
  phone text,
  created_at timestamptz not null default now()
);

create table public.doctor_schedules (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  clinic_id uuid not null references public.clinics(id) on delete cascade,
  weekday smallint not null check (weekday between 0 and 6),
  starts_at time not null,
  ends_at time not null,
  slot_minutes integer not null default 30 check (slot_minutes between 5 and 240),
  is_active boolean not null default true,
  check (ends_at > starts_at)
);

create table public.schedule_exceptions (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  clinic_id uuid references public.clinics(id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text,
  check (ends_at > starts_at)
);

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null unique references public.doctors(id) on delete cascade,
  status public.subscription_status not null default 'pending_activation',
  trial_started_at timestamptz,
  trial_ends_at timestamptz,
  paid_through timestamptz,
  grace_ends_at timestamptz,
  monthly_price_egp numeric(10,2) not null default 150 check (monthly_price_egp >= 0),
  activated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (trial_ends_at is null or trial_started_at is not null),
  check (grace_ends_at is null or paid_through is not null)
);

create table public.appointments (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id),
  clinic_id uuid not null references public.clinics(id),
  patient_id uuid not null references auth.users(id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status public.appointment_status not null default 'requested',
  patient_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at),
  constraint no_overlapping_live_appointments
    exclude using gist (
      doctor_id with =,
      tstzrange(starts_at, ends_at, '[)') with &&
    ) where (status in ('requested','confirmed'))
);

create table public.subscription_events (
  id bigint generated always as identity primary key,
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  actor_id uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index doctors_public_search_idx on public.doctors (specialty_id, governorate)
  where review_status = 'approved';
create index appointments_doctor_start_idx on public.appointments (doctor_id, starts_at);
create index appointments_patient_idx on public.appointments (patient_id, starts_at desc);

-- RLS: deny by default; public reads only approved profiles.
alter table public.profiles enable row level security;
alter table public.specialties enable row level security;
alter table public.doctors enable row level security;
alter table public.clinics enable row level security;
alter table public.doctor_schedules enable row level security;
alter table public.schedule_exceptions enable row level security;
alter table public.subscriptions enable row level security;
alter table public.appointments enable row level security;
alter table public.subscription_events enable row level security;

create policy "profiles read own" on public.profiles
for select to authenticated using (id = auth.uid());
create policy "profiles update own contact" on public.profiles
for update to authenticated using (id = auth.uid())
with check (id = auth.uid());

create policy "active specialties are public" on public.specialties
for select to anon, authenticated using (is_active);

create policy "approved doctors are public" on public.doctors
for select to anon, authenticated using (review_status = 'approved');
create policy "doctor reads own record" on public.doctors
for select to authenticated using (id = auth.uid());
create policy "doctor creates own pending record" on public.doctors
for insert to authenticated with check (id = auth.uid() and review_status = 'pending_review');
create policy "doctor edits own unapproved record" on public.doctors
for update to authenticated using (id = auth.uid() and review_status in ('pending_review','rejected'))
with check (id = auth.uid() and review_status in ('pending_review','rejected'));

create policy "public reads clinics of approved doctors" on public.clinics
for select to anon, authenticated using (
  exists (select 1 from public.doctors d where d.id = owner_doctor_id and d.review_status = 'approved')
);
create policy "doctor manages own clinics" on public.clinics
for all to authenticated using (owner_doctor_id = auth.uid())
with check (owner_doctor_id = auth.uid());

create policy "public reads active schedules for approved doctors" on public.doctor_schedules
for select to anon, authenticated using (
  is_active and exists (select 1 from public.doctors d where d.id = doctor_id and d.review_status = 'approved')
);
create policy "doctor manages own schedules" on public.doctor_schedules
for all to authenticated using (doctor_id = auth.uid())
with check (doctor_id = auth.uid());

create policy "public reads schedule exceptions for approved doctors" on public.schedule_exceptions
for select to anon, authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.review_status = 'approved')
);
create policy "doctor manages own exceptions" on public.schedule_exceptions
for all to authenticated using (doctor_id = auth.uid())
with check (doctor_id = auth.uid());

create policy "doctor reads own subscription" on public.subscriptions
for select to authenticated using (doctor_id = auth.uid());
create policy "patient reads own appointments" on public.appointments
for select to authenticated using (patient_id = auth.uid());
create policy "doctor reads appointments for own practice" on public.appointments
for select to authenticated using (doctor_id = auth.uid());
create policy "patient requests appointment with listed doctor" on public.appointments
for insert to authenticated with check (
  patient_id = auth.uid()
  and status = 'requested'
  and exists (
    select 1 from public.doctors d
    join public.subscriptions s on s.doctor_id = d.id
    where d.id = doctor_id
      and d.review_status = 'approved'
      and (
        (s.status in ('trialing','active') and coalesce(s.trial_ends_at, s.paid_through) >= now())
        or (s.status = 'past_due' and s.grace_ends_at >= now())
      )
  )
);

create policy "doctor reads own subscription events" on public.subscription_events
for select to authenticated using (doctor_id = auth.uid());

-- Seed only specialty taxonomy, never fake doctors or reviews.
insert into public.specialties(name) values
('قلب وأوعية دموية'),('أسنان'),('جلدية'),('عظام'),('عيون'),('أطفال'),('نساء وتوليد'),('باطنة')
on conflict (name) do nothing;

commit;

-- Admin-only actions (approve doctor, activate trial, change subscription state,
-- confirm/cancel appointments) must be implemented through trusted server-side
-- Edge Functions or SQL run by the project owner. Do not grant admin role from
-- browser input and do not expose the service_role key to the client.

-- TABIBI Supabase schema
-- Apply only to a brand-new, empty Supabase project.
-- Reviewed baseline; booking writes are validated server-side by a trigger.
-- Never expose a service_role/secret key in browser or mobile code.

begin;

create extension if not exists pgcrypto;
create extension if not exists btree_gist;

create type public.app_role as enum ('patient', 'doctor', 'admin');
create type public.doctor_review_status as enum ('pending_review', 'approved', 'rejected', 'suspended');
create type public.verification_status as enum ('pending_review', 'approved', 'rejected');
create type public.subscription_status as enum ('pending_activation', 'trialing', 'active', 'past_due', 'expired', 'cancelled');
create type public.appointment_status as enum ('requested', 'confirmed', 'cancelled', 'completed', 'no_show');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'patient',
  full_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.prevent_profile_role_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is not null and new.role is distinct from old.role then
    raise exception 'Profile role cannot be changed by the account owner';
  end if;
  return new;
end;
$$;

create trigger profiles_prevent_role_change
before update on public.profiles
for each row execute function public.prevent_profile_role_change();

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, role, full_name)
  values (
    new.id,
    'patient',
    coalesce(new.raw_user_meta_data ->> 'full_name', '')
  );
  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

create table public.specialties (
  id bigint generated always as identity primary key,
  name text not null unique,
  is_active boolean not null default true
);

create table public.doctors (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  specialty_id bigint references public.specialties(id),
  bio text,
  experience_years integer check (experience_years is null or experience_years between 0 and 80),
  governorate text,
  review_status public.doctor_review_status not null default 'pending_review',
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.doctor_verification (
  doctor_id uuid primary key references public.doctors(id) on delete cascade,
  license_number text not null,
  verification_status public.verification_status not null default 'pending_review',
  reviewer_notes text,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create table public.clinics (
  id uuid primary key default gen_random_uuid(),
  owner_doctor_id uuid not null references public.doctors(id) on delete cascade,
  name text not null,
  governorate text not null,
  address text not null,
  phone text,
  created_at timestamptz not null default now(),
  unique (id, owner_doctor_id)
);

create table public.doctor_schedules (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  clinic_id uuid not null,
  weekday smallint not null check (weekday between 0 and 6),
  starts_at time not null,
  ends_at time not null,
  slot_minutes integer not null default 30 check (slot_minutes between 5 and 240),
  is_active boolean not null default true,
  check (ends_at > starts_at),
  foreign key (clinic_id, doctor_id)
    references public.clinics(id, owner_doctor_id) on delete cascade
);

create table public.schedule_exceptions (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  clinic_id uuid,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text,
  check (ends_at > starts_at),
  foreign key (clinic_id, doctor_id)
    references public.clinics(id, owner_doctor_id) on delete cascade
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
  check (grace_ends_at is null or paid_through is not null),
  check (trial_ends_at is null or trial_ends_at > trial_started_at)
);

create table public.appointments (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id),
  clinic_id uuid not null,
  patient_id uuid not null references auth.users(id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status public.appointment_status not null default 'requested',
  patient_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at),
  foreign key (clinic_id, doctor_id)
    references public.clinics(id, owner_doctor_id),
  constraint no_overlapping_live_appointments
    exclude using gist (
      doctor_id with =,
      tstzrange(starts_at, ends_at, '[)') with &&
    ) where (status in ('requested', 'confirmed'))
);

create table public.subscription_events (
  id bigint generated always as identity primary key,
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  actor_id uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index doctors_public_search_idx
  on public.doctors (specialty_id, governorate)
  where review_status = 'approved';
create index clinics_owner_idx on public.clinics (owner_doctor_id);
create index schedules_lookup_idx
  on public.doctor_schedules (doctor_id, clinic_id, weekday)
  where is_active;
create index appointments_doctor_start_idx
  on public.appointments (doctor_id, starts_at);
create index appointments_patient_idx
  on public.appointments (patient_id, starts_at desc);
create index schedule_exceptions_lookup_idx
  on public.schedule_exceptions (doctor_id, starts_at, ends_at);

-- Validate every patient booking independently of client-side checks.
-- Platform clinic/schedule times are interpreted in Africa/Cairo.
create or replace function public.validate_new_appointment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  local_start timestamp;
  local_end timestamp;
  slot_length integer;
  schedule_found boolean;
begin
  if auth.uid() is not null and new.patient_id <> auth.uid() then
    raise exception 'A patient can only book for their own account';
  end if;

  if new.status <> 'requested' then
    raise exception 'New patient bookings must start as requested';
  end if;

  if new.starts_at <= now() then
    raise exception 'Appointment must be in the future';
  end if;

  if not exists (
    select 1
    from public.doctors d
    join public.subscriptions s on s.doctor_id = d.id
    where d.id = new.doctor_id
      and d.review_status = 'approved'
      and (
        (s.status = 'trialing' and s.trial_ends_at > now())
        or (s.status = 'active' and s.paid_through >= now())
        or (s.status = 'past_due' and s.grace_ends_at >= now())
      )
  ) then
    raise exception 'This doctor is not currently accepting new bookings';
  end if;

  local_start := new.starts_at at time zone 'Africa/Cairo';
  local_end := new.ends_at at time zone 'Africa/Cairo';

  select ds.slot_minutes into slot_length
  from public.doctor_schedules ds
  where ds.doctor_id = new.doctor_id
    and ds.clinic_id = new.clinic_id
    and ds.is_active
    and ds.weekday = extract(dow from local_start)::smallint
    and local_start::time >= ds.starts_at
    and local_end::time <= ds.ends_at
    and local_end::date = local_start::date
    and extract(epoch from (local_start::time - ds.starts_at))::integer
        % (ds.slot_minutes * 60) = 0
    and extract(epoch from (new.ends_at - new.starts_at))::integer
        = ds.slot_minutes * 60
  limit 1;

  schedule_found := found;
  if not schedule_found then
    raise exception 'Requested time is outside the clinic schedule or does not match a slot';
  end if;

  if exists (
    select 1
    from public.schedule_exceptions e
    where e.doctor_id = new.doctor_id
      and (e.clinic_id is null or e.clinic_id = new.clinic_id)
      and tstzrange(e.starts_at, e.ends_at, '[)')
          && tstzrange(new.starts_at, new.ends_at, '[)')
  ) then
    raise exception 'The doctor is unavailable at the requested time';
  end if;

  return new;
end;
$$;

create trigger appointments_validate_insert
before insert on public.appointments
for each row execute function public.validate_new_appointment();

create trigger doctors_set_updated_at
before update on public.doctors
for each row execute function public.set_updated_at();

create trigger subscriptions_set_updated_at
before update on public.subscriptions
for each row execute function public.set_updated_at();

create trigger appointments_set_updated_at
before update on public.appointments
for each row execute function public.set_updated_at();

-- Enable row-level security on every application table.
alter table public.profiles enable row level security;
alter table public.specialties enable row level security;
alter table public.doctors enable row level security;
alter table public.doctor_verification enable row level security;
alter table public.clinics enable row level security;
alter table public.doctor_schedules enable row level security;
alter table public.schedule_exceptions enable row level security;
alter table public.subscriptions enable row level security;
alter table public.appointments enable row level security;
alter table public.subscription_events enable row level security;

create policy "profiles_select_own"
on public.profiles for select to authenticated
using (id = auth.uid());

create policy "profiles_update_own"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

create policy "specialties_read_active"
on public.specialties for select to anon, authenticated
using (is_active);

create policy "doctors_read_approved"
on public.doctors for select to anon, authenticated
using (review_status = 'approved');

create policy "doctors_read_own"
on public.doctors for select to authenticated
using (id = auth.uid());

create policy "doctors_insert_own_pending"
on public.doctors for insert to authenticated
with check (id = auth.uid() and review_status = 'pending_review');

create policy "doctors_update_own_unapproved"
on public.doctors for update to authenticated
using (id = auth.uid() and review_status in ('pending_review', 'rejected'))
with check (id = auth.uid() and review_status in ('pending_review', 'rejected'));

create policy "verification_read_own"
on public.doctor_verification for select to authenticated
using (doctor_id = auth.uid());

create policy "verification_insert_own_pending"
on public.doctor_verification for insert to authenticated
with check (
  doctor_id = auth.uid()
  and verification_status = 'pending_review'
  and reviewed_at is null
);

create policy "verification_update_own_pending"
on public.doctor_verification for update to authenticated
using (doctor_id = auth.uid() and verification_status in ('pending_review', 'rejected'))
with check (
  doctor_id = auth.uid()
  and verification_status in ('pending_review', 'rejected')
  and reviewed_at is null
);

create policy "clinics_read_public_approved"
on public.clinics for select to anon, authenticated
using (
  exists (
    select 1 from public.doctors d
    where d.id = owner_doctor_id and d.review_status = 'approved'
  )
);

create policy "clinics_manage_own"
on public.clinics for all to authenticated
using (owner_doctor_id = auth.uid())
with check (owner_doctor_id = auth.uid());

create policy "schedules_read_public_approved"
on public.doctor_schedules for select to anon, authenticated
using (
  is_active and exists (
    select 1 from public.doctors d
    where d.id = doctor_id and d.review_status = 'approved'
  )
);

create policy "schedules_manage_own"
on public.doctor_schedules for all to authenticated
using (doctor_id = auth.uid())
with check (doctor_id = auth.uid());

create policy "exceptions_read_own"
on public.schedule_exceptions for select to authenticated
using (doctor_id = auth.uid());

create policy "exceptions_manage_own"
on public.schedule_exceptions for all to authenticated
using (doctor_id = auth.uid())
with check (doctor_id = auth.uid());

create policy "subscriptions_read_own"
on public.subscriptions for select to authenticated
using (doctor_id = auth.uid());

create policy "appointments_patient_read_own"
on public.appointments for select to authenticated
using (patient_id = auth.uid());

create policy "appointments_doctor_read_own"
on public.appointments for select to authenticated
using (doctor_id = auth.uid());

create policy "appointments_patient_insert_requested"
on public.appointments for insert to authenticated
with check (
  patient_id = auth.uid()
  and status = 'requested'
);

create policy "subscription_events_read_own"
on public.subscription_events for select to authenticated
using (doctor_id = auth.uid());

-- Keep sensitive verification data inaccessible to anonymous users.
revoke all on public.doctor_verification from anon;
revoke insert, update, delete on public.subscriptions from anon, authenticated;
revoke insert, update, delete on public.subscription_events from anon, authenticated;

-- Do not grant end-user mutation of appointment status or schedule audit events.
revoke update, delete on public.appointments from anon, authenticated;

-- Initial specialty list only; no fabricated doctors, clinics, or reviews.
insert into public.specialties (name) values
  ('قلب وأوعية دموية'),
  ('أسنان'),
  ('جلدية'),
  ('عظام'),
  ('عيون'),
  ('أطفال'),
  ('نساء وتوليد'),
  ('باطنة')
on conflict (name) do nothing;

-- Subscription lifecycle reconciliation. Schedule this function with pg_cron
-- (or a trusted scheduler) so expired trials/paid terms enter the 7-day grace
-- period and bookings stop automatically after the grace window.
create or replace function public.reconcile_subscription_lifecycle()
returns void
language plpgsql
security definer
set search_path = ''
as $
begin
  update public.subscriptions
  set status = 'past_due',
      paid_through = coalesce(paid_through, trial_ends_at),
      grace_ends_at = coalesce(grace_ends_at, coalesce(paid_through, trial_ends_at) + interval '7 days')
  where status = 'trialing'
    and trial_ends_at is not null
    and trial_ends_at < now();

  update public.subscriptions
  set status = 'past_due',
      grace_ends_at = paid_through + interval '7 days'
  where status = 'active'
    and paid_through is not null
    and paid_through < now();

  update public.subscriptions
  set status = 'expired'
  where status = 'past_due'
    and grace_ends_at is not null
    and grace_ends_at < now();
end;
$;

revoke all on function public.reconcile_subscription_lifecycle() from public, anon, authenticated;
grant execute on function public.reconcile_subscription_lifecycle() to service_role;

commit;

-- IMPORTANT IMPLEMENTATION NOTES
-- 1. Doctor approval, profile role assignment, and trial activation must be
--    performed only by trusted admin/server-side code.
-- 2. Trial policy: 3 months from activation; subscription monthly price: 150 EGP.
-- 3. Grace policy: 7 days after paid-through; after grace, new bookings stop.
-- 4. No booking commission is stored or charged by this schema.
-- 5. Existing appointments and doctor records are retained after expiry.
-- 6. Payment collection, notifications, admin dashboard, and Edge Functions
--    are not created by this schema and must be implemented before production.

-- Tabibi Booking: align live project with booking UI.
-- Additive only: keeps existing data and tables intact.

alter table public.specialties add column if not exists is_active boolean not null default true;
alter table public.clinics add column if not exists owner_user_id uuid references auth.users(id) on delete set null;
alter table public.clinics add column if not exists is_verified boolean not null default false;
alter table public.doctors add column if not exists professional_title text;
alter table public.doctors add column if not exists governorate text;
alter table public.doctors add column if not exists currency text not null default 'EGP' check (currency = 'EGP');
alter table public.doctors add column if not exists license_verified boolean not null default false;

drop policy if exists "Active doctors are publicly readable" on public.doctors;
create policy "Public can view verified active doctors" on public.doctors
for select to anon, authenticated using (is_active = true and license_verified = true);

drop policy if exists "Active clinics are publicly readable" on public.clinics;
create policy "Public can view verified active clinics" on public.clinics
for select to anon, authenticated using (is_active = true and is_verified = true);

drop policy if exists "Doctor specialties are publicly readable" on public.doctor_specialties;
create policy "Public can view specialties of listed doctors" on public.doctor_specialties
for select to anon, authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.is_active = true and d.license_verified = true)
);

create table if not exists public.availability_slots (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  clinic_id uuid references public.clinics(id) on delete set null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  is_available boolean not null default true,
  created_at timestamptz not null default now(),
  constraint availability_slots_valid_time check (ends_at > starts_at),
  constraint availability_slots_unique_doctor_start unique (doctor_id, starts_at)
);
create index if not exists slots_available_by_doctor_time on public.availability_slots(doctor_id, starts_at) where is_available = true;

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
create unique index if not exists booking_one_active_request_per_slot
on public.booking_requests(slot_id) where status in ('pending','confirmed');
create index if not exists bookings_by_patient on public.booking_requests(patient_user_id, created_at desc);
create index if not exists bookings_by_doctor on public.booking_requests(doctor_id, created_at desc);

create or replace function public.sync_slot_after_booking()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    update public.availability_slots set is_available = false where id = new.slot_id;
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status in ('pending','confirmed') and new.status = 'cancelled' then
    update public.availability_slots set is_available = true where id = new.slot_id;
  end if;
  return new;
end;
$$;
drop trigger if exists booking_slot_sync on public.booking_requests;
create trigger booking_slot_sync after insert or update of status on public.booking_requests
for each row execute function public.sync_slot_after_booking();

alter table public.availability_slots enable row level security;
alter table public.booking_requests enable row level security;

drop policy if exists "Public can view available slots of listed doctors" on public.availability_slots;
create policy "Public can view available slots of listed doctors" on public.availability_slots
for select to anon, authenticated using (
  is_available = true and starts_at > now()
  and exists (select 1 from public.doctors d where d.id = doctor_id and d.is_active = true and d.license_verified = true)
);
create policy "Doctors can view their own slots" on public.availability_slots
for select to authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);
create policy "Doctors can add their own slots" on public.availability_slots
for insert to authenticated with check (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);
create policy "Doctors can update their own slots" on public.availability_slots
for update to authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
) with check (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);

drop policy if exists "Patients can create their own booking requests" on public.booking_requests;
create policy "Patients can create their own booking requests" on public.booking_requests
for insert to authenticated with check (
  patient_user_id = (select auth.uid()) and status = 'pending'
  and exists (
    select 1 from public.availability_slots s
    join public.doctors d on d.id = s.doctor_id
    where s.id = slot_id and s.doctor_id = booking_requests.doctor_id
      and s.is_available = true and s.starts_at > now()
      and d.is_active = true and d.license_verified = true
  )
);
create policy "Patients can view their own booking requests" on public.booking_requests
for select to authenticated using (patient_user_id = (select auth.uid()));
create policy "Doctors can view requests assigned to them" on public.booking_requests
for select to authenticated using (
  exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid()))
);

revoke all on public.booking_requests from anon;
grant select on public.availability_slots to anon, authenticated;
grant insert, update on public.availability_slots to authenticated;
grant select, insert on public.booking_requests to authenticated;

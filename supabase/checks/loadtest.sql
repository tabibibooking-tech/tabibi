-- The load test, re-runnable. Builds a clone of the tables the doctor and patient
-- screens touch, fills it with 1000 doctors, a week of published slots each, and
-- a month of bookings, then times the queries that matter.
--
-- Measured on the free project (2026-12-15), 1000 doctors / 56,000 slots:
--   20,000 bookings   area+specialty month count 57.45ms -> 2.99ms after indexes
--   76,000 bookings   same query 7.71ms
--   300,000 bookings  same query 11.99ms
--   own month count   0.96ms at 300,000 bookings
--   1,000 bookings written in 15ms, 38ms with the notification trigger (38µs each)
--
-- Run: paste the whole file. Drop schema loadtest cascade when finished.
create schema if not exists loadtest;

create table if not exists loadtest.doctors (
  id uuid primary key default gen_random_uuid(),
  area_id int, specialty_id uuid, is_active bool, license_verified bool, name text);
create table if not exists loadtest.slots (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid, starts_at timestamptz, is_available bool);
create table if not exists loadtest.bookings (
  id uuid primary key default gen_random_uuid(),
  slot_id uuid, doctor_id uuid, patient_user_id uuid,
  patient_name text, patient_phone text, status text,
  created_at timestamptz default now());

insert into loadtest.doctors (area_id, specialty_id, is_active, license_verified, name)
select (1 + (i % 21)), (select id from public.specialties order by name_ar limit 1 offset (i % 8)), true, true, 'د. اختبار ' || i
from generate_series(1, 1000) i;

insert into loadtest.slots (doctor_id, starts_at, is_available)
select d.id, date_trunc('day', now()) + (g.day || ' days')::interval + ((9 + s.slot) || ' hours')::interval, true
from loadtest.doctors d
cross join generate_series(0,6) g(day)
cross join generate_series(0,7) s(slot);

insert into loadtest.bookings (slot_id, doctor_id, patient_user_id, patient_name, patient_phone, status, created_at)
select s.id, s.doctor_id, gen_random_uuid(), 'مريض', '01000000000', 'confirmed', now() - interval '1 day'
from (select id, doctor_id from loadtest.slots order by random() limit 20000) s;

create or replace function loadtest.timeit(p_sql text, p_runs int default 30) returns numeric
language plpgsql as $$
declare t0 timestamptz; i int;
begin
  execute p_sql;
  t0 := clock_timestamp();
  for i in 1..p_runs loop execute p_sql; end loop;
  return round(extract(epoch from (clock_timestamp() - t0)) * 1000.0 / p_runs, 2);
end $$;

select 'area_specialty_count' as query,
  loadtest.timeit($q$select count(*) from loadtest.bookings b join loadtest.slots s on s.id=b.slot_id join loadtest.doctors d on d.id=b.doctor_id where d.area_id=5 and b.status='confirmed' and s.starts_at >= date_trunc('month', now()) and s.starts_at < now()$q$) as ms;

create index if not exists lt_bookings_doctor_status on loadtest.bookings (doctor_id, status);
create index if not exists lt_bookings_slot on loadtest.bookings (slot_id);
create index if not exists lt_slots_doctor_start on loadtest.slots (doctor_id, starts_at) where is_available;
create index if not exists lt_slots_start on loadtest.slots (starts_at);
create index if not exists lt_doctors_area on loadtest.doctors (area_id) where is_active and license_verified;

select 'area_specialty_count indexed' as query,
  loadtest.timeit($q$select count(*) from loadtest.bookings b join loadtest.slots s on s.id=b.slot_id join loadtest.doctors d on d.id=b.doctor_id where d.area_id=5 and b.status='confirmed' and s.starts_at >= date_trunc('month', now()) and s.starts_at < now()$q$) as ms;

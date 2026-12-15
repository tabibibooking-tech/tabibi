-- Measured on a clone with 1000 doctors, 56,000 slots and 20,000 bookings: the
-- area-and-specialty monthly count took 57ms without these and 3ms with them.
-- The public schema had indexes on doctor and patient but none on area or on
-- (doctor, status), which are the two the monthly box and the browse need.
create index if not exists bookings_doctor_status on public.booking_requests (doctor_id, status);
create index if not exists doctors_area_idx on public.doctors (area_id) where is_active and license_verified;
create index if not exists doctors_governorate_idx on public.doctors (governorate_id) where is_active and license_verified;
create index if not exists doctors_verified_idx on public.doctors (is_active, license_verified);
create index if not exists doctor_specialties_specialty_idx on public.doctor_specialties (specialty_id);

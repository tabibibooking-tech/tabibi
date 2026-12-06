# Tabibi Booking — backend setup

The current website is a pre-launch directory. It does not yet accept live appointments.

## 1. Create a free Supabase project
1. Open https://supabase.com/dashboard and create a project.
2. Choose a strong database password and store it in your password manager.
3. Select a region close to your users if available.
4. Wait for the database to finish provisioning.

## 2. Create the database schema
1. In Supabase, open **SQL Editor** → **New query**.
2. Copy the complete contents of `supabase/migrations/202612060001_initial_schema.sql`.
3. Run it once and confirm it completes without errors.

This creates specialties, clinics, doctors, doctor-specialty links, availability slots and booking requests. Row Level Security is enabled. Only verified active providers appear in the public directory. Booking requests require a signed-in patient; anonymous booking is intentionally disabled until server-side anti-spam protection is added.

## 3. Add initial specialties
After the migration succeeds, run:

```sql
insert into public.specialties (name_ar, slug) values
('القلب والأوعية الدموية','cardiology'),
('الأسنان','dentistry'),
('الجلدية','dermatology'),
('العظام والمفاصل','orthopedics'),
('العيون','ophthalmology'),
('الأطفال','pediatrics'),
('النساء والتوليد','ob-gyn'),
('الباطنة','internal-medicine')
on conflict (slug) do nothing;
```

## 4. Keep credentials safe
- The Supabase project URL and publishable/anon key may be used in browser code after RLS is correctly configured.
- Never put the `service_role` key, database password, or personal patient data in GitHub or frontend JavaScript.
- Do not mark doctors/clinics verified until their credentials and details have been checked.
- Do not use real patient data for testing. Use synthetic test accounts only.

## 5. What is not live yet
This migration is only the database foundation. Authentication screens, provider onboarding, admin verification, secure booking confirmation/cancellation, notifications, rate limiting/CAPTCHA and the frontend Supabase connection still need implementation and testing. Do not advertise live booking until those steps pass end-to-end tests.

## Free-tier note
Supabase offers a free tier subject to its current limits and policies; availability, quotas and inactivity behavior can change. No paid plan is required to prepare this prototype.

# Tabibi Booking — Supabase and deployment status

The GitHub repository `tabibibooking-tech/tabibi` is connected to the Supabase project `tnesukfeodjxotflxmgf`.

## Current implementation

- Supabase project is active.
- Database schema and row-level security are deployed.
- Public specialty directory has been seeded with eight specialties.
- Patient email/password sign-up and sign-in are wired to Supabase Auth in `app.js`.
- The doctor directory reads only active doctors whose licenses are marked verified.
- The booking UI reads future available slots and submits authenticated booking requests.
- A unique partial index prevents more than one pending/confirmed request for the same slot.
- The booking trigger marks a slot unavailable after a request is submitted.

## Database migrations

- `supabase/migrations/202612060001_initial_schema.sql` is the baseline schema for the current application.
- `supabase/migrations/202612060002_align_booking_workflow.sql` adds the booking-slot workflow and verified-provider fields.
- `supabase/migrations/202612060003_security_cleanup.sql` consolidates row-level policies and revokes direct RPC execution of the trigger function.
- `supabase/migrations/202612060004_doctor_self_access.sql` lets signed-in doctors read their own provider profile before public verification.
- These files are migration source history. Do not blindly rerun them against an already-provisioned database; use the Supabase migration history and review the target environment first.

## Public key and security

The browser app uses the Supabase project URL and a publishable/legacy anon key only. These are designed for client-side use when Row Level Security is enabled. Never put a `service_role` key, database password, or other secret in `index.html`, `app.js`, or GitHub.

Provider records must be created and verified through a trusted admin process. Do not mark a provider active or license-verified without checking their credentials. Use synthetic patient accounts for testing, not real patient records.

## Important limitations before public launch

- No verified doctors or real appointment slots have been loaded yet; the directory may correctly show an empty state.
- Provider onboarding and a protected admin verification dashboard are not implemented.
- Doctors cannot yet confirm, reschedule, or cancel bookings through a dedicated dashboard.
- Patient booking history and cancellation flows are not yet implemented.
- Email/WhatsApp/SMS notifications, CAPTCHA/rate limiting, production monitoring, privacy terms and end-to-end testing remain to be completed.
- A submitted request is **pending**, not a confirmed appointment. Do not advertise live confirmed booking until the complete workflow has been tested.

## Free-tier note

The implementation is designed to start on Supabase's free tier, subject to current quotas, policies and inactivity limits. Review the current Supabase plan terms before launch.


## Pharmacy discovery (initial release)

- Added `pharmacies`, `pharmacy_products`, and `medication_requests` with RLS enabled.
- Public users can only discover pharmacies after trusted verification and activation.
- Pharmacy registration creates an inactive, unverified listing; it cannot self-activate.
- Signed-in patients can submit medicine availability requests to verified pharmacies.
- Pharmacy owners can read requests addressed to their own pharmacy and update only response fields.
- Public product visibility is limited to available products from verified active pharmacies.
- The initial UI supports pharmacy onboarding and availability requests. Inventory management, pharmacy response dashboard, subscription billing, notifications, and end-to-end testing remain future work.
- Do not treat an availability request as a prescription, confirmed reservation, or guarantee of stock. Prescription-only medicines must follow applicable Egyptian rules.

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
- Doctor/clinic self-registration now creates private pending applications. A protected admin review panel is implemented; first-owner admin enrollment is a one-time manual step documented in `ADMIN_SETUP.md`.
- A doctor dashboard now supports adding availability slots and confirming, cancelling, or completing booking requests. Patients can view their own booking history and cancel pending requests.
- Booking status changes are constrained by RLS and database transition guards. Rescheduling is not implemented yet.
- Initial Arabic privacy and terms pages are present but require legal review. Email/WhatsApp/SMS notifications, CAPTCHA/rate limiting, production monitoring, and end-to-end testing remain to be completed.
- A submitted request is **pending**, not a confirmed appointment. Do not advertise live confirmed booking until the complete workflow has been tested.

## Free-tier note

The implementation is designed to start on Supabase's free tier, subject to current quotas, policies and inactivity limits. Review the current Supabase plan terms before launch.


## Pharmacy directory (direct contact only)

- The active pharmacy feature is a directory: users enter a medicine name for their own reference, filter participating pharmacies by governorate/city/area, and call the pharmacy directly.
- The directory reads only `pharmacies` rows where both `is_active` and `is_verified` are true.
- Pharmacy registration requires a signed-in account and collects only the pharmacy name, phone, address, governorate, city, and area.
- New pharmacy profiles are created inactive and unverified. Owners cannot self-activate or self-verify their listing.
- There is no in-platform medicine request, inventory, pharmacy response dashboard, online payment, or pharmacy order workflow. The old `pharmacy_products` and `medication_requests` tables are unused and intentionally retained for now; do not populate them.
- Pharmacy approval is a manual trusted-admin action after checking the pharmacy's identity and applicable licence. See [PHARMACY_OPERATIONS.md](./PHARMACY_OPERATIONS.md).
- The medicine name is not matched against stock. The website does not guarantee availability or price; the user must call the pharmacy. Prescription medicines remain subject to applicable Egyptian rules and pharmacist review.
- Pharmacy subscriptions are a planned business model only: first three months free, then EGP 100/month. No billing or automatic collection is implemented.

## Static-site deployment with GitHub Pages

A GitHub Actions workflow is now present at `.github/workflows/deploy-pages.yml`. It uploads the repository's static site and deploys it when a commit is pushed to `main`.

One-time repository setting still required:
1. Open the repository on GitHub.
2. Go to **Settings → Pages**.
3. Under **Build and deployment**, set **Source** to **GitHub Actions**.
4. Save. The next push to `main` (or a manual workflow run) can deploy the site.
5. Check the **Actions** tab for a successful `Deploy Tabibi Booking to GitHub Pages` run. Use the published URL shown by the Pages deployment; do not assume a URL before GitHub reports it.

GitHub Pages hosting is free for a public repository subject to GitHub's current plan limits. A public deployment makes the frontend source and publishable Supabase key visible by design; keep all privileged secrets server-side. Do not treat the site as production-ready until the remaining privacy, abuse-prevention, and end-to-end checks above are complete.


## December 7 implementation update

- Added `provider_applications` and `platform_admins`, both with RLS enabled.
- Applicants can submit a doctor or clinic profile. Applicant rows are private; public directory records are created only by an authenticated administrator after independent verification.
- The website includes a protected admin review panel. Follow `ADMIN_SETUP.md` to grant the project owner the first admin role after the owner creates a normal account.
- Patients can view their own booking requests and cancel pending requests. Doctors with active, verified profiles can create availability slots and manage assigned requests.
- Booking status transitions are enforced in the database. The RPC runs as invoker; a trigger guard prevents changes to booking details, and a trigger-only function releases a slot after a valid cancellation.
- Added Arabic `privacy.html` and `terms.html` pages and linked them from the homepage. Both are initial drafts and need legal review before public launch.
- Removed the duplicate Jekyll Pages workflow so only the static-site deployment workflow remains.

## December 10 update: provider licensing and applicant status

- New migration `supabase/migrations/202612100001_provider_licensing_and_applicant_status.sql`:
  license number and license document columns, a private `provider-licenses` storage bucket with
  per-account folders, applicant read/resubmit policies, the `review_provider_application` and
  `review_pharmacy` functions, and a rebuild of the `availability_slots` read policies.
- The old `availability_slots` policy referenced `booking_requests`, which `anon` may not read, so
  logged-out visitors received `permission denied for table booking_requests` and saw no slots.
  The rebuilt policies no longer reference that table.
- Publishing a listing now happens inside a `security definer` function that requires an admin role
  and a license number, so the site can no longer set `license_verified` from the browser.
- Pharmacy approval moved from the table editor into the admin panel (`review_pharmacy`).
- Applicants read their own application at `status.html`.
- Email confirmation is a Supabase Auth setting and is not changed by this repository. Without custom SMTP, Supabase sends auth email only to organization team members (2 per hour); see `README-FIXES.md`.
- `supabase/migrations/202612100002_tighten_review_controls.sql` is a delta for the observed production state (guard triggers and the two review functions). Production should not rerun `202612100001`. Review before running; read-only checks live in `supabase/preflight/` and `supabase/manual/`.

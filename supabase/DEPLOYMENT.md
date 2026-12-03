# TABIBI — Supabase setup and deployment

This guide is for the project owner. The database schema and Edge Functions are committed on `tabibi-v2-development`; they are not live until you apply and deploy them.

## 1. Database setup (new, empty project only)

1. Open the Supabase project dashboard and choose **SQL Editor**.
2. In GitHub, open `supabase/schema.sql` on branch `tabibi-v2-development`.
3. Copy the entire file into a new SQL query.
4. Review that this is the intended new project and contains no data you need to keep.
5. Run the query. It creates application tables, enum types, triggers, indexes, row-level security policies, and initial specialty rows.
6. In **Table Editor**, confirm that the tables exist. Do not paste secrets into GitHub, chat, or frontend code.

Do not run the schema repeatedly on a database that already contains these types or tables. It is an initial schema, not a repeatable migration.

## 2. Create the first administrator

Only the project owner should do this once, after creating a trusted user account and confirming that the account ID is correct.

In SQL Editor, replace the UUID below with the actual auth user UUID from **Authentication → Users**:

```sql
update public.profiles
set role = 'admin'
where id = 'REPLACE-WITH-REAL-AUTH-USER-UUID';
```

Check the result:

```sql
select id, role from public.profiles
where id = 'REPLACE-WITH-REAL-AUTH-USER-UUID';
```

Never give this role to an untrusted account. Do not expose the service-role key.

## 3. Deploy Edge Functions

Install the Supabase CLI on a trusted computer and authenticate to the correct Supabase account. From the repository root:

```bash
supabase link --project-ref YOUR_PROJECT_REF
supabase functions deploy admin-actions
supabase functions deploy doctor-appointments
```

The project ref is the subdomain portion of the Supabase project URL. The functions use the platform-provided `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` environment variables. Do not copy the service-role key into source code or client-side settings.

## 4. Available protected actions

Call `admin-actions` with a valid signed-in administrator access token and JSON body:

- `{"action":"approve_doctor","doctor_id":"UUID"}` — approves a doctor only when a pending verification record exists; creates a pending subscription record. Does not start the trial.
- `{"action":"activate_trial","doctor_id":"UUID"}` — starts the three-month trial once, after approval.
- `{"action":"record_monthly_payment","doctor_id":"UUID"}` — records one manually verified monthly payment of 150 EGP and advances paid-through by one month. This does not collect money; verify receipt/payment externally first.
- `{"action":"suspend_doctor","doctor_id":"UUID"}` — suspends the doctor profile.

A signed-in doctor can call `doctor-appointments` with:

- `{"appointment_id":"UUID","decision":"confirm"}`
- `{"appointment_id":"UUID","decision":"cancel"}`

Only the owner doctor can change their own appointment, and only while its status is `requested`.

## 5. Business rules and important limitations

- Doctor subscription is 150 EGP/month, with a three-month trial beginning only on explicit admin activation.
- No booking commission.
- The schema includes `reconcile_subscription_lifecycle()`: expired trials and paid terms enter `past_due` with seven days of grace; after grace they become `expired`. Schedule it with Supabase Cron (pg_cron) or another trusted scheduler. Example after enabling the pg_cron extension in the dashboard: `select cron.schedule('tabibi-subscription-lifecycle', '*/15 * * * *', $select public.reconcile_subscription_lifecycle();$);` Confirm the extension/schema and schedule in your own project before relying on it.
- Expired subscriptions do not delete doctor profiles or historical appointments.
- The database prevents overlapping requested/confirmed appointments and validates clinic schedule, slot length, future time, approved doctor, subscription, and schedule exceptions when a patient submits a booking.
- The SQL schema and functions have not been executed against this live project or independently penetration-tested. Test first in a disposable Supabase project.
- The website is still a front-end prototype: authentication UI, doctor onboarding UI, live search, booking UI, admin dashboard, payment integration, email/SMS notifications, privacy policy and production deployment still need implementation.
- Do not upload real patient health information, identity documents, or medical records until security, privacy, legal, backup, and operational reviews are complete.

# Tabibi Booking — trusted admin setup

The provider review panel is protected by the `public.platform_admins` table and Supabase Row Level Security. There is no public way to grant administrator access.

## One-time setup for the project owner

1. Create a normal Tabibi Booking account from the website and confirm the email if Supabase Auth requires it.
2. In Supabase Dashboard → SQL Editor, first find the exact account row:

```sql
select id, email, created_at
from auth.users
where lower(email) = lower('YOUR_LOGIN_EMAIL');
```

3. Verify that the returned account is yours. Then grant the admin flag to that exact UUID:

```sql
insert into public.platform_admins (user_id)
values ('PASTE-YOUR-VERIFIED-USER-UUID')
on conflict (user_id) do nothing;
```

4. Sign out and back in on the website. The protected “مراجعة طلبات مقدمي الخدمة” panel should appear for that account only.

Never grant this role to an applicant or an unverified third party. Never place a service-role key or database password in the website.

## Reviewing applications

- Read the applicant details and independently verify the provider's identity, professional licence, specialty, and contact details using trusted sources.
- Only then click “اعتماد ونشر بعد التحقق”. This creates the public doctor/clinic record with verified/active flags.
- Reject incomplete or unverifiable applications. Do not approve based only on a submitted form.
- The applicant cannot set their own approval status. Pending applications are not visible in the public directory.

## Operational boundaries

- Patient-facing directory, search, and booking request features remain free.
- A booking request is pending until the provider confirms it; do not represent it as a confirmed appointment.
- Pharmacy participation is a separate direct-call directory. No stock, ordering, pharmacy dashboard, or online payment is enabled.
- Do not enter real patient data during tests; use synthetic test accounts.

## December 10 update: license review is now enforced

The review panel needs the license columns, the private `provider-licenses` bucket and the two review
functions. On the existing production database these are already present; apply only
`supabase/migrations/202612100002_tighten_review_controls.sql` after review, and assign the admin with
`supabase/manual/make-admin.sql`. Do not rerun `202612100001` there.

What the panel does now:

- Shows a count of pending applications at the top, refreshed every minute while the page is open.
- Every doctor, clinic or hospital application shows the submitted license number and a button that
  opens the uploaded license photo (a 5-minute signed link, so it is not public).
- **Approve is blocked until you tick "I reviewed the license photo".** Approval then runs
  `review_provider_application` in the database, which refuses to publish an application with no
  license number and records who checked it and when.
- **Reject asks for a reason.** The applicant reads it on the status page.
- A second panel reviews **pharmacy registrations**: same license check, then activate or reject.
  Activating is what makes a pharmacy visible in the public directory.

Applicants follow their own application at `status.html`. They see pending, approved, rejected or
needs-info, the note you wrote, and a button to correct and resubmit a rejected application.

Email alerts are optional and need your own email provider key; see `README-FIXES.md` step 6.

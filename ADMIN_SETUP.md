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

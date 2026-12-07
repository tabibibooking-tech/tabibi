# Tabibi Booking — pre-launch acceptance checklist

Do not announce a public launch until all applicable checks pass.

## Account and provider onboarding
- [ ] Create a synthetic patient account and confirm email if required.
- [ ] Submit one doctor application and one clinic application.
- [ ] Confirm applicants can read only their own application.
- [ ] Confirm pending providers do not appear in public directories.
- [ ] Set up the project owner's admin role using `ADMIN_SETUP.md`.
- [ ] Verify a non-admin account cannot see the review panel or read other applications.
- [ ] Independently verify the test provider's credentials, then approve the test application.
- [ ] Confirm only the approved, verified doctor appears publicly.

## Booking workflow
- [ ] As an approved doctor, create a future availability slot.
- [ ] As a patient, find the doctor and submit a booking request.
- [ ] Confirm the slot becomes unavailable and a duplicate request is rejected.
- [ ] Confirm the patient sees the request as pending in booking history.
- [ ] As the doctor, confirm the request; confirm the patient sees it as confirmed.
- [ ] As the doctor, complete a confirmed booking.
- [ ] Separately test patient cancellation of a pending request.
- [ ] Separately test doctor cancellation of a pending and confirmed request.
- [ ] Confirm cancelled slots become available again only when no other active booking uses them.
- [ ] Confirm users cannot change another patient's request or edit booking details after submission.

## Pharmacy directory
- [ ] Submit a pharmacy registration from a synthetic account.
- [ ] Confirm the pharmacy stays hidden until admin verification.
- [ ] Approve only after checking identity and applicable licence.
- [ ] Confirm public search filters by governorate/city/area and the phone link opens a call.
- [ ] Confirm no inventory, online ordering, medicine availability guarantee, or payment feature is shown.

## Launch readiness
- [ ] Test all flows on Android mobile and desktop.
- [ ] Review privacy and terms pages with an Egypt-qualified legal professional.
- [ ] Publish a real support/contact channel and process for privacy requests.
- [ ] Configure CAPTCHA/rate limiting and basic production monitoring.
- [ ] Verify Supabase Auth email templates, redirect URLs, and production URL settings.
- [ ] Verify GitHub Pages deployment is successful for the latest commit.
- [ ] Keep all tests synthetic; do not use real patient data.

-- Allow a signed-in doctor to read their own profile before public verification.
drop policy if exists "Public can view verified active doctors" on public.doctors;
create policy "Public can view verified doctors or own profile" on public.doctors
for select to anon, authenticated using (
  (is_active = true and license_verified = true)
  or user_id = (select auth.uid())
);

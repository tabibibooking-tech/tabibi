
create table if not exists public.pharmacies (
 id uuid primary key default gen_random_uuid(), owner_user_id uuid not null references auth.users(id) on delete cascade,
 name text not null, phone text, address text not null, governorate text not null, city text, area text not null,
 latitude double precision, longitude double precision, delivery_available boolean not null default false,
 is_active boolean not null default false, is_verified boolean not null default false,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists pharmacies_owner_idx on public.pharmacies(owner_user_id);
create index if not exists pharmacies_area_idx on public.pharmacies(governorate, area) where is_active and is_verified;
create table if not exists public.pharmacy_products (
 id uuid primary key default gen_random_uuid(), pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 medicine_name text not null, active_ingredient text, package_description text, price_egp numeric(10,2),
 availability text not null default 'unknown' check (availability in ('available','unavailable','unknown')),
 requires_prescription boolean not null default false, updated_at timestamptz not null default now(),
 unique (pharmacy_id, medicine_name, package_description)
);
create index if not exists pharmacy_products_name_idx on public.pharmacy_products using gin (to_tsvector('simple', medicine_name));
create table if not exists public.medication_requests (
 id uuid primary key default gen_random_uuid(), patient_user_id uuid not null references auth.users(id) on delete cascade,
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade, medicine_name text not null,
 quantity integer not null default 1 check (quantity between 1 and 20), notes text,
 status text not null default 'pending' check (status in ('pending','available','unavailable','cancelled','fulfilled')),
 quoted_price_egp numeric(10,2), pharmacy_response text, created_at timestamptz not null default now(), responded_at timestamptz
);
create index if not exists medication_requests_patient_idx on public.medication_requests(patient_user_id, created_at desc);
create index if not exists medication_requests_pharmacy_idx on public.medication_requests(pharmacy_id, created_at desc);
alter table public.pharmacies enable row level security;
alter table public.pharmacy_products enable row level security;
alter table public.medication_requests enable row level security;
create policy "Public can view verified active pharmacies" on public.pharmacies for select to anon, authenticated using (is_active and is_verified);
create policy "Owners can view own pharmacy" on public.pharmacies for select to authenticated using (owner_user_id = (select auth.uid()));
create policy "Owners can create own pharmacy profile" on public.pharmacies for insert to authenticated with check (owner_user_id = (select auth.uid()) and not is_active and not is_verified);
create policy "Owners can update own pharmacy profile" on public.pharmacies for update to authenticated using (owner_user_id = (select auth.uid())) with check (owner_user_id = (select auth.uid()) and not is_active and not is_verified);
create policy "Public can view available products from verified pharmacies" on public.pharmacy_products for select to anon, authenticated using (availability = 'available' and exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.is_active and p.is_verified));
create policy "Pharmacy owners can manage own products" on public.pharmacy_products for all to authenticated using (exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.owner_user_id = (select auth.uid()))) with check (exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.owner_user_id = (select auth.uid())));
create policy "Patients can create own medication requests" on public.medication_requests for insert to authenticated with check (patient_user_id = (select auth.uid()) and exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.is_active and p.is_verified));
create policy "Patients can view own medication requests" on public.medication_requests for select to authenticated using (patient_user_id = (select auth.uid()));
create policy "Pharmacies can view requests sent to them" on public.medication_requests for select to authenticated using (exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.owner_user_id = (select auth.uid())));
create policy "Pharmacies can respond to requests sent to them" on public.medication_requests for update to authenticated using (exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.owner_user_id = (select auth.uid()))) with check (exists (select 1 from public.pharmacies p where p.id = pharmacy_id and p.owner_user_id = (select auth.uid())));
grant select on public.pharmacies, public.pharmacy_products to anon, authenticated;
grant insert, select, update on public.pharmacies to authenticated;
grant select, insert, update, delete on public.pharmacy_products to authenticated;
grant select, insert on public.medication_requests to authenticated;
revoke update on public.medication_requests from anon, authenticated;
grant update (status, quoted_price_egp, pharmacy_response, responded_at) on public.medication_requests to authenticated;

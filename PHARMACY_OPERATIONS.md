# Pharmacy directory operations

## What the feature does

Tabibi Booking is a contact directory, not an online pharmacy or ordering system. A visitor can type a medicine name as a prompt for the phone call, choose a location, view verified participating pharmacies, and tap the phone number to call.

The medicine name is **not** searched against pharmacy stock. The site does not confirm availability, quote prices, accept prescriptions, reserve medicines, collect payments, or take commissions.

## Registering a pharmacy

1. The pharmacy representative creates/signs in to a Tabibi Booking account.
2. They submit the pharmacy name, phone, full address, governorate, city (optional), and area.
3. The record is created with `is_active = false` and `is_verified = false`.
4. It remains hidden from public search until a trusted administrator checks the pharmacy identity and applicable licence, then approves it.

## Manual approval (trusted administrator only)

Use the Supabase Dashboard SQL Editor while signed in as a trusted project administrator. First inspect pending records:

```sql
select id, name, phone, address, governorate, city, area, owner_user_id,
       is_active, is_verified, created_at
from public.pharmacies
where is_active = false or is_verified = false
order by created_at asc;
```

After independently checking the submitted details and licence, approve **only the specific record** by its UUID:

```sql
update public.pharmacies
set is_verified = true,
    is_active = true,
    updated_at = now()
where id = 'REPLACE-WITH-REVIEWED-PHARMACY-UUID';
```

To remove a listing from public search while investigating or after a complaint:

```sql
update public.pharmacies
set is_active = false,
    updated_at = now()
where id = 'REPLACE-WITH-PHARMACY-UUID';
```

Never place administrator credentials, service-role keys, or approval SQL in the public website. Do not approve a pharmacy solely because someone created an account or submitted a form.

## Public display and safety

- Only rows with both `is_active = true` and `is_verified = true` are public.
- The public card displays the pharmacy's name, location, address, and direct telephone link.
- The medicine field is only a call prompt; it does not establish stock or price.
- Keep the notice that availability and price must be confirmed directly with the pharmacy.
- Medicines requiring prescriptions must be dispensed according to applicable Egyptian law and pharmacist review.

## Subscription status

The planned commercial terms are three free months followed by EGP 100/month per pharmacy. This is not currently enforced in the database or website. Do not claim that billing, automatic renewal, or payment collection is live.

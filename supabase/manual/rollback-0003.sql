-- Rollback of 202612100003 only. Restores the two review routines to exactly the version that
-- production runs today (the 202612100001 file), word for word, with the same grants, and drops the
-- helper. Nothing else is touched: no triggers, no policies, no data, no storage, no auth settings.
-- If 202612100002 was applied, its guard triggers stay; use its own rollback for those.
begin;

create or replace function public.review_provider_application(
  p_application_id uuid,
  p_decision text,
  p_note text default null
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  a public.provider_applications%rowtype;
  v_doctor_id uuid;
begin
  if not public.is_platform_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject', 'needs_info') then
    raise exception 'invalid_decision';
  end if;

  select * into a from public.provider_applications where id = p_application_id for update;
  if not found then
    raise exception 'application_not_found';
  end if;

  if p_decision <> 'approve' then
    update public.provider_applications
       set status = case p_decision when 'reject' then 'rejected' else 'needs_info' end,
           admin_note = nullif(trim(coalesce(p_note, '')), ''),
           reviewed_at = now(),
           updated_at = now()
     where id = a.id;
    return p_decision;
  end if;

  if coalesce(trim(a.license_number), '') = '' then
    raise exception 'license_number_required';
  end if;

  if a.provider_type = 'doctor' then
    insert into public.doctors (
      user_id, full_name, professional_title, governorate, city, phone_public, bio,
      license_number, license_verified, license_verified_at, license_verified_by, is_active
    ) values (
      a.user_id, a.display_name, coalesce(nullif(trim(a.professional_title), ''), 'طبيب'),
      a.governorate, a.city, a.phone, a.bio,
      a.license_number, true, now(), auth.uid(), true
    )
    on conflict (user_id) do update set
      full_name = excluded.full_name,
      professional_title = excluded.professional_title,
      governorate = excluded.governorate,
      city = excluded.city,
      phone_public = excluded.phone_public,
      bio = excluded.bio,
      license_number = excluded.license_number,
      license_verified = true,
      license_verified_at = now(),
      license_verified_by = auth.uid(),
      is_active = true,
      updated_at = now()
    returning id into v_doctor_id;

    if a.specialty_id is not null then
      insert into public.doctor_specialties (doctor_id, specialty_id)
      values (v_doctor_id, a.specialty_id)
      on conflict do nothing;
    end if;
  else
    -- Clinics and hospitals both live in the clinics table: it is the only
    -- facility table in the schema and the public directory reads it.
    insert into public.clinics (
      owner_user_id, name, slug, address, city, phone, license_number, is_active, is_verified
    ) values (
      a.user_id, a.display_name, 'provider-' || left(a.id::text, 8), a.address,
      concat_ws(' - ', a.city, a.area), a.phone, a.license_number, true, true
    )
    on conflict (slug) do update set
      name = excluded.name,
      address = excluded.address,
      city = excluded.city,
      phone = excluded.phone,
      license_number = excluded.license_number,
      is_active = true,
      is_verified = true;
  end if;

  update public.provider_applications
     set status = 'approved',
         license_checked_at = now(),
         license_checked_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   where id = a.id;

  return 'approved';
end;
$$;
revoke all on function public.review_provider_application(uuid, text, text) from public, anon;
grant execute on function public.review_provider_application(uuid, text, text) to authenticated;

create or replace function public.review_pharmacy(
  p_pharmacy_id uuid,
  p_decision text,
  p_note text default null
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  p public.pharmacies%rowtype;
begin
  if not public.is_platform_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject') then
    raise exception 'invalid_decision';
  end if;

  select * into p from public.pharmacies where id = p_pharmacy_id for update;
  if not found then
    raise exception 'pharmacy_not_found';
  end if;

  if p_decision = 'approve' then
    if coalesce(trim(p.license_number), '') = '' then
      raise exception 'license_number_required';
    end if;
    update public.pharmacies
       set is_active = true, is_verified = true, review_note = null,
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  else
    update public.pharmacies
       set is_active = false, is_verified = false,
           review_note = nullif(trim(coalesce(p_note, '')), ''),
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  end if;
  return p_decision;
end;
$$;
revoke all on function public.review_pharmacy(uuid, text, text) from public, anon;
grant execute on function public.review_pharmacy(uuid, text, text) to authenticated;

revoke all on function public.review_provider_application(uuid, text, text) from public, anon;
grant execute on function public.review_provider_application(uuid, text, text) to authenticated;

create or replace function public.review_pharmacy(
  p_pharmacy_id uuid,
  p_decision text,
  p_note text default null
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  p public.pharmacies%rowtype;
begin
  if not public.is_platform_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_decision not in ('approve', 'reject') then
    raise exception 'invalid_decision';
  end if;

  select * into p from public.pharmacies where id = p_pharmacy_id for update;
  if not found then
    raise exception 'pharmacy_not_found';
  end if;

  if p_decision = 'approve' then
    if coalesce(trim(p.license_number), '') = '' then
      raise exception 'license_number_required';
    end if;
    update public.pharmacies
       set is_active = true, is_verified = true, review_note = null,
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  else
    update public.pharmacies
       set is_active = false, is_verified = false,
           review_note = nullif(trim(coalesce(p_note, '')), ''),
           reviewed_at = now(), updated_at = now()
     where id = p.id;
  end if;
  return p_decision;
end;
$$;
revoke all on function public.review_pharmacy(uuid, text, text) from public, anon;
grant execute on function public.review_pharmacy(uuid, text, text) to authenticated;

revoke all on function public.review_pharmacy(uuid, text, text) from public, anon;
grant execute on function public.review_pharmacy(uuid, text, text) to authenticated;

drop function if exists public.tabibi_license_document_ok(text, uuid);

commit;

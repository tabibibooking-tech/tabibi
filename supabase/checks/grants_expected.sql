-- The operations the signed-in site actually performs. Each row is a privilege
-- the screens need; anything missing here is a button that dies with "permission
-- denied". Reads use has_any_column_privilege because this project grants some
-- tables per column, which has_table_privilege does not see.
--
-- Empty result = every screen's privilege is present.
with expected(role_name, table_name, privilege) as (values
  -- signed-out visitors
  ('anon','doctors','SELECT'), ('anon','specialties','SELECT'),
  ('anon','doctor_specialties','SELECT'), ('anon','availability_slots','SELECT'),
  ('anon','clinics','SELECT'), ('anon','pharmacies','SELECT'),
  ('anon','pharmacy_products','SELECT'), ('anon','governorates','SELECT'),
  ('anon','areas','SELECT'),
  -- signed-in users
  -- No INSERT on doctors: a doctor row is created by the review path, and
  -- letting every signed-in user insert one would be a hole, not a feature.
  ('authenticated','doctors','SELECT'), ('authenticated','doctors','UPDATE'),
  ('authenticated','specialties','SELECT'),
  ('authenticated','doctor_specialties','SELECT'),
  ('authenticated','doctor_specialties','INSERT'),
  ('authenticated','doctor_specialties','DELETE'),
  ('authenticated','availability_slots','SELECT'),
  ('authenticated','availability_slots','INSERT'),
  ('authenticated','availability_slots','UPDATE'),
  ('authenticated','booking_requests','SELECT'),
  ('authenticated','booking_requests','INSERT'),
  ('authenticated','booking_requests','UPDATE'),
  ('authenticated','patient_profiles','SELECT'),
  ('authenticated','patient_profiles','INSERT'),
  ('authenticated','patient_profiles','UPDATE'),
  ('authenticated','doctor_notifications','SELECT'),
  ('authenticated','doctor_notifications','UPDATE'),
  ('authenticated','provider_applications','SELECT'),
  ('authenticated','provider_applications','INSERT'),
  ('authenticated','provider_applications','UPDATE'),
  ('authenticated','pharmacies','SELECT'),
  ('authenticated','pharmacies','INSERT'),
  ('authenticated','pharmacies','UPDATE'),
  ('authenticated','medication_requests','SELECT'),
  ('authenticated','medication_requests','INSERT'),
  ('authenticated','platform_admins','SELECT')
)
select e.role_name, e.table_name, e.privilege, 'missing privilege' as problem
from expected e
where not case
  when e.privilege = 'SELECT'
    then has_any_column_privilege(e.role_name, format('public.%I', e.table_name), 'SELECT')
  else has_table_privilege(e.role_name, format('public.%I', e.table_name), e.privilege)
end
order by 1,2,3;

-- The doctor's notification lives in his own profile and is written by the
-- database at the moment a booking is made, so it cannot be skipped by a page
-- that fails to call anything. Email is a daily digest on top of this, not the
-- thing he relies on.
create table if not exists public.doctor_notifications (
  id uuid primary key default gen_random_uuid(),
  doctor_id uuid not null references public.doctors(id) on delete cascade,
  booking_id uuid references public.booking_requests(id) on delete cascade,
  kind text not null default 'booking' check (kind in ('booking','cancelled')),
  body text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists doctor_notifications_doctor_time
  on public.doctor_notifications (doctor_id, created_at desc);

alter table public.doctor_notifications enable row level security;

drop policy if exists "Doctors read their own notifications" on public.doctor_notifications;
create policy "Doctors read their own notifications" on public.doctor_notifications
  for select to authenticated
  using (exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid())));

drop policy if exists "Doctors mark their own notifications read" on public.doctor_notifications;
create policy "Doctors mark their own notifications read" on public.doctor_notifications
  for update to authenticated
  using (exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid())))
  with check (exists (select 1 from public.doctors d where d.id = doctor_id and d.user_id = (select auth.uid())));

create or replace function public.tabibi_notify_booking()
returns trigger
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_when text;
begin
  if tg_op = 'INSERT' then
    select to_char(s.starts_at at time zone 'Africa/Cairo', 'DD/MM/YYYY HH24:MI')
      into v_when
      from public.availability_slots s where s.id = new.slot_id;
    insert into public.doctor_notifications (doctor_id, booking_id, kind, body)
    values (new.doctor_id, new.id, 'booking',
      'حجز جديد: ' || coalesce(new.patient_name, 'مريض') || ' — ' ||
      coalesce(v_when, 'موعد') || ' — تليفون ' || coalesce(new.patient_phone, ''));
    return new;
  end if;
  return new;
end;
$fn$;

drop trigger if exists tabibi_notify_booking_trg on public.booking_requests;
create trigger tabibi_notify_booking_trg
  after insert on public.booking_requests
  for each row execute function public.tabibi_notify_booking();

-- RLS policies decide which rows, grants decide whether the role may touch the
-- table at all. Without these the portal said "تعذر تحميل الإشعارات".
grant select, update on public.doctor_notifications to authenticated;
grant select, insert, update, delete on public.doctor_notifications to service_role;

-- Makes ONE account an admin. Replace the email below with the exact email you log in to the Tabibi site with.
-- That account must already exist and have confirmed its email. Nothing changes if it does not match exactly one account.
-- Result: a single line, "admins now: 1". It never prints emails or ids.
do $$
declare v_email text := lower(trim('PUT_YOUR_SITE_LOGIN_EMAIL_HERE')); n int;
begin
  if v_email like 'put\_%' escape '\' or v_email = '' then raise exception 'Replace the placeholder with your email first. Nothing was changed.'; end if;
  if (select count(*) from public.platform_admins) > 0 then raise exception 'An admin already exists. Nothing was changed.'; end if;
  insert into public.platform_admins (user_id)
    select id from auth.users where lower(email) = v_email and email_confirmed_at is not null;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'No confirmed account with that email. Nothing was changed.'; end if;
  raise notice 'admins now: %', (select count(*) from public.platform_admins);
end $$;
select count(*) as admins_now from public.platform_admins;

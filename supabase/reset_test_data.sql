-- STEP 2 of the launch clean-up. DELETES ALL TEST DATA AND CANNOT BE UNDONE.
-- Run reset_preview.sql first and check the numbers.
-- Deletes every courier and shop account (and their logins), all orders,
-- offers, wallet records, top-up requests, messages, location history and
-- work hours. Keeps: admin accounts, settings, zones and prices.
-- Uploaded photos are not in the database: delete them in Supabase ->
-- Storage -> uploads (select all -> Delete).
begin;

do $$
begin
  if not exists (select 1 from profiles where role = 'admin') then
    raise exception 'No admin account found, nothing was deleted (you would lose access to the admin app).';
  end if;
end $$;

delete from offers;
delete from wallet_transactions;
delete from orders;
delete from topup_requests;
delete from courier_locations;
delete from activity_days;
delete from messages;
delete from login_attempts;
delete from couriers;
delete from merchants;
delete from auth.users u
  where not exists (select 1 from profiles p where p.id = u.id and p.role = 'admin');
delete from profiles where role <> 'admin';

commit;

select 'DONE. Remaining accounts (admins):' as result, count(*) from profiles;

-- STEP 1 of the launch clean-up. Changes NOTHING: it only shows what
-- reset_test_data.sql would delete, and which admin accounts it keeps.
select 'admin accounts KEPT' as what, count(*) as how_many from profiles where role = 'admin'
union all select 'admin phones kept: ' || coalesce(string_agg(user_phone(u), ', '), 'NONE!'), null
  from auth.users u join profiles p on p.id = u.id and p.role = 'admin'
union all select 'zones KEPT', count(*) from zones
union all select 'settings KEPT', count(*) from settings
union all select 'accounts DELETED (couriers, shops, unfinished)', count(*) from auth.users u
  where not exists (select 1 from profiles p where p.id = u.id and p.role = 'admin')
union all select '  of them couriers', count(*) from couriers
union all select '  of them shops', count(*) from merchants
union all select 'orders DELETED', count(*) from orders
union all select 'wallet records DELETED', count(*) from wallet_transactions
union all select 'top-up requests DELETED', count(*) from topup_requests
union all select 'messages DELETED', count(*) from messages;

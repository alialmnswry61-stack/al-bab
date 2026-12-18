-- End-to-end test of the business rules on plain PostgreSQL:
--   psql -v ON_ERROR_STOP=1 -f tests/local_stubs.sql -f schema.sql -f tests/flow_test.sql
-- Each failure raises an exception and stops the run.
\set QUIET on
create or replace function pg_temp.as_user(u uuid) returns void language sql as
  $$ select set_config('test.uid', coalesce(u::text, ''), false) $$;
create or replace function pg_temp.expect_error(q text, pattern text) returns void language plpgsql as $$
begin
  execute q;
  raise exception 'expected error matching "%" from: %', pattern, q;
exception when others then
  if sqlerrm like 'expected error%' then raise; end if;
  if sqlerrm !~ pattern then raise exception 'wrong error "%" (wanted "%") from: %', sqlerrm, pattern, q; end if;
end $$;
create or replace function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'CHECK FAILED: %', what; end if; end $$;

-- Users: admin, merchant, couriers c1 c2 (near), c3 (far), c4 (no balance)
-- Phone accounts (as the app creates them) and one native phone account.
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', '9647700000001@phone.albab.app', '{"phone": "+9647700000001"}'),
  ('00000000-0000-0000-0000-00000000000b', '9647700000002@phone.albab.app', '{"phone": "+9647700000002"}');
insert into auth.users (id, phone) values
  ('00000000-0000-0000-0000-0000000000c1', '9647700000003'),
  ('00000000-0000-0000-0000-0000000000c2', '9647700000004'),
  ('00000000-0000-0000-0000-0000000000c3', '9647700000005'),
  ('00000000-0000-0000-0000-0000000000c4', '9647700000006');
\set A '''00000000-0000-0000-0000-00000000000a'''
\set M '''00000000-0000-0000-0000-00000000000b'''
\set C1 '''00000000-0000-0000-0000-0000000000c1'''
\set C2 '''00000000-0000-0000-0000-0000000000c2'''
\set C3 '''00000000-0000-0000-0000-0000000000c3'''
\set C4 '''00000000-0000-0000-0000-0000000000c4'''

select make_admin('07700000001');
-- The first part tests the manual approval flow; auto approval is tested below.
update settings set auto_approve = false;
insert into zones (id, name, lat, lng) values ('00000000-0000-0000-0000-0000000000f1', 'المنصور', 33.3152, 44.3366);

select pg_temp.as_user(:M);
select register_merchant('مطعم الباب', 'restaurant', 'الكرادة', 33.3150, 44.3660);
select pg_temp.check((select phone from merchants) = '+9647700000002', 'merchant phone normalized');
select pg_temp.expect_error($$select create_order('00000000-0000-0000-0000-0000000000f1', '07711111111', 15000)$$, 'غير مفعّل');
select pg_temp.expect_error($$select top_up_wallet('00000000-0000-0000-0000-0000000000c1', 10000, 'cash')$$, 'صلاحية');

do $$
declare u text;
begin
  foreach u in array array['00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000c2',
                           '00000000-0000-0000-0000-0000000000c3','00000000-0000-0000-0000-0000000000c4'] loop
    perform pg_temp.as_user(u::uuid);
    perform register_courier('مندوب تجربة', u||'/a', u||'/b', u||'/r', u||'/s', u||'/sig', true, p_residence_card_back_path => u||'/rb', p_national_id_number => right(translate(u, 'abcdef-', '123456'), 12), p_residence_card_number => 'R' || right(translate(u, 'abcdef-', '123456'), 12));
  end loop;
end $$;
-- Invite a friend: C2 re-submits naming C1 (by local phone format) as the inviter.
select pg_temp.as_user(:C2);
select pg_temp.expect_error($$select register_courier('x', '00000000-0000-0000-0000-0000000000c2/a', '00000000-0000-0000-0000-0000000000c2/b', '00000000-0000-0000-0000-0000000000c2/r', '00000000-0000-0000-0000-0000000000c2/s', '00000000-0000-0000-0000-0000000000c2/sig', true, '07799999999', p_residence_card_back_path => '00000000-0000-0000-0000-0000000000c2/rb', p_national_id_number => '000000000032', p_residence_card_number => 'R000000000032')$$, 'غير مسجل كمندوب');
select pg_temp.expect_error($$select register_courier('x', '00000000-0000-0000-0000-0000000000c2/a', '00000000-0000-0000-0000-0000000000c2/b', '00000000-0000-0000-0000-0000000000c2/r', '00000000-0000-0000-0000-0000000000c2/s', '00000000-0000-0000-0000-0000000000c2/sig', true, '07700000004', p_residence_card_back_path => '00000000-0000-0000-0000-0000000000c2/rb', p_national_id_number => '000000000032', p_residence_card_number => 'R000000000032')$$, 'نفسك');
do $$ declare u text := '00000000-0000-0000-0000-0000000000c2'; begin
  perform register_courier('مندوب تجربة', u||'/a', u||'/b', u||'/r', u||'/s', u||'/sig', true, '07700000003', p_residence_card_back_path => u||'/rb', p_national_id_number => right(translate(u, 'abcdef-', '123456'), 12), p_residence_card_number => 'R' || right(translate(u, 'abcdef-', '123456'), 12));
end $$;
select pg_temp.check((select referrer_phone from couriers where id = :C2) = '+9647700000003', 'referrer saved');
select pg_temp.as_user(:C1);
select pg_temp.check((select count(*) from my_invites()) = 1, 'my_invites lists invited friend');
select pg_temp.expect_error($$select register_courier('x', 'other/a', 'x/b', 'x/r', 'x/s', 'x/sig', true, null, '000000000031', 'R000000000031', p_residence_card_back_path => 'x/rb')$$, 'أكمل');
select pg_temp.expect_error($$select register_merchant('x', 'restaurant', '', 1, 1)$$, 'نوع حساب آخر');

select pg_temp.as_user(:A);
select set_account_status('merchant', :M, 'active');
select set_account_status('courier', :C1, 'active');
select set_account_status('courier', :C2, 'active');
select set_account_status('courier', :C3, 'active');
select set_account_status('courier', :C4, 'active');
select pg_temp.expect_error($$select top_up_wallet('00000000-0000-0000-0000-0000000000c1', 5000, 'cash')$$, '10000');
select top_up_wallet(:C1, 10000, 'zain_cash');
select top_up_wallet(:C2, 10000, 'cash');
select top_up_wallet(:C3, 10000, 'qi_card');

select pg_temp.as_user(:C4);
select pg_temp.expect_error($$select courier_heartbeat(true, 33.316, 44.367)$$, 'رصيدك نفد');
select pg_temp.as_user(:C1); select courier_heartbeat(true, 33.316, 44.367);
select pg_temp.as_user(:C2); select courier_heartbeat(true, 33.320, 44.370);
select pg_temp.as_user(:C3); select courier_heartbeat(true, 33.6, 44.9);

-- ---- Honeycomb geometry ----
select pg_temp.check(hex_ring(0.2, 0.1) = 0 and hex_ring(1.6, 0) = 1 and hex_ring(0, 3.2) = 2, 'hex rings');
select pg_temp.check(in_dispatch_hex(3.9, 0, 4) and not in_dispatch_hex(0, 3.5, 4) and not in_dispatch_hex(3, 2, 4), 'hexagon 4 km');

-- ---- Order 1: delivered ----
select pg_temp.as_user(:M);
select create_order('00000000-0000-0000-0000-0000000000f1', '07711111111', 15000, '', '2 برگر') as o1 \gset
select pg_temp.check((select delivery_fee from orders where id = :'o1') = 2000, 'fee for ~2.7 km is 2000');
select pg_temp.check((select array_agg(courier_id order by courier_id)::text from offers where order_id = :'o1')
  = '{00000000-0000-0000-0000-0000000000c1,00000000-0000-0000-0000-0000000000c2}', 'only near couriers offered');

select pg_temp.as_user(:C1); select accept_offer(:'o1');
select pg_temp.as_user(:C2); select pg_temp.expect_error(format('select accept_offer(%L)', :'o1'), 'مندوب آخر');
select pg_temp.check((select status from offers where order_id = :'o1' and courier_id = :C2) = 'taken', 'offer vanished for c2');
select pg_temp.as_user(:C1);
select pg_temp.expect_error(format('select mark_delivered(%L)', :'o1'), 'لا يمكن');
select mark_picked_up(:'o1');
select pg_temp.check(mark_delivered(:'o1') = 9750, 'commission 250 deducted at delivery');
select pg_temp.check((select active_order_id from couriers where id = :C1) is null, 'c1 free again');

-- ---- Order 2: refused by customer, no commission ----
select pg_temp.as_user(:M);
select create_order('00000000-0000-0000-0000-0000000000f1', '07722222222', 8000) as o2 \gset
select pg_temp.as_user(:C2); select accept_offer(:'o2'); select mark_picked_up(:'o2');
select pg_temp.expect_error(format('select mark_refused(%L, %L)', :'o2', ''), 'سبب');
select mark_refused(:'o2', 'الزبون لا يرد');
select pg_temp.as_user(:M); select confirm_return(:'o2');
select pg_temp.check((select balance from couriers where id = :C2) = 10000, 'no commission on refusal');
select pg_temp.check((select status from orders where id = :'o2') = 'returned', 'order returned');

-- ---- Order 3: nobody answers -> rounds widen -> no_courier -> retry -> cancel ----
select pg_temp.as_user(:M);
select create_order('00000000-0000-0000-0000-0000000000f1', '07733333333', 5000) as o3 \gset
select pg_temp.check((select count(*) from offers where order_id = :'o3' and status = 'pending') = 2, 'round 0 offers');
-- The offers run out; the outer honeycomb rings are empty, so the search
-- goes back to the centre and waits for new couriers.
do $$ begin
  update offers set expires_at = now() - interval '5 seconds' where status = 'pending';
  update orders set round_expires_at = now() - interval '1 second' where status = 'searching';
  perform dispatch_tick();
end $$;
select pg_temp.check((select status = 'searching' and dispatch_round = -1 from orders where id = :'o3'), 'rings tried, still searching');
-- The search time (90 s) runs out.
do $$ begin
  update orders set search_started_at = now() - interval '100 seconds', round_expires_at = now() - interval '1 second'
  where status = 'searching';
  perform dispatch_tick();
end $$;
select pg_temp.check((select status from orders where id = :'o3') = 'no_courier', 'no_courier after the search time');
select pg_temp.check((select count(*) from offers where order_id = :'o3' and status <> 'expired') = 0, 'all offers expired');
select pg_temp.check((select array_length(offered_to, 1) from orders where id = :'o3') = 2, 'far courier never offered');
select pg_temp.as_user(:C1); select pg_temp.expect_error(format('select accept_offer(%L)', :'o3'), 'مندوب آخر|انتهى');
select pg_temp.as_user(:M); select retry_dispatch(:'o3');
select pg_temp.check((select count(*) from offers where order_id = :'o3' and status = 'pending') = 2, 'retry offers again');
select cancel_order(:'o3');
select pg_temp.check((select count(*) from offers where order_id = :'o3' and status = 'pending') = 0, 'cancel clears offers');

-- ---- Wallet locks at zero: 10,000 covers exactly 40 orders ----
select pg_temp.as_user(:A); select adjust_wallet(:C2, -9750, 'تجربة') ;  -- c2 now 250
select pg_temp.as_user(:M);
select create_order('00000000-0000-0000-0000-0000000000f1', '07744444444', 1000) as o4 \gset
select pg_temp.as_user(:C2); select accept_offer(:'o4'); select mark_picked_up(:'o4');
select pg_temp.check(mark_delivered(:'o4') = 0, 'balance reaches zero');
select pg_temp.check((select online from couriers where id = :C2) = false, 'switched offline at zero');
select pg_temp.expect_error($$select courier_heartbeat(true)$$, 'رصيدك نفد');

-- ---- Working hours: 4th warning in a week brings a 1,000 fine ----
select pg_temp.as_user(null);
update couriers set approved_at = now() - interval '30 days';
do $$
declare d date := week_start(baghdad_day(now()) - 7);   -- last Saturday-started week
begin
  -- c1 works 7 hours on day 1, then under 6 hours on days 2..6
  insert into activity_days (courier_id, day, online_seconds)
  values ('00000000-0000-0000-0000-0000000000c1', d, 7 * 3600);
  for i in 0..5 loop perform daily_activity_review(d + i); end loop;
  perform daily_activity_review(d + 5);  -- second run of the same day changes nothing
end $$;
select pg_temp.check((select warnings_count from couriers where id = :C1) = 5, 'five warnings for c1');
select pg_temp.check((select count(*) from wallet_transactions where courier_id = :C1 and type = 'fine') = 2,
  'fined on 4th and 5th warning');
select pg_temp.check((select balance from couriers where id = :C1) = 9750 - 2000, 'fines deducted');
-- New week resets the counter.
select daily_activity_review(week_start(baghdad_day(now()) - 7) + 7);
select pg_temp.check((select warnings_count from couriers where id = :C1) = 1, 'weekly reset');

-- ---- Heartbeat counts online time ----
select pg_temp.as_user(:C3);
update couriers set last_seen_at = now() - interval '60 seconds' where id = :C3;
select pg_temp.check((courier_heartbeat(true)->>'today_seconds')::int >= 60, 'online time credited');
update couriers set last_seen_at = now() - interval '2 hours' where id = :C3;
select pg_temp.check((courier_heartbeat(true)->>'today_seconds')::int between 180 and 200, 'gap capped at 120 s');

-- ---- Row level security ----
set role authenticated;
select pg_temp.as_user(:C2);
select pg_temp.check((select count(*) from couriers) = 1, 'courier sees only self');
select pg_temp.check((select count(*) from orders) = 2, 'courier sees own orders only');
select pg_temp.check((select count(*) from merchants) = 1, 'courier sees merchants for the map');
select pg_temp.as_user(:M);
select pg_temp.check((select count(*) from couriers) = 0, 'merchant cannot read couriers');
select pg_temp.check((select count(*) from offers) = 0, 'merchant cannot read offers');
select pg_temp.check((select count(*) from wallet_transactions) = 0, 'merchant cannot read wallets');
select pg_temp.as_user(:A);
select pg_temp.check((select count(*) from couriers) = 4, 'admin sees all couriers');
select pg_temp.expect_error($$select make_admin('07700000002')$$, 'permission denied');
reset role;

-- Invite rewards: C1 already has 5 points (C2's approval). With a threshold of
-- 10 points, approving a second invitee (C5) turns them into 5,000 IQD, once.
select pg_temp.check((select referral_points from couriers where id = :C1) = 5, 'points for approved invitee');
insert into auth.users (id, phone) values ('00000000-0000-0000-0000-0000000000c5', '9647700000007');
\set C5 '''00000000-0000-0000-0000-0000000000c5'''
select pg_temp.as_user(:C5);
do $$ declare u text := '00000000-0000-0000-0000-0000000000c5'; begin
  perform register_courier('مندوب مدعو', u||'/a', u||'/b', u||'/r', u||'/s', u||'/sig', true, '07700000003', p_residence_card_back_path => u||'/rb', p_national_id_number => right(translate(u, 'abcdef-', '123456'), 12), p_residence_card_number => 'R' || right(translate(u, 'abcdef-', '123456'), 12));
end $$;
select pg_temp.as_user(:A);
select update_settings('{"referral_points_threshold": 10, "referral_reward_amount": 5000}');
select balance as c1_before from couriers where id = :C1 \gset
select set_account_status('courier', :C5, 'active');
select pg_temp.check((select balance from couriers where id = :C1) = :c1_before + 5000, 'reward added to wallet');
select pg_temp.check((select referral_points from couriers where id = :C1) = 0, 'points used up');
select pg_temp.check(exists (select 1 from wallet_transactions where courier_id = :C1 and type = 'referral_bonus'), 'reward recorded');
select set_account_status('courier', :C5, 'suspended');
select set_account_status('courier', :C5, 'active');
select pg_temp.check((select balance from couriers where id = :C1) = :c1_before + 5000, 'reward given only once');
set role authenticated;
select pg_temp.as_user(:C1);
select pg_temp.expect_error($$select reward_referrer('00000000-0000-0000-0000-0000000000c5')$$, 'permission denied');
reset role;

-- Price entered by the shop includes the delivery fee.
select pg_temp.as_user(:M);
select pg_temp.expect_error($$select create_order('00000000-0000-0000-0000-0000000000f1', '07711111111', 0, '', '', null, 1500)$$, 'أكبر من أجرة التوصيل');
select create_order('00000000-0000-0000-0000-0000000000f1', '07711111111', 0, '', '', null, 10000) as o9 \gset
select pg_temp.check((select items_price + delivery_fee from orders where id = :'o9') = 10000, 'total includes fee');
select cancel_order(:'o9');

-- Messages: help from a courier, notices from the system, replies from the admin.
select pg_temp.as_user(:C1);
select send_message('السلام عليكم، عندي مشكلة');
select pg_temp.as_user(:A);
select admin_send_message(:C1, 'وعليكم السلام، تفضل');
set role authenticated;
select pg_temp.as_user(:C1);
select pg_temp.check((select count(*) from messages where sender = 'system') >= 2, 'top-up and reward notices');
select pg_temp.check((select count(*) from messages where sender = 'admin' and not read_by_user) = 1, 'admin reply unread');
select mark_messages_read();
select pg_temp.check((select count(*) from messages where not read_by_user) = 0, 'marked read');
select pg_temp.expect_error($$select post_system_message('00000000-0000-0000-0000-0000000000c1', 'x')$$, 'permission denied');
select pg_temp.as_user(:M);
select pg_temp.check((select count(*) from messages) = 0, 'merchant cannot read courier messages');

-- Top-up request with a transfer receipt, then admin approval / rejection.
select pg_temp.as_user(:C2);
select pg_temp.expect_error($$select request_top_up('zain_cash', 500, '00000000-0000-0000-0000-0000000000c2/topups/r1')$$, 'أقل مبلغ');
select pg_temp.expect_error($$select request_top_up('zain_cash', 10000, 'x/topups/r1')$$, 'وصل');
select request_top_up('zain_cash', 10000, '00000000-0000-0000-0000-0000000000c2/topups/r1') as t1 \gset
select request_top_up('qi_card', 15000, '00000000-0000-0000-0000-0000000000c2/topups/r2') as t2 \gset
select pg_temp.expect_error($$select review_top_up('$$ || :'t1' || $$', true)$$, 'صلاحية');
select pg_temp.as_user(:A);
select balance as c2_before from couriers where id = :C2 \gset
select review_top_up(:'t1', true);
select pg_temp.check((select balance from couriers where id = :C2) = :c2_before + 10000, 'top-up request credited');
select pg_temp.expect_error($$select review_top_up('$$ || :'t1' || $$', true)$$, 'مسبقاً');
select review_top_up(:'t2', false, null, 'المبلغ لم يصل');
select pg_temp.check((select balance from couriers where id = :C2) = :c2_before + 10000, 'rejected request not credited');
select pg_temp.check((select count(*) from messages where user_id = :C2 and body like '%لم يتم قبول%') = 1, 'rejection notice');

-- Shop settings.
select pg_temp.as_user(:M);
select pg_temp.expect_error($$select update_merchant_profile('  ')$$, 'اكتب اسم المحل');
select update_merchant_profile('مطعم الباب الجديد', '00000000-0000-0000-0000-00000000000b/shop_2');
select pg_temp.check((select name from merchants where id = :M) = 'مطعم الباب الجديد', 'shop renamed');

-- Profile photo can't be changed by the courier.
select pg_temp.as_user(:C1);
select pg_temp.expect_error($$select set_courier_photo('00000000-0000-0000-0000-0000000000c1/profile_1')$$, 'does not exist');

-- Email: copied from the auth account once verified.
select pg_temp.check(sync_my_email() is null, 'phone account has no email');
reset role;
update auth.users set email = 'Courier1@Gmail.com' where id = :C1;
set role authenticated;
select pg_temp.check(sync_my_email() = 'courier1@gmail.com', 'email synced');
select pg_temp.check((select email from couriers where id = :C1) = 'courier1@gmail.com', 'courier email saved');

-- Live location and route trail (admin only).
select pg_temp.as_user(:C1);
select courier_location(33.3160, 44.3670);
select courier_location(33.3170, 44.3680);
select pg_temp.check((select count(*) from courier_locations) = 0, 'courier cannot read trails');
select pg_temp.as_user(:A);
select pg_temp.check((select count(*) from courier_locations where courier_id = :C1) >= 1, 'trail saved');
select pg_temp.check((select lat from couriers where id = :C1) = 33.3170, 'live position updated');
reset role;

-- Automatic sign-up checks and approval, admin review and change requests.
update settings set auto_approve = true;
insert into auth.users (id, phone) values
  ('00000000-0000-0000-0000-0000000000c6', '9647700000008'),
  ('00000000-0000-0000-0000-0000000000c7', '9647700000009'),
  ('00000000-0000-0000-0000-0000000000d1', '9647700000010');
\set C6 '''00000000-0000-0000-0000-0000000000c6'''
\set C7 '''00000000-0000-0000-0000-0000000000c7'''
\set M2 '''00000000-0000-0000-0000-0000000000d1'''
select pg_temp.as_user(:C6);
create or replace function pg_temp.reg(u text, nid text, rid text, hashes text[], ref text default null,
                                      chk jsonb default '{"liveness": true, "cards_ok": true, "nid_matches": true}') returns text
language sql as $$ select register_courier('مندوب جديد', u||'/a', u||'/b', u||'/r', u||'/s', u||'/sig', true, ref,
                                           nid, rid, hashes, chk, u||'/rb') $$;
select pg_temp.expect_error($$select pg_temp.reg('00000000-0000-0000-0000-0000000000c6', '1234', 'R1', '{}')$$, '12 رقماً');
select pg_temp.expect_error($$select pg_temp.reg('00000000-0000-0000-0000-0000000000c6', '000000000031', 'Z9999', '{}')$$, 'البطاقة الوطنية هذا مستخدم');
select pg_temp.expect_error($$select pg_temp.reg('00000000-0000-0000-0000-0000000000c6', '199900000001', 'R000000000031', '{}')$$, 'السكن هذا مستخدم');
select pg_temp.check(pg_temp.reg('00000000-0000-0000-0000-0000000000c6', '١٩٩٩ ٠٠٠٠ ٠٠٠١', 'z-555',
  array[repeat('a', 64), repeat('b', 64)]) = 'active', 'auto approved');
select pg_temp.check((select national_id_number from couriers where id = :C6) = '199900000001', 'arabic digits normalized');
select pg_temp.check((select not reviewed and status = 'active' from couriers where id = :C6), 'active but not reviewed');
select pg_temp.check((select count(*) from messages where user_id = :C6 and body like '%تم تفعيل حسابك%') = 1, 'welcome notice');
select pg_temp.as_user(:C7);
select pg_temp.expect_error($$select pg_temp.reg('00000000-0000-0000-0000-0000000000c7', '199900000002', 'Z556', array[repeat('b', 64)])$$, 'صورة المستمسك هذه مستخدمة');
select pg_temp.expect_error($$select pg_temp.reg('00000000-0000-0000-0000-0000000000c7', '199900000002', 'Z556', array[repeat('c', 64), repeat('c', 64)])$$, 'نفس الصورة');
select pg_temp.check(pg_temp.reg('00000000-0000-0000-0000-0000000000c7', '199900000002', 'Z556', '{}', '07700000003') = 'active', 'invitee auto approved');
select pg_temp.as_user(:A);
select referral_points as c1_points from couriers where id = :C1 \gset
select pg_temp.check((select referral_points from couriers where id = :C1) = :c1_points, 'no invite points before review');
select mark_account_reviewed('courier', :C7);
select pg_temp.check((select referral_points from couriers where id = :C1) = :c1_points + 5, 'invite points after review');
select pg_temp.check((select reviewed from couriers where id = :C7), 'marked reviewed');
-- Change request: account paused until the courier sends the information again.
select pg_temp.expect_error($$select request_account_changes('courier', '00000000-0000-0000-0000-0000000000c6', '  ')$$, 'اكتب');
select request_account_changes('courier', :C6, 'صورة بطاقة السكن غير واضحة');
select pg_temp.check((select status = 'needs_changes' and status_note like '%غير واضحة%' and not online from couriers where id = :C6), 'needs changes');
select pg_temp.check((select count(*) from messages where user_id = :C6 and body like 'طلبت الإدارة تعديل%') = 1, 'change request notice');
select pg_temp.as_user(:C6);
select pg_temp.check(pg_temp.reg('00000000-0000-0000-0000-0000000000c6', '199900000001', 'Z555', array[repeat('a', 64)]) = 'active', 're-sent with own numbers');
select pg_temp.check((select not reviewed and status_note = '' from couriers where id = :C6), 'back in review queue');
-- Shops.
select pg_temp.as_user(:M2);
select pg_temp.check(register_merchant('محل جديد', 'market', '', 32.0, 44.3) = 'active', 'shop auto approved');
select pg_temp.as_user(:A);
select request_account_changes('merchant', :M2, 'أرسل صورة المحل');
select pg_temp.as_user(:M2);
select pg_temp.check((select status from merchants where id = :M2) = 'needs_changes', 'shop needs changes');
select pg_temp.check(register_merchant('محل جديد', 'market', '', 32.0, 44.3, '00000000-0000-0000-0000-0000000000d1/shop') = 'active', 'shop re-sent');
select pg_temp.as_user(:A);
select update_settings('{"auto_approve": false}');
select pg_temp.as_user(:M2);
select pg_temp.expect_error($$select register_merchant('محل جديد', 'market', '', 32.0, 44.3)$$, 'مسجل مسبقاً');
insert into auth.users (id, phone) values ('00000000-0000-0000-0000-0000000000d2', '9647700000011');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2');
select pg_temp.check(register_merchant('محل ثاني', 'market', '', 32.0, 44.3) = 'pending', 'manual approval when auto is off');

-- Sign up with phone + email; sign in with the phone number.
reset role;
insert into auth.users (id, email, raw_user_meta_data, encrypted_password) values
  ('00000000-0000-0000-0000-0000000000e1', 'shop@gmail.com', '{"phone": "+9647700000020"}', crypt('secret1', gen_salt('bf')));
select pg_temp.expect_error($$insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e2', 'other@gmail.com', '{"phone": "07700000020"}')$$, 'مسجل في حساب آخر');
select pg_temp.expect_error($$insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e3', '9647700000020@phone.albab.app')$$, 'مسجل في حساب آخر');
set role anon;
select pg_temp.check(phone_registered('07700000020'), 'phone registered');
select pg_temp.check(not phone_registered('07700000099'), 'phone free');
select pg_temp.check(login_email('07700000020', 'wrong') is null, 'wrong password reveals nothing');
select pg_temp.check(login_email('07700000020', 'secret1') = 'shop@gmail.com', 'login email for phone');
select login_email('07700000020', 'x1'), login_email('07700000020', 'x2'), login_email('07700000020', 'x3'),
       login_email('07700000020', 'x4'), login_email('07700000020', 'x5');
select pg_temp.expect_error($$select login_email('07700000020', 'secret1')$$, 'محاولات');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select register_merchant('محل البريد', 'market', '', 32.0, 44.3);
select pg_temp.check((select email from merchants where id = '00000000-0000-0000-0000-0000000000e1') = 'shop@gmail.com', 'signup email saved');

-- Smart check not passed: waits for the admin even with auto approval.
reset role;
insert into auth.users (id, phone) values ('00000000-0000-0000-0000-0000000000c8', '9647700000030');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c8');
select pg_temp.check(pg_temp.reg('00000000-0000-0000-0000-0000000000c8', '199900000008', 'Z888', '{}', null,
  '{"liveness": true, "cards_ok": true, "nid_matches": false}') = 'pending', 'failed smart check waits for admin');
select pg_temp.check((select doc_check->>'nid_matches' from couriers where id = '00000000-0000-0000-0000-0000000000c8') = 'false', 'check saved');

-- Delete my account, then the admin erases the data.
select pg_temp.as_user(:C6);
select request_account_deletion('سافرت');
select pg_temp.check((select deletion_requested_at is not null and status = 'suspended' from couriers where id = :C6), 'deletion requested');
select pg_temp.check((select count(*) from messages where user_id = :C6 and body like 'أطلب حذف حسابي%') = 1, 'admin told');
select pg_temp.expect_error($$select erase_account('courier', '00000000-0000-0000-0000-0000000000c6')$$, 'صلاحية');
select pg_temp.as_user(:A);
select erase_account('courier', :C6);
select pg_temp.check((select name = 'حساب محذوف' and national_id_number is null and phone = '' from couriers where id = :C6), 'courier data erased');
select pg_temp.check((select count(*) from messages where user_id = :C6) = 0, 'messages erased');
select pg_temp.check(not phone_registered('07700000008'), 'phone free again');

-- New photo: the courier sends it, the admin approves it.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c8');
select request_photo_change('00000000-0000-0000-0000-0000000000c8/newphoto');
select pg_temp.expect_error($$select review_photo_change('00000000-0000-0000-0000-0000000000c8', true)$$, 'صلاحية');
select pg_temp.as_user(:A);
select review_photo_change('00000000-0000-0000-0000-0000000000c8', true);
select pg_temp.check((select photo_path = '00000000-0000-0000-0000-0000000000c8/newphoto' and pending_photo_path is null
  from couriers where id = '00000000-0000-0000-0000-0000000000c8'), 'photo change approved');

-- Featured badge with a low threshold.
select update_settings('{"badge_courier_orders": 1, "badge_merchant_orders": 1}');
select pg_temp.check((select count(*) from merchants where featured) >= 1, 'merchant badge');
select pg_temp.check(not exists (select 1 from couriers where featured and status <> 'active'), 'badge only for active');
select update_settings('{"badge_courier_orders": 40, "badge_merchant_orders": 40}');
select pg_temp.check(not exists (select 1 from merchants where featured), 'badge removed');

-- Finance summary.
select pg_temp.as_user(:A);
insert into finance_entries (kind, amount, category) values ('expense', 1000, 'إعلانات'), ('income', 500, 'أخرى');
select finance_summary(now() - interval '1 day', now() + interval '1 day') as fs \gset
select pg_temp.check(
  (:'fs'::jsonb->>'trips')::int >= 1 and (:'fs'::jsonb->>'commissions')::int >= 250
  and (:'fs'::jsonb->>'expenses')::int = 1000 and (:'fs'::jsonb->>'income')::int = 500
  and (:'fs'::jsonb->>'net_profit')::int = (:'fs'::jsonb->>'commissions')::int + (:'fs'::jsonb->>'fines')::int
      + 500 - (:'fs'::jsonb->>'rewards')::int - 1000, 'finance summary');
select pg_temp.as_user(:M);
select pg_temp.expect_error($$select finance_summary(now() - interval '1 day', now())$$, 'صلاحية');

-- ---- Bike or car, and several orders in one trip ----
select pg_temp.as_user(:A);
select top_up_wallet(:C1, 10000, 'cash'); select top_up_wallet(:C2, 10000, 'cash');
select set_courier_vehicle(:C1, 'car');
select update_settings('{"car_extra_fee": 1000}');
select pg_temp.as_user(:C1); select courier_heartbeat(true, 33.316, 44.367);
select pg_temp.as_user(:C2); select courier_heartbeat(true, 33.320, 44.370);
select pg_temp.as_user(:M);
select pg_temp.expect_error($$select create_order('00000000-0000-0000-0000-0000000000f1', '07711111111', 0, p_vehicle_type => 'truck')$$, 'دراجة أو سيارة');
select create_order('00000000-0000-0000-0000-0000000000f1', '07755555555', 0, p_total_price => 13000, p_vehicle_type => 'car') as o5 \gset
select pg_temp.check((select delivery_fee = 3000 and items_price = 10000 and vehicle_type = 'car' from orders where id = :'o5'),
  'car fee = bike fee + 1000');
select pg_temp.check(exists (select 1 from offers where order_id = :'o5' and courier_id = :C1)
  and not exists (select 1 from offers f join couriers c on c.id = f.courier_id where f.order_id = :'o5' and c.vehicle_type <> 'car'),
  'car order offered to car couriers only');
select pg_temp.check((select vehicle_type from offers where order_id = :'o5' and courier_id = :C1) = 'car', 'offer shows car');
select pg_temp.as_user(:C1); select accept_offer(:'o5'); select mark_picked_up(:'o5'); select mark_delivered(:'o5');
select pg_temp.as_user(:A);
select pg_temp.expect_error($$select set_courier_vehicle('00000000-0000-0000-0000-0000000000c1', 'boat')$$, 'غير موجود');

-- Three orders in one bike trip: the car courier C1 is not offered it.
select pg_temp.as_user(:M);
select pg_temp.expect_error($$select create_order(null, null, 1000, p_order_count => 11)$$, 'من 1 إلى 10');
select create_order(null, null, 20000, p_order_count => 3, p_notes => '3 وجبات') as o6 \gset
select pg_temp.check((select order_count = 3 and delivery_fee = 0 and customer_phone = '' from orders where id = :'o6'), 'trip created');
select pg_temp.check(exists (select 1 from offers where order_id = :'o6' and courier_id = :C2)
  and not exists (select 1 from offers where order_id = :'o6' and courier_id = :C1), 'bike trip not offered to the car');
select pg_temp.as_user(:C2);
select pg_temp.check((select order_count from offers where order_id = :'o6' and courier_id = :C2) = 3, 'offer shows 3 orders');
select accept_offer(:'o6');
select balance as b2 from couriers where id = :C2 \gset
select pg_temp.expect_error(format('select deliver_stop(%L, 33.3152, 44.3366)', :'o6'), 'لا يمكن');
select mark_picked_up(:'o6');
select pg_temp.expect_error(format('select mark_delivered(%L)', :'o6'), 'واحداً واحداً');
select pg_temp.expect_error(format('select deliver_stop(%L)', :'o6'), 'حدد موقع');
-- 1st customer: GPS position near المنصور (~2.7 km -> 2000).
select pg_temp.check(deliver_stop(:'o6', 33.3152, 44.3366, p_customer_phone => '07766666666') = :b2 - 250, 'stop 1 commission');
select refuse_stop(:'o6', 'لا يرد');
select pg_temp.check((select status from orders where id = :'o6') = 'picked_up', 'trip goes on after a refusal');
select pg_temp.check(deliver_stop(:'o6', p_zone_id => '00000000-0000-0000-0000-0000000000f1') = :b2 - 500, 'stop 3 by area');
select pg_temp.expect_error(format('select deliver_stop(%L, 33.3152, 44.3366)', :'o6'), 'لا يمكن');
select pg_temp.check((select status = 'refused' and delivery_fee = 4000 and commission = 500
  and jsonb_array_length(stops) = 3 and stops->0->>'zone_name' = 'المنصور' and stops->0->>'phone' = '+9647766666666'
  from orders where id = :'o6'), 'trip ends refused with 2 delivered');
select pg_temp.check((select active_order_id from couriers where id = :C2) = :'o6', 'courier must bring the refused order back');
select pg_temp.as_user(:M); select confirm_return(:'o6');
select pg_temp.check((select status = 'delivered' and returned_at is not null and stops->1->>'status' = 'returned'
  from orders where id = :'o6'), 'delivered ones stay delivered after the return');
select pg_temp.check((select active_order_id from couriers where id = :C2) is null, 'c2 free after the trip');

-- A trip with every customer taking the order ends by itself.
select create_order(null, null, 5000, p_order_count => 2) as o7 \gset
select pg_temp.as_user(:C2); select accept_offer(:'o7'); select mark_picked_up(:'o7');
select deliver_stop(:'o7', 33.3152, 44.3366); select deliver_stop(:'o7', 33.3152, 44.3366);
select pg_temp.check((select status = 'delivered' and commission = 500 from orders where id = :'o7'), 'full trip delivered');
select pg_temp.check((select active_order_id is null and balance = :b2 - 1000 from couriers where id = :C2), 'c2 paid 4 commissions');
select pg_temp.as_user(:A);
select finance_summary(now() - interval '1 day', now() + interval '1 day') as fs2 \gset
select pg_temp.check((:'fs2'::jsonb->>'trips')::int = (:'fs'::jsonb->>'trips')::int + 5, 'finance counts each delivered customer');

-- ---- Personal accounts, stuta and Kia: hidden until the admin switches them on ----
insert into auth.users (id, phone) values ('00000000-0000-0000-0000-0000000000e7', '9647700000091'),
  ('00000000-0000-0000-0000-0000000000e8', '9647700000092');
\set P '''00000000-0000-0000-0000-0000000000e7'''
\set K '''00000000-0000-0000-0000-0000000000e8'''
select pg_temp.as_user(:P);
select pg_temp.expect_error($$select register_personal('زبون')$$, 'غير متاح');
select pg_temp.as_user(:K);
select pg_temp.expect_error($$select register_courier('مندوب كيا', '00000000-0000-0000-0000-0000000000e8/a', '00000000-0000-0000-0000-0000000000e8/b', '00000000-0000-0000-0000-0000000000e8/r', '00000000-0000-0000-0000-0000000000e8/s', '00000000-0000-0000-0000-0000000000e8/sig', true, p_residence_card_back_path => '00000000-0000-0000-0000-0000000000e8/rb', p_national_id_number => '000000000921', p_residence_card_number => 'R921', p_vehicle_type => 'kia')$$, 'نوع العجلة');
select pg_temp.as_user(:A);
select update_settings('{"personal_enabled": true}');
select update_vehicle_type('kia', '{"active": true}');
select update_vehicle_type('bike', '{"active": false}');
select pg_temp.check((select active from vehicle_types where code = 'bike'), 'bike can not be switched off');
select pg_temp.as_user(:K);
do $$ declare u text := '00000000-0000-0000-0000-0000000000e8'; begin
  perform register_courier('مندوب كيا', u||'/a', u||'/b', u||'/r', u||'/s', u||'/sig', true,
    p_residence_card_back_path => u||'/rb', p_national_id_number => '000000000921', p_residence_card_number => 'R921',
    p_vehicle_type => 'kia', p_vehicle_plate => 'نجف 1', p_driving_licence_path => u||'/dl',
    p_vehicle_registration_path => u||'/vr', p_vehicle_photo_path => u||'/vp', p_vehicle_capacity => '5 طن');
end $$;
select pg_temp.as_user(:A);
select set_account_status('courier', :K, 'active');
select pg_temp.expect_error($$select top_up_wallet('00000000-0000-0000-0000-0000000000e8', 10000, 'cash')$$, '25000');
select top_up_wallet(:K, 25000, 'cash');
select pg_temp.as_user(:K); select courier_heartbeat(true, 33.316, 44.367);
select pg_temp.as_user(:P); select register_personal('زبون تجربة');
select pg_temp.expect_error($$select create_order('00000000-0000-0000-0000-0000000000f1', '07711111111', 1000)$$, 'الحساب الشخصي');
insert into zones (id, name, lat, lng) values ('00000000-0000-0000-0000-0000000000f2', 'الكرادة', 33.3150, 44.3660);
select pg_temp.expect_error($$select create_personal_order('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f1', 'stuta')$$, 'نوع العجلة');
select create_personal_order('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f1', 'kia') as o8 \gset
select pg_temp.check((select order_kind = 'personal' and delivery_fee = 15000 from orders where id = :'o8'), 'kia trip price');
select pg_temp.check(exists (select 1 from offers where order_id = :'o8' and courier_id = :K)
  and not exists (select 1 from offers f join couriers c on c.id = f.courier_id where f.order_id = :'o8' and c.vehicle_type <> 'kia'),
  'kia request only to kia couriers');
select pg_temp.as_user(:K); select accept_offer(:'o8'); select mark_picked_up(:'o8');
select pg_temp.check(mark_delivered(:'o8') = 24000, 'kia commission 1000');
-- Switched off again: no new requests or signups.
select pg_temp.as_user(:A); select update_settings('{"personal_enabled": false}');
select pg_temp.as_user(:P);
select pg_temp.expect_error($$select create_personal_order('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f1', 'kia')$$, 'متوقف');

\echo 'ALL DATABASE TESTS PASSED'

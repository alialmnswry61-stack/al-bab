-- =====================================================================
-- QWK (Al-Bab) — database, rules and business logic for Supabase.
-- Run this whole file once in Supabase: SQL Editor -> New query -> Run.
-- Then run platform.sql (storage, realtime, timers).
--
-- Clients only READ tables (row level security). Every change goes through
-- the functions below (security definer), so nobody can change a wallet
-- balance or an order status from their phone.
-- Money is whole Iraqi dinars (IQD). Times are stored in UTC.
-- =====================================================================

-- ---------- Settings (one row, editable by the admin) ----------
create table if not exists settings (
  id int primary key default 1 check (id = 1),
  commission_per_order int not null default 250,      -- deducted at delivery
  min_top_up int not null default 10000,
  offer_timeout_sec int not null default 10,
  dispatch_radii_km numeric[] not null default '{3,5,8,12}',
  -- Fixed fee per area, by the area's distance from the merchant.
  fee_bands jsonb not null default '[{"max_km":3,"fee":2000},{"max_km":6,"fee":3000},{"max_km":10,"fee":4000},{"max_km":15,"fee":5000},{"max_km":25,"fee":7000},{"max_km":40,"fee":10000},{"max_km":60,"fee":15000}]',
  min_daily_online_hours int not null default 6,
  warnings_before_fine int not null default 4,
  fine_amount int not null default 1000
);
-- Invite rewards: points per approved invitee; every full threshold of
-- points turns into wallet balance for the inviter.
alter table settings add column if not exists referral_points_per_invite int not null default 5;
alter table settings add column if not exists referral_points_threshold int not null default 50;
alter table settings add column if not exists referral_reward_amount int not null default 5000;
-- Where couriers send top-up money (shown in the courier app).
alter table settings add column if not exists zain_cash_number text not null default '07808799567';
alter table settings add column if not exists qi_card_number text not null default '07808799567';
-- New couriers and shops are activated as soon as the automatic checks pass;
-- the admin reviews them afterwards. Off = wait for the admin as before.
alter table settings add column if not exists auto_approve boolean not null default true;
-- Every account must add and verify an email before using the app (turn on
-- after Gmail SMTP is set up in Supabase).
alter table settings add column if not exists require_email boolean not null default false;
-- "Featured" badge: delivered orders in the last 30 days needed for a
-- courier / a shop to get it (no fine in that time for couriers).
alter table settings add column if not exists badge_courier_orders int not null default 40;
alter table settings add column if not exists badge_merchant_orders int not null default 40;
-- Honeycomb dispatch: couriers inside a hexagon of this size (km, centre to
-- corner) around the shop; the search stops after dispatch_search_sec.
alter table settings add column if not exists dispatch_hex_km numeric not null default 4;
alter table settings add column if not exists dispatch_search_sec int not null default 90;
insert into settings (id) values (1) on conflict do nothing;

-- ---------- Accounts ----------
create table if not exists profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role text not null check (role in ('admin', 'merchant', 'courier')),
  created_at timestamptz not null default now()
);

create table if not exists merchants (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null,
  category text not null,
  phone text not null,
  address text not null default '',
  lat double precision not null,
  lng double precision not null,
  photo_path text,
  status text not null default 'pending' check (status in ('pending', 'active', 'suspended', 'rejected')),
  status_note text not null default '',
  approved_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists couriers (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null,
  phone text not null,
  national_id_front_path text not null,
  national_id_back_path text not null,
  residence_card_path text not null,
  selfie_path text not null,
  signature_path text not null,
  pledge_text text not null,
  pledge_signed_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending', 'active', 'suspended', 'rejected')),
  status_note text not null default '',
  balance int not null default 0,
  online boolean not null default false,
  lat double precision,
  lng double precision,
  last_seen_at timestamptz,
  active_order_id uuid,
  warnings_week date,                 -- Saturday that starts the week
  warnings_count int not null default 0,
  approved_at timestamptz,
  created_at timestamptz not null default now()
);

-- "Invite a friend": who invited this courier (saved at signup).
alter table couriers add column if not exists referred_by uuid references couriers (id) on delete set null;
alter table couriers add column if not exists referrer_name text;
alter table couriers add column if not exists referrer_phone text;
alter table couriers add column if not exists referral_points int not null default 0;
alter table couriers add column if not exists referral_rewarded boolean not null default false; -- inviter already got points for this courier

-- Sign-up checks and the admin's later review.
--   needs_changes = the admin asked the account to fix its information.
--   reviewed = false until the admin has looked at a new (or re-sent) signup.
alter table couriers add column if not exists national_id_number text;
alter table couriers add column if not exists residence_card_number text;
alter table couriers add column if not exists residence_card_back_path text; -- back side of the residence card (2026-12-16)
alter table couriers add column if not exists doc_hashes text[] not null default '{}'; -- sha256 of the document photos
alter table couriers add column if not exists reviewed boolean not null default true;
alter table couriers add column if not exists reviewed_at timestamptz;
alter table merchants add column if not exists reviewed boolean not null default true;
alter table couriers add column if not exists email text;
-- Results of the smart document check done on the courier's phone (live
-- selfie, card photos, card number read from the card). Shown to the admin.
alter table couriers add column if not exists doc_check jsonb not null default '{}';
-- "Delete my account" (required by Google Play); the admin erases the data.
alter table couriers add column if not exists deletion_requested_at timestamptz;
alter table merchants add column if not exists deletion_requested_at timestamptz;
alter table merchants add column if not exists email text;
alter table profiles add column if not exists email text;
alter table merchants add column if not exists reviewed_at timestamptz;
alter table couriers drop constraint if exists couriers_status_check;
alter table couriers add constraint couriers_status_check
  check (status in ('pending', 'active', 'suspended', 'rejected', 'needs_changes'));
alter table merchants drop constraint if exists merchants_status_check;
alter table merchants add constraint merchants_status_check
  check (status in ('pending', 'active', 'suspended', 'rejected', 'needs_changes'));
-- One account per national ID card and per residence card.
create unique index if not exists couriers_national_id_number_key on couriers (national_id_number)
  where national_id_number is not null;
create unique index if not exists couriers_residence_card_number_key on couriers (residence_card_number)
  where residence_card_number is not null;

create table if not exists zones (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  lat double precision not null,
  lng double precision not null,
  active boolean not null default true
);

-- ---------- Bike or car (2026-12-17) ----------
-- Each courier rides a bike or drives a car (older couriers are bikes). The
-- shop chooses which one it wants for every order; a car order costs
-- settings.car_extra_fee more than the same bike order.
alter table settings add column if not exists car_extra_fee int not null default 1000;
alter table couriers add column if not exists vehicle_type text not null default 'bike';
alter table couriers drop constraint if exists couriers_vehicle_type_check;
alter table couriers add constraint couriers_vehicle_type_check check (vehicle_type in ('bike', 'car', 'stuta', 'kia'));
alter table couriers add column if not exists vehicle_capacity text;            -- e.g. "5 طن" for a Kia

-- ---------- Personal accounts, stuta and Kia (2026-12-17) ----------
-- A personal account (in the shop app) asks for a courier to carry its own
-- things from one place to another. Stuta (tuk-tuk) and Kia (5-ton truck)
-- serve personal accounts only. All of it stays hidden in the apps until
-- the admin switches it on: settings.personal_enabled and each vehicle's
-- `active`. Bike and car are always on and take the shops' orders.
--   commission / min_top_up: for stuta and Kia (bike and car follow settings).
--   fee_bands: price of a personal trip by pickup -> drop-off distance.
--   dispatch_km: search hexagon for personal requests (null = settings).
create table if not exists vehicle_types (
  code text primary key,
  name text not null,
  commission int not null check (commission >= 0),
  min_top_up int not null check (min_top_up >= 0),
  carries_goods boolean not null default true,
  carries_passengers boolean not null default false,
  takes_shop_orders boolean not null default false,
  fee_bands jsonb not null,
  active boolean not null default true,
  sort int not null default 0,
  dispatch_km numeric
);
insert into vehicle_types (code, name, commission, min_top_up, carries_passengers, takes_shop_orders, fee_bands, active, sort, dispatch_km)
values
  ('bike', 'دراجة', 250, 10000, false, true,
   '[{"max_km":3,"fee":2000},{"max_km":6,"fee":3000},{"max_km":10,"fee":4000},{"max_km":15,"fee":5000},{"max_km":25,"fee":7000},{"max_km":40,"fee":10000},{"max_km":60,"fee":15000}]', true, 1, null),
  ('car', 'سيارة', 250, 10000, true, true,
   '[{"max_km":3,"fee":3000},{"max_km":6,"fee":4000},{"max_km":10,"fee":5000},{"max_km":15,"fee":6000},{"max_km":25,"fee":8000},{"max_km":40,"fee":11000},{"max_km":60,"fee":16000}]', true, 2, 8),
  ('stuta', 'ستوتة', 500, 15000, false, false,
   '[{"max_km":3,"fee":5000},{"max_km":6,"fee":7000},{"max_km":10,"fee":10000},{"max_km":15,"fee":12000},{"max_km":25,"fee":15000},{"max_km":40,"fee":20000}]', false, 3, 8),
  ('kia', 'كيا حمل', 1000, 25000, false, false,
   '[{"max_km":3,"fee":15000},{"max_km":6,"fee":20000},{"max_km":10,"fee":25000},{"max_km":15,"fee":30000},{"max_km":25,"fee":40000},{"max_km":40,"fee":50000},{"max_km":60,"fee":65000}]', false, 4, 15)
on conflict (code) do nothing;
alter table settings add column if not exists personal_enabled boolean not null default false;
-- Passenger trips (car only) are built but hidden until switched on.
alter table settings add column if not exists passengers_enabled boolean not null default false;
alter table merchants add column if not exists account_type text not null default 'business';
alter table merchants drop constraint if exists merchants_account_type_check;
alter table merchants add constraint merchants_account_type_check check (account_type in ('business', 'personal'));
-- A car's papers: plate number, driving licence (إجازة السوق), registration
-- (السنوية) and a photo of the car showing the plate.
alter table couriers add column if not exists vehicle_plate text;
alter table couriers add column if not exists driving_licence_path text;
alter table couriers add column if not exists vehicle_registration_path text;
alter table couriers add column if not exists vehicle_photo_path text;

-- ---------- Orders ----------
create table if not exists orders (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references merchants (id),
  merchant_name text not null,
  merchant_phone text not null,
  merchant_lat double precision not null,
  merchant_lng double precision not null,
  customer_phone text not null,
  customer_address text not null default '',
  zone_id uuid references zones (id),
  zone_name text not null,
  zone_lat double precision not null,
  zone_lng double precision not null,
  distance_km numeric not null,
  items_price int not null check (items_price >= 0),
  delivery_fee int not null,
  receipt_photo_path text,
  notes text not null default '',
  status text not null default 'searching' check (status in
    ('searching', 'no_courier', 'accepted', 'picked_up', 'delivered', 'refused', 'returned', 'cancelled')),
  courier_id uuid references couriers (id),
  courier_name text,
  courier_phone text,
  dispatch_attempt int not null default 0,
  dispatch_round int not null default -1,
  round_expires_at timestamptz,
  offered_to uuid[] not null default '{}',
  refusal_reason text,
  commission int,
  cancelled_by text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  accepted_at timestamptz,
  picked_up_at timestamptz,
  delivered_at timestamptz,
  refused_at timestamptz,
  returned_at timestamptz
);
create index if not exists orders_merchant_idx on orders (merchant_id, created_at desc);
create index if not exists orders_courier_idx on orders (courier_id, created_at desc);
alter table orders add column if not exists search_started_at timestamptz not null default now();
create index if not exists orders_searching_idx on orders (round_expires_at) where status = 'searching';
-- Bike or car, chosen by the shop.
alter table orders add column if not exists vehicle_type text not null default 'bike';
alter table orders drop constraint if exists orders_vehicle_type_check;
alter table orders add constraint orders_vehicle_type_check check (vehicle_type in ('bike', 'car', 'stuta', 'kia'));
-- Personal requests (order_kind = personal): merchant_* holds the person who
-- asked and the pickup point; zone_* is the drop-off; delivery_fee is the
-- trip price the customer pays the courier in cash at loading.
alter table orders add column if not exists order_kind text not null default 'shop';
alter table orders drop constraint if exists orders_order_kind_check;
alter table orders add constraint orders_order_kind_check check (order_kind in ('shop', 'personal'));
alter table orders add column if not exists service text not null default 'goods';
alter table orders drop constraint if exists orders_service_check;
alter table orders add constraint orders_service_check check (service in ('goods', 'passengers'));
alter table orders add column if not exists passengers int;
alter table orders add column if not exists pickup_name text not null default '';
alter table orders add column if not exists pickup_address text not null default '';
-- Several orders in one trip: the courier takes order_count orders from the
-- shop at once and delivers them one by one. The customers' places are not
-- known in advance: at each customer the courier saves where they are, and
-- that stop's fee comes from its distance to the shop. `stops` holds one
-- entry per handled order: {n, status delivered|refused|returned, lat, lng,
-- zone_name, km, fee, commission, phone, reason, at}. delivery_fee and
-- commission are the sums of the delivered stops.
alter table orders add column if not exists order_count int not null default 1;
alter table orders drop constraint if exists orders_order_count_check;
alter table orders add constraint orders_order_count_check check (order_count between 1 and 10);
alter table orders add column if not exists stops jsonb not null default '[]';

create table if not exists offers (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id) on delete cascade,
  courier_id uuid not null references couriers (id),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected', 'expired', 'taken', 'cancelled')),
  expires_at timestamptz not null,
  distance_to_merchant_km numeric not null,
  -- Copied so the courier sees the offer without reading the order.
  merchant_name text not null,
  merchant_lat double precision not null,
  merchant_lng double precision not null,
  zone_name text not null,
  items_price int not null,
  delivery_fee int not null,
  created_at timestamptz not null default now(),
  unique (order_id, courier_id)
);
create index if not exists offers_courier_idx on offers (courier_id, status);
alter table offers add column if not exists vehicle_type text not null default 'bike';
alter table offers add column if not exists order_count int not null default 1;
alter table offers add column if not exists order_kind text not null default 'shop';
alter table offers add column if not exists service text not null default 'goods';
alter table offers add column if not exists pickup_name text not null default '';

create table if not exists wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  courier_id uuid not null references couriers (id),
  type text not null check (type in ('topup', 'commission', 'fine', 'adjustment')),
  amount int not null,
  balance_after int not null,
  method text,
  reference text not null default '',
  order_id uuid references orders (id),
  note text not null default '',
  created_by uuid,          -- admin who did it; null = system
  created_at timestamptz not null default now()
);
alter table wallet_transactions drop constraint if exists wallet_transactions_type_check;
alter table wallet_transactions add constraint wallet_transactions_type_check
  check (type in ('topup', 'commission', 'fine', 'adjustment', 'referral_bonus'));
create index if not exists wallet_courier_idx on wallet_transactions (courier_id, created_at desc);

-- ---------- Messages between the administration and couriers/merchants ----------
-- One conversation per account. sender: user (courier/merchant), admin, or
-- system (automatic notices such as a wallet top-up or an invite reward).
create table if not exists messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  sender text not null check (sender in ('user', 'admin', 'system')),
  body text not null,
  read_by_user boolean not null default false,
  read_by_admin boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists messages_user_idx on messages (user_id, created_at desc);

-- ---------- Top-up requests: courier sends money, uploads the transfer receipt ----------
create table if not exists topup_requests (
  id uuid primary key default gen_random_uuid(),
  courier_id uuid not null references couriers (id) on delete cascade,
  method text not null check (method in ('zain_cash', 'qi_card')),
  amount int not null,
  receipt_path text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  note text not null default '',
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists topup_requests_idx on topup_requests (status, created_at desc);

-- ---------- Finance: the admin's own income and expenses ----------
-- Trip profit (commissions), fines, wallet top-ups and invite rewards come
-- from orders and wallet_transactions; this table holds what the admin
-- enters by hand (rent, salaries, ads, other income...).
create table if not exists finance_entries (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('income', 'expense')),
  amount int not null check (amount > 0),
  category text not null default '',
  note text not null default '',
  at date not null default current_date,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists finance_entries_at_idx on finance_entries (at desc);

-- ---------- Live courier positions (route trail for the administration) ----------
create table if not exists courier_locations (
  id bigint generated always as identity primary key,
  courier_id uuid not null references couriers (id) on delete cascade,
  order_id uuid,
  lat double precision not null,
  lng double precision not null,
  at timestamptz not null default now()
);
create index if not exists courier_locations_idx on courier_locations (courier_id, at desc);
alter table couriers add column if not exists location_at timestamptz;
-- Profile photo the courier can change; the signup selfie stays as the ID check.
alter table couriers add column if not exists photo_path text;
-- A new live photo the courier sent; it replaces photo_path once the admin
-- approves it.
alter table couriers add column if not exists pending_photo_path text;
alter table couriers add column if not exists pending_photo_at timestamptz;
-- Featured badge (refresh_badges, nightly and on settings change).
alter table couriers add column if not exists featured boolean not null default false;
alter table merchants add column if not exists featured boolean not null default false;

create table if not exists activity_days (
  courier_id uuid not null references couriers (id) on delete cascade,
  day date not null,        -- Baghdad calendar day
  online_seconds int not null default 0,
  reviewed boolean not null default false,
  warned boolean not null default false,
  fined boolean not null default false,
  primary key (courier_id, day)
);

-- =====================================================================
-- Helpers
-- =====================================================================
create or replace function my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid()
$$;

create or replace function is_admin() returns boolean
language sql stable as $$ select coalesce(my_role() = 'admin', false) $$;

create or replace function fail(msg text) returns void
language plpgsql as $$ begin raise exception using message = msg, errcode = 'P0001'; end $$;

create or replace function require_role(r text) returns uuid
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then perform fail('يجب تسجيل الدخول'); end if;
  if coalesce(my_role(), '') <> r then perform fail('ليست لديك صلاحية لهذا الإجراء'); end if;
  return auth.uid();
end $$;

create or replace function distance_km(lat1 double precision, lng1 double precision,
                                       lat2 double precision, lng2 double precision)
returns double precision language sql immutable as $$
  select 2 * 6371 * asin(least(1, sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2) +
    cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2))))
$$;

-- Fee for an area at `km` from the merchant; null = out of coverage.
create or replace function fee_for_distance(km double precision) returns int
language sql stable as $$
  select (b->>'fee')::int
  from settings s, jsonb_array_elements(s.fee_bands) b
  where km <= (b->>'max_km')::numeric
  order by (b->>'max_km')::numeric
  limit 1
$$;

-- Fee of one delivery: the distance band, plus the extra for a car.
create or replace function order_fee(km double precision, vehicle text) returns int
language sql stable as $$
  select fee_for_distance(km) + case when vehicle = 'car' then (select car_extra_fee from settings where id = 1) else 0 end
$$;

-- Commission per order and smallest top-up for a vehicle: bike and car
-- follow the settings; stuta and Kia have their own.
create or replace function vehicle_commission(v text) returns int
language sql stable as $$
  select case when v in ('stuta', 'kia')
              then coalesce((select commission from vehicle_types where code = v), s.commission_per_order)
              else s.commission_per_order end
  from settings s where s.id = 1
$$;
create or replace function vehicle_min_top_up(v text) returns int
language sql stable as $$
  select case when v in ('stuta', 'kia')
              then coalesce((select min_top_up from vehicle_types where code = v), s.min_top_up)
              else s.min_top_up end
  from settings s where s.id = 1
$$;
-- Price of a personal trip of `km` with vehicle v; null = too far.
create or replace function vehicle_fee(v text, km double precision) returns int
language sql stable as $$
  select (b->>'fee')::int
  from vehicle_types t, jsonb_array_elements(t.fee_bands) b
  where t.code = v and km <= (b->>'max_km')::numeric
  order by (b->>'max_km')::numeric
  limit 1
$$;

create or replace function baghdad_day(t timestamptz) returns date
language sql immutable as $$ select (t at time zone 'Asia/Baghdad')::date $$;

-- Weeks start on Saturday (Iraqi working week).
create or replace function week_start(d date) returns date
language sql immutable as $$ select d - ((extract(dow from d)::int + 1) % 7) $$;

create or replace function storage_path_ok(p text) returns boolean
language sql stable as $$
  select p is not null and p like auth.uid()::text || '/%' and position('..' in p) = 0
$$;

create or replace function normalize_phone(p text) returns text
language plpgsql immutable as $$
declare d text := regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g');
begin
  if d like '964%' then d := substr(d, 4); end if;
  if d like '0%' then d := substr(d, 2); end if;
  if d !~ '^7[0-9]{9}$' then return null; end if;
  return '+964' || d;
end $$;

-- =====================================================================
-- Registration
-- =====================================================================
-- Accounts sign in with phone + password. To work without an SMS provider the
-- app stores them as email accounts named {phone digits}@phone.albab.app with
-- the phone also in the user metadata.
create or replace function user_phone(u auth.users) returns text
language sql stable as $$
  select coalesce(normalize_phone(u.phone), normalize_phone(u.raw_user_meta_data->>'phone'),
                  normalize_phone(split_part(u.email, '@', 1)))
$$;

create or replace function account_phone() returns text
language sql stable security definer set search_path = public, auth as $$
  select user_phone(u) from auth.users u where id = auth.uid()
$$;

-- Accounts now sign up with phone + real email + password (the email is the
-- Supabase login; the phone is in the user metadata). Older accounts use
-- {digits}@phone.albab.app until they add an email.
create or replace function account_email() returns text
language sql stable security definer set search_path = public, auth as $$
  select lower(email) from auth.users where id = auth.uid() and email not like '%@phone.albab.app'
$$;

-- One account per phone number (checked by the app before signing up, and
-- enforced here).
create or replace function phone_registered(p_phone text) returns boolean
language sql stable security definer set search_path = public, auth as $$
  select exists (select 1 from auth.users u where user_phone(u) = normalize_phone(p_phone))
$$;

create or replace function auth_users_unique_phone() returns trigger
language plpgsql security definer set search_path = public, auth as $$
declare ph text := user_phone(new);
begin
  if ph is not null and exists (select 1 from auth.users u where u.id <> new.id and user_phone(u) = ph) then
    raise exception 'رقم الهاتف هذا مسجل في حساب آخر';
  end if;
  return new;
end $$;
drop trigger if exists auth_users_unique_phone on auth.users;
create trigger auth_users_unique_phone before insert on auth.users
  for each row execute function auth_users_unique_phone();

-- Sign in with a phone number: returns the account's login email, but only
-- when the password is right (so it reveals nothing to strangers). Five wrong
-- passwords lock the number for 15 minutes.
create table if not exists login_attempts (
  phone text not null,
  at timestamptz not null default now()
);
create index if not exists login_attempts_idx on login_attempts (phone, at);
alter table login_attempts enable row level security;

create or replace function login_email(p_phone text, p_password text) returns text
language plpgsql security definer set search_path = public, auth, extensions as $$
declare ph text := normalize_phone(p_phone); u auth.users%rowtype;
begin
  if ph is null then perform fail('اكتب رقم هاتف عراقي صحيح'); end if;
  delete from login_attempts where at < now() - interval '1 day';
  if (select count(*) from login_attempts where phone = ph and at > now() - interval '15 minutes') >= 5 then
    perform fail('محاولات خاطئة كثيرة. انتظر 15 دقيقة أو استخدم "نسيت كلمة المرور"');
  end if;
  select * into u from auth.users x where user_phone(x) = ph limit 1;
  if u.id is null or u.encrypted_password is null
     or crypt(coalesce(p_password, ''), u.encrypted_password) <> u.encrypted_password then
    insert into login_attempts (phone) values (ph);
    return null;
  end if;
  delete from login_attempts where phone = ph;
  return u.email;
end $$;

create or replace function register_merchant(p_name text, p_category text, p_address text,
                                             p_lat double precision, p_lng double precision,
                                             p_photo_path text default null)
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); existing text; st text;
begin
  if uid is null then perform fail('يجب تسجيل الدخول'); end if;
  if exists (select 1 from profiles where id = uid and role <> 'merchant') then
    perform fail('هذا الرقم مسجل بنوع حساب آخر');
  end if;
  select status into existing from merchants where id = uid;
  if existing is not null and existing not in ('pending', 'needs_changes') then
    perform fail('الحساب مسجل مسبقاً');
  end if;
  if coalesce(trim(p_name), '') = '' then perform fail('اكتب اسم النشاط'); end if;
  if p_category not in ('restaurant', 'boutique', 'stationery', 'pharmacy', 'market', 'other') then
    perform fail('نوع النشاط غير صحيح');
  end if;
  if p_lat is null or p_lng is null then perform fail('حدد الموقع'); end if;
  if p_photo_path is not null and not storage_path_ok(p_photo_path) then perform fail('الصورة غير صحيحة'); end if;

  insert into profiles (id, role) values (uid, 'merchant') on conflict (id) do nothing;
  select case when auto_approve then 'active' else 'pending' end into st from settings where id = 1;
  insert into merchants (id, name, category, phone, address, lat, lng, photo_path, status, status_note,
                         reviewed, approved_at, email, account_type)
  values (uid, left(trim(p_name), 80), p_category, account_phone(), left(coalesce(p_address, ''), 200),
          p_lat, p_lng, p_photo_path, st, '', false, case when st = 'active' then now() end, account_email(),
          'business')
  on conflict (id) do update set name = excluded.name, category = excluded.category, account_type = 'business',
    address = excluded.address, lat = excluded.lat, lng = excluded.lng, photo_path = excluded.photo_path,
    status = excluded.status, status_note = '', reviewed = false,
    approved_at = coalesce(merchants.approved_at, excluded.approved_at);
  if st = 'active' then
    perform post_system_message(uid, 'أهلاً بك في QWK! تم تفعيل حسابك ويمكنك طلب مندوب الآن. ستراجع الإدارة معلوماتك لاحقاً.');
  end if;
  return st;
end $$;

-- Personal account in the shop app: name only (phone comes from the login).
-- Active at once; it can only ask for couriers for itself. Only while the
-- admin has personal accounts switched on.
create or replace function register_personal(p_name text) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then perform fail('يجب تسجيل الدخول'); end if;
  if not (select personal_enabled from settings where id = 1) then
    perform fail('الحساب الشخصي غير متاح حالياً');
  end if;
  if exists (select 1 from profiles where id = uid and role <> 'merchant') then
    perform fail('هذا الرقم مسجل بنوع حساب آخر');
  end if;
  if exists (select 1 from merchants where id = uid and account_type = 'business') then
    perform fail('هذا الرقم مسجل كحساب تجاري');
  end if;
  if coalesce(trim(p_name), '') = '' then perform fail('اكتب اسمك'); end if;
  insert into profiles (id, role) values (uid, 'merchant') on conflict (id) do nothing;
  -- lat/lng: centre of Najaf; every request has its own pickup point.
  insert into merchants (id, name, category, phone, address, lat, lng, status, status_note,
                         reviewed, approved_at, email, account_type)
  values (uid, left(trim(p_name), 80), 'personal', account_phone(), '', 31.9961, 44.3147, 'active', '',
          false, now(), account_email(), 'personal')
  on conflict (id) do update set name = excluded.name;
  perform post_system_message(uid, 'أهلاً بك في QWK! يمكنك الآن طلب مندوب لنقل أغراضك.');
  return 'active';
end $$;

create or replace function courier_pledge() returns text language sql immutable as $$
  select 'أتعهد بأن صاحب تطبيق QWK غير مسؤول قانونياً وعشائرياً عن أي حادث أتعرض له أثناء العمل، وأتحمل مسؤولية ذلك بالكامل.'::text
$$;

drop function if exists register_courier(text, text, text, text, text, text, boolean);
drop function if exists register_courier(text, text, text, text, text, text, boolean, text);
drop function if exists register_courier(text, text, text, text, text, text, boolean, text, text, text, text[]);
drop function if exists register_courier(text, text, text, text, text, text, boolean, text, text, text, text[], jsonb);
drop function if exists create_order(uuid, text, int, text, text, text);
drop function if exists create_order(uuid, text, int, text, text, text, int);
drop function if exists register_courier(text, text, text, text, text, text, boolean, text, text, text, text[], jsonb, text);
drop function if exists register_courier(text, text, text, text, text, text, boolean, text, text, text, text[], jsonb, text, text, text, text, text, text);
drop function if exists set_courier_vehicle(uuid, text);

-- Card numbers typed in Arabic or English digits, without spaces or dashes.
create or replace function normalize_doc_number(p text) returns text language sql immutable as $$
  select upper(regexp_replace(translate(coalesce(p, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
                              '[^0-9A-Za-z]', '', 'g'))
$$;

-- Sign-up (and re-sending after the admin asked for changes). Automatic
-- checks: every photo present, card numbers well formed and not used by
-- another courier, and the same photo not already used in another account.
-- When they pass and auto_approve is on, the account is active at once and
-- the admin reviews it later.
create or replace function register_courier(p_name text, p_national_id_front_path text,
                                            p_national_id_back_path text, p_residence_card_path text,
                                            p_selfie_path text, p_signature_path text,
                                            p_pledge_accepted boolean,
                                            p_referrer_phone text default null,
                                            p_national_id_number text default null,
                                            p_residence_card_number text default null,
                                            p_doc_hashes text[] default '{}',
                                            p_doc_check jsonb default '{}',
                                            p_residence_card_back_path text default null,
                                            p_vehicle_type text default 'bike',
                                            p_vehicle_plate text default null,
                                            p_driving_licence_path text default null,
                                            p_vehicle_registration_path text default null,
                                            p_vehicle_photo_path text default null,
                                            p_vehicle_capacity text default null)
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); existing text; ref couriers%rowtype; st text;
  vt text := coalesce(nullif(trim(p_vehicle_type), ''), 'bike');
  plate text := nullif(left(trim(coalesce(p_vehicle_plate, '')), 30), '');
  -- The smart check passed: live selfie, real card photos, and the national
  -- number read from the card matches the typed one. Otherwise the account
  -- waits for the admin even when auto approval is on.
  checked boolean := coalesce((p_doc_check->>'liveness')::boolean, false)
    and coalesce((p_doc_check->>'cards_ok')::boolean, false)
    and coalesce((p_doc_check->>'nid_matches')::boolean, false);
  nid text := normalize_doc_number(p_national_id_number);
  rid text := normalize_doc_number(p_residence_card_number);
  hashes text[] := array(select distinct h from unnest(coalesce(p_doc_hashes, '{}')) h
                         where h ~ '^[0-9a-f]{64}$');
begin
  if uid is null then perform fail('يجب تسجيل الدخول'); end if;
  if exists (select 1 from profiles where id = uid and role <> 'courier') then
    perform fail('هذا الرقم مسجل بنوع حساب آخر');
  end if;
  select status into existing from couriers where id = uid;
  if existing is not null and existing not in ('pending', 'needs_changes') then
    perform fail('الحساب مسجل مسبقاً');
  end if;
  if p_pledge_accepted is not true then perform fail('يجب الموافقة على التعهد'); end if;
  if coalesce(trim(p_name), '') = '' then perform fail('اكتب الاسم'); end if;
  if nid !~ '^[0-9]{12}$' then perform fail('رقم البطاقة الوطنية يجب أن يكون 12 رقماً'); end if;
  if length(rid) < 4 or length(rid) > 20 then perform fail('اكتب رقم بطاقة السكن بشكل صحيح'); end if;
  if not (storage_path_ok(p_national_id_front_path) and storage_path_ok(p_national_id_back_path)
          and storage_path_ok(p_residence_card_path) and storage_path_ok(p_residence_card_back_path)
          and storage_path_ok(p_selfie_path) and storage_path_ok(p_signature_path)) then
    perform fail('أكمل كل الصور والتوقيع');
  end if;
  -- A bike needs nothing more; a car, stuta or Kia needs its papers and
  -- plate number. Stuta and Kia only while the admin has them switched on.
  if not exists (select 1 from vehicle_types where code = vt and active) then
    perform fail('اختر نوع العجلة');
  end if;
  if vt <> 'bike' then
    if not (storage_path_ok(p_driving_licence_path) and storage_path_ok(p_vehicle_registration_path)
            and storage_path_ok(p_vehicle_photo_path)) then
      perform fail('صوّر إجازة السوق والسنوية وصورة العجلة');
    end if;
    if plate is null then perform fail('اكتب رقم لوحة العجلة'); end if;
  end if;
  if cardinality(coalesce(p_doc_hashes, '{}')) > cardinality(hashes) then
    perform fail('صورت نفس الصورة أكثر من مرة. صوّر كل وجه من البطاقات على حدة');
  end if;
  if exists (select 1 from couriers where national_id_number = nid and id <> uid) then
    perform fail('رقم البطاقة الوطنية هذا مستخدم في حساب مندوب آخر');
  end if;
  if exists (select 1 from couriers where residence_card_number = rid and id <> uid) then
    perform fail('رقم بطاقة السكن هذا مستخدم في حساب مندوب آخر');
  end if;
  if exists (select 1 from couriers where doc_hashes && hashes and id <> uid) then
    perform fail('صورة المستمسك هذه مستخدمة في حساب مندوب آخر');
  end if;
  if coalesce(trim(p_referrer_phone), '') <> '' then
    select * into ref from couriers where phone = normalize_phone(p_referrer_phone);
    if ref.id is null then perform fail('رقم صديقك الذي دعاك غير مسجل كمندوب'); end if;
    if ref.id = uid then perform fail('لا يمكنك دعوة نفسك'); end if;
  end if;

  select case when auto_approve and checked then 'active' else 'pending' end into st from settings where id = 1;
  insert into profiles (id, role) values (uid, 'courier') on conflict (id) do nothing;
  insert into couriers (id, name, phone, national_id_front_path, national_id_back_path,
                        residence_card_path, residence_card_back_path, selfie_path, signature_path, pledge_text,
                        referred_by, referrer_name, referrer_phone,
                        national_id_number, residence_card_number, doc_hashes,
                        status, status_note, reviewed, approved_at, email, doc_check,
                        vehicle_type, vehicle_plate, driving_licence_path, vehicle_registration_path,
                        vehicle_photo_path, vehicle_capacity)
  values (uid, left(trim(p_name), 80), account_phone(), p_national_id_front_path, p_national_id_back_path,
          p_residence_card_path, p_residence_card_back_path, p_selfie_path, p_signature_path,
          'أنا ' || left(trim(p_name), 80) || ' ' || courier_pledge(),
          ref.id, ref.name, ref.phone, nid, rid, hashes,
          st, '', false, case when st = 'active' then now() end, account_email(),
          coalesce(p_doc_check, '{}'),
          vt, case when vt <> 'bike' then plate end,
          case when vt <> 'bike' then p_driving_licence_path end,
          case when vt <> 'bike' then p_vehicle_registration_path end,
          case when vt <> 'bike' then p_vehicle_photo_path end,
          case when vt = 'kia' then nullif(left(trim(coalesce(p_vehicle_capacity, '')), 30), '') end)
  on conflict (id) do update set name = excluded.name, doc_check = excluded.doc_check,
    vehicle_type = excluded.vehicle_type, vehicle_plate = excluded.vehicle_plate,
    driving_licence_path = excluded.driving_licence_path,
    vehicle_registration_path = excluded.vehicle_registration_path,
    vehicle_photo_path = excluded.vehicle_photo_path, vehicle_capacity = excluded.vehicle_capacity,
    national_id_front_path = excluded.national_id_front_path,
    national_id_back_path = excluded.national_id_back_path,
    residence_card_path = excluded.residence_card_path,
    residence_card_back_path = excluded.residence_card_back_path, selfie_path = excluded.selfie_path,
    signature_path = excluded.signature_path, pledge_text = excluded.pledge_text, pledge_signed_at = now(),
    national_id_number = excluded.national_id_number,
    residence_card_number = excluded.residence_card_number, doc_hashes = excluded.doc_hashes,
    status = excluded.status, status_note = '', reviewed = false,
    approved_at = coalesce(couriers.approved_at, excluded.approved_at),
    referred_by = coalesce(couriers.referred_by, excluded.referred_by),
    referrer_name = coalesce(couriers.referrer_name, excluded.referrer_name),
    referrer_phone = coalesce(couriers.referrer_phone, excluded.referrer_phone);
  if st = 'active' then
    perform post_system_message(uid, 'أهلاً بك في QWK! تم تفعيل حسابك. اشحن محفظتك لتبدأ باستلام الطلبات. ستراجع الإدارة معلوماتك لاحقاً.');
  end if;
  return st;
end $$;

-- Friends this courier invited (names and status only).
create or replace function my_invites() returns table (name text, status text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select c.name, c.status, c.created_at from couriers c
  where c.referred_by = auth.uid() order by c.created_at desc
$$;

-- =====================================================================
-- Dispatch, honeycomb style: the area around the shop is a hexagon
-- (settings.dispatch_hex_km, centre to corner) tiled with small hexagon
-- cells (0.9 km). The order is offered first to free couriers in the shop's
-- own cell, then ring by ring outwards, so the nearest courier who accepts
-- gets it. Empty rings are skipped at once; when every ring has been tried
-- the search starts again from the centre for couriers who came online,
-- until dispatch_search_sec runs out. A timer (platform.sql) calls
-- dispatch_tick() every 2 seconds.
-- =====================================================================
create or replace function hex_offset_km(lat0 double precision, lng0 double precision,
                                         lat double precision, lng double precision,
                                         out x double precision, out y double precision)
language sql immutable as $$
  select (lng - lng0) * 111.32 * cos(radians(lat0)), (lat - lat0) * 110.57
$$;

-- Inside the flat-topped hexagon of circumradius r_km around the shop.
create or replace function in_dispatch_hex(x double precision, y double precision, r_km numeric)
returns boolean language sql immutable as $$
  select abs(y) <= r_km * sqrt(3) / 2 and sqrt(3) * abs(x) + abs(y) <= sqrt(3) * r_km
$$;

-- Ring of the honeycomb cell (size cell_km) holding the point: 0 = the
-- shop's own cell, 1 = the six around it, and so on (axial hex distance).
create or replace function hex_ring(x double precision, y double precision, cell_km double precision default 0.9)
returns int language plpgsql immutable as $$
declare q double precision := (2.0 / 3 * x) / cell_km;
        r double precision := (-x / 3 + sqrt(3) / 3 * y) / cell_km;
        cx double precision := q; cz double precision := r; cy double precision := -q - r;
        rx double precision := round(cx); ry double precision := round(cy); rz double precision := round(cz);
begin
  if abs(rx - cx) > abs(ry - cy) and abs(rx - cx) > abs(rz - cz) then rx := -ry - rz;
  elsif abs(ry - cy) > abs(rz - cz) then ry := -rx - rz;
  else rz := -rx - ry;
  end if;
  return greatest(abs(rx), abs(ry), abs(rz))::int;
end $$;

create or replace function run_dispatch_round(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  s settings%rowtype;
  o orders%rowtype;
  r int;
  max_ring int;
  hex_km numeric;
  offered uuid[];
begin
  select * into s from settings where id = 1;
  select * into o from orders where id = p_order for update;
  if not found or o.status <> 'searching' then return; end if;

  update offers set status = 'expired' where order_id = p_order and status = 'pending';

  if now() > o.search_started_at + make_interval(secs => s.dispatch_search_sec) then
    update orders set status = 'no_courier', round_expires_at = null, updated_at = now() where id = p_order;
    return;
  end if;

  -- Rings needed to cover the hexagon's corners.
  -- Personal requests for a car, stuta or Kia search farther (fewer of them).
  hex_km := case when o.order_kind = 'personal'
                 then coalesce((select dispatch_km from vehicle_types where code = o.vehicle_type), s.dispatch_hex_km)
                 else s.dispatch_hex_km end;
  max_ring := ceil(hex_km / 0.9 / 1.5)::int + 1;
  r := o.dispatch_round + 1;
  while r <= max_ring loop
    with chosen as (
      select c.id, distance_km(c.lat, c.lng, o.merchant_lat, o.merchant_lng) as km
      from couriers c, hex_offset_km(o.merchant_lat, o.merchant_lng, c.lat, c.lng) h
      where c.status = 'active' and c.online and c.active_order_id is null
        and c.vehicle_type = o.vehicle_type
        and c.balance >= vehicle_commission(c.vehicle_type) * o.order_count
        and c.last_seen_at > now() - interval '3 minutes'
        and c.lat is not null
        and not (c.id = any (o.offered_to))
        and in_dispatch_hex(h.x, h.y, hex_km)
        and hex_ring(h.x, h.y) = r
    ), ins as (
      insert into offers (order_id, courier_id, expires_at, distance_to_merchant_km, merchant_name,
                          merchant_lat, merchant_lng, zone_name, items_price, delivery_fee,
                          vehicle_type, order_count, order_kind, service, pickup_name)
      select o.id, chosen.id, now() + make_interval(secs => s.offer_timeout_sec),
             round(chosen.km::numeric, 1), o.merchant_name, o.merchant_lat, o.merchant_lng,
             o.zone_name, o.items_price, o.delivery_fee, o.vehicle_type, o.order_count,
             o.order_kind, o.service, o.pickup_name
      from chosen
      on conflict (order_id, courier_id) do nothing
      returning courier_id
    )
    select coalesce(array_agg(courier_id), '{}') into offered from ins;
    if cardinality(offered) > 0 then
      -- +1s so a courier pressing "accept" at the last moment is not cut off.
      update orders set dispatch_round = r,
        round_expires_at = now() + make_interval(secs => s.offer_timeout_sec + 1),
        offered_to = o.offered_to || offered, updated_at = now()
      where id = p_order;
      return;
    end if;
    r := r + 1;
  end loop;

  -- Nobody free in the hexagon right now: look again from the centre in a
  -- few seconds, for couriers who come online or finish an order.
  update orders set dispatch_round = -1, round_expires_at = now() + interval '3 seconds', updated_at = now()
  where id = p_order;
end $$;

create or replace function dispatch_tick() returns int
language plpgsql security definer set search_path = public as $$
declare oid uuid; n int := 0;
begin
  -- Offers whose 10 seconds ran out disappear from the courier's screen.
  update offers set status = 'expired' where status = 'pending' and expires_at < now() - interval '1 second';
  for oid in select id from orders where status = 'searching' and round_expires_at <= now() loop
    perform run_dispatch_round(oid);
    n := n + 1;
  end loop;
  return n;
end $$;

-- p_total_price (preferred): what the customer pays in total, delivery fee
-- included; the courier pays the shop that total minus the fee.
-- p_items_price (older apps): the shop's price without the fee.
-- p_vehicle_type: bike or car; a car costs settings.car_extra_fee more.
-- p_order_count > 1: several orders in one trip. There is no area or
-- customer phone then: the courier saves each customer's place on arrival
-- (deliver_stop) and p_items_price is what he pays the shop for all of them.
create or replace function create_order(p_zone_id uuid, p_customer_phone text, p_items_price int,
                                        p_customer_address text default '', p_notes text default '',
                                        p_receipt_photo_path text default null,
                                        p_total_price int default null,
                                        p_vehicle_type text default 'bike',
                                        p_order_count int default 1)
returns uuid language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('merchant'); m merchants%rowtype; z zones%rowtype;
        km double precision; fee int; phone text; new_id uuid; items int := p_items_price;
        vt text := coalesce(nullif(trim(p_vehicle_type), ''), 'bike'); cnt int := coalesce(p_order_count, 1);
begin
  select * into m from merchants where id = uid;
  if m.status is distinct from 'active' then perform fail('الحساب غير مفعّل من الإدارة'); end if;
  if m.account_type = 'personal' then perform fail('الحساب الشخصي يطلب مندوباً من شاشة "اطلب مندوب"'); end if;
  if vt not in ('bike', 'car') then perform fail('اختر دراجة أو سيارة'); end if;
  if cnt < 1 or cnt > 10 then perform fail('عدد الطلبات من 1 إلى 10'); end if;
  if p_receipt_photo_path is not null and not storage_path_ok(p_receipt_photo_path) then
    perform fail('صورة الوصل غير صحيحة');
  end if;

  if cnt > 1 then
    if items is null or items < 0 then perform fail('اكتب المبلغ الذي يدفعه لك المندوب'); end if;
    insert into orders (merchant_id, merchant_name, merchant_phone, merchant_lat, merchant_lng,
                        customer_phone, customer_address, zone_id, zone_name, zone_lat, zone_lng,
                        distance_km, items_price, delivery_fee, receipt_photo_path, notes,
                        vehicle_type, order_count)
    values (uid, m.name, m.phone, m.lat, m.lng, '', left(coalesce(p_customer_address, ''), 300),
            null, cnt || ' طلبات', m.lat, m.lng, 0, items, 0,
            p_receipt_photo_path, left(coalesce(p_notes, ''), 500), vt, cnt)
    returning id into new_id;
    perform run_dispatch_round(new_id);
    return new_id;
  end if;

  select * into z from zones where id = p_zone_id and active;
  if not found then perform fail('المنطقة غير موجودة'); end if;
  km := distance_km(m.lat, m.lng, z.lat, z.lng);
  fee := order_fee(km, vt);
  if fee is null then perform fail('المنطقة خارج نطاق التوصيل'); end if;
  phone := normalize_phone(p_customer_phone);
  if phone is null then perform fail('رقم الزبون غير صحيح'); end if;
  if p_total_price is not null then
    if p_total_price <= fee then
      perform fail('السعر الكامل يجب أن يكون أكبر من أجرة التوصيل (' || fee || ' دينار)');
    end if;
    items := p_total_price - fee;
  end if;
  if items is null or items < 0 then perform fail('سعر الطلب غير صحيح'); end if;

  insert into orders (merchant_id, merchant_name, merchant_phone, merchant_lat, merchant_lng,
                      customer_phone, customer_address, zone_id, zone_name, zone_lat, zone_lng,
                      distance_km, items_price, delivery_fee, receipt_photo_path, notes, vehicle_type)
  values (uid, m.name, m.phone, m.lat, m.lng, phone, left(coalesce(p_customer_address, ''), 300),
          z.id, z.name, z.lat, z.lng, round(km::numeric, 1), items, fee,
          p_receipt_photo_path, left(coalesce(p_notes, ''), 500), vt)
  returning id into new_id;
  perform run_dispatch_round(new_id);
  return new_id;
end $$;

-- Personal request ("اطلب مندوب"): from a pickup area (or an exact point)
-- to a drop-off area, with the chosen vehicle. The price comes from the
-- vehicle's bands; the customer pays it to the courier in cash at loading.
-- p_service = passengers only once the admin enables passenger trips.
create or replace function create_personal_order(p_pickup_zone uuid, p_dropoff_zone uuid, p_vehicle text,
                                                 p_pickup_address text default '',
                                                 p_dropoff_address text default '',
                                                 p_receiver_phone text default null,
                                                 p_notes text default '',
                                                 p_pickup_lat double precision default null,
                                                 p_pickup_lng double precision default null,
                                                 p_service text default 'goods',
                                                 p_passengers int default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('merchant'); m merchants%rowtype; pz zones%rowtype; dz zones%rowtype;
        v vehicle_types%rowtype; plat double precision; plng double precision; km double precision;
        fee int; phone text; new_id uuid; svc text := coalesce(p_service, 'goods');
begin
  select * into m from merchants where id = uid;
  if m.status is distinct from 'active' then perform fail('الحساب غير مفعّل'); end if;
  if m.account_type <> 'personal' then perform fail('هذه الشاشة للحسابات الشخصية'); end if;
  if not (select personal_enabled from settings where id = 1) then
    perform fail('طلب المندوب الشخصي متوقف حالياً');
  end if;
  select * into v from vehicle_types where code = p_vehicle and active;
  if not found then perform fail('اختر نوع العجلة'); end if;
  if svc not in ('goods', 'passengers') then perform fail('نوع الخدمة غير صحيح'); end if;
  if svc = 'passengers' then
    if not (select passengers_enabled from settings where id = 1) then perform fail('نقل الركاب غير متاح حالياً'); end if;
    if not v.carries_passengers then perform fail('هذه العجلة لا تنقل ركاباً'); end if;
    if coalesce(p_passengers, 0) < 1 or p_passengers > 6 then perform fail('اكتب عدد الركاب'); end if;
  elsif not v.carries_goods then perform fail('هذه العجلة لا تنقل أغراضاً');
  end if;
  select * into pz from zones where id = p_pickup_zone and active;
  if not found then perform fail('اختر منطقة الاستلام'); end if;
  select * into dz from zones where id = p_dropoff_zone and active;
  if not found then perform fail('اختر منطقة التوصيل'); end if;
  plat := coalesce(p_pickup_lat, pz.lat); plng := coalesce(p_pickup_lng, pz.lng);
  if distance_km(plat, plng, pz.lat, pz.lng) > 15 then perform fail('موقع الاستلام بعيد عن المنطقة المختارة'); end if;
  km := distance_km(plat, plng, dz.lat, dz.lng);
  fee := vehicle_fee(v.code, km);
  if fee is null then perform fail('المسافة أبعد من نطاق ' || v.name); end if;
  phone := coalesce(normalize_phone(p_receiver_phone), m.phone);
  if coalesce(trim(p_receiver_phone), '') <> '' and normalize_phone(p_receiver_phone) is null then
    perform fail('رقم المستلم غير صحيح');
  end if;

  insert into orders (merchant_id, merchant_name, merchant_phone, merchant_lat, merchant_lng,
                      customer_phone, customer_address, zone_id, zone_name, zone_lat, zone_lng,
                      distance_km, items_price, delivery_fee, notes,
                      order_kind, vehicle_type, service, passengers, pickup_name, pickup_address)
  values (uid, m.name, m.phone, plat, plng, phone, left(coalesce(p_dropoff_address, ''), 300),
          dz.id, dz.name, dz.lat, dz.lng, round(km::numeric, 1), 0, fee, left(coalesce(p_notes, ''), 500),
          'personal', v.code, svc, case when svc = 'passengers' then p_passengers end,
          pz.name, left(coalesce(p_pickup_address, ''), 300))
  returning id into new_id;
  perform run_dispatch_round(new_id);
  return new_id;
end $$;

create or replace function retry_dispatch(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('merchant');
begin
  update orders set status = 'searching', dispatch_attempt = dispatch_attempt + 1, dispatch_round = -1, search_started_at = now(),
    offered_to = '{}', updated_at = now()
  where id = p_order and merchant_id = uid and status = 'no_courier';
  if not found then perform fail('لا يمكن إعادة الطلب الآن'); end if;
  delete from offers where order_id = p_order and status in ('expired', 'rejected');
  perform run_dispatch_round(p_order);
end $$;

-- First courier to accept gets the order; the offer vanishes for the others.
create or replace function accept_offer(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); s settings%rowtype; c couriers%rowtype;
        o orders%rowtype; f offers%rowtype;
begin
  select * into s from settings where id = 1;
  select * into o from orders where id = p_order for update;
  select * into c from couriers where id = uid for update;
  select * into f from offers where order_id = p_order and courier_id = uid;
  if o.id is null or f.id is null then perform fail('الطلب غير موجود'); end if;
  if o.status <> 'searching' then perform fail('أخذ مندوب آخر هذا الطلب'); end if;
  if f.status <> 'pending' or f.expires_at + interval '1 second' < now() then perform fail('انتهى وقت العرض'); end if;
  if c.status <> 'active' then perform fail('الحساب غير مفعّل من الإدارة'); end if;
  if c.active_order_id is not null then perform fail('لديك طلب قيد التوصيل'); end if;
  if c.balance < vehicle_commission(c.vehicle_type) * o.order_count then
    perform fail(case when o.order_count > 1
                      then 'رصيدك لا يكفي عمولة ' || o.order_count || ' طلبات، اشحن محفظتك'
                      else 'رصيدك غير كافٍ، اشحن محفظتك' end);
  end if;

  update orders set status = 'accepted', courier_id = uid, courier_name = c.name, courier_phone = c.phone,
    accepted_at = now(), round_expires_at = null, updated_at = now() where id = p_order;
  update offers set status = 'accepted' where id = f.id;
  update offers set status = 'taken' where order_id = p_order and status = 'pending';
  update couriers set active_order_id = p_order where id = uid;
end $$;

create or replace function reject_offer(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier');
begin
  update offers set status = 'rejected' where order_id = p_order and courier_id = uid and status = 'pending';
end $$;

-- Courier collected the order and paid the merchant in cash.
create or replace function mark_picked_up(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier');
begin
  update orders set status = 'picked_up', picked_up_at = now(), updated_at = now()
  where id = p_order and courier_id = uid and status = 'accepted';
  if not found then perform fail('لا يمكن تنفيذ هذه الخطوة الآن'); end if;
end $$;

-- Delivered: the commission is deducted from the wallet now. Returns the new balance.
create or replace function mark_delivered(p_order uuid) returns int
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); s settings%rowtype; bal int; cm int;
begin
  select * into s from settings where id = 1;
  if exists (select 1 from orders where id = p_order and order_count > 1) then
    perform fail('سلّم الطلبات واحداً واحداً من زر "سلّمت طلب زبون"');
  end if;
  cm := vehicle_commission((select vehicle_type from couriers where id = uid));
  update orders set status = 'delivered', commission = cm, delivered_at = now(), updated_at = now()
  where id = p_order and courier_id = uid and status = 'picked_up';
  if not found then perform fail('لا يمكن تنفيذ هذه الخطوة الآن'); end if;

  update couriers set balance = balance - cm, active_order_id = null
  where id = uid returning balance into bal;
  insert into wallet_transactions (courier_id, type, amount, balance_after, order_id)
  values (uid, 'commission', -cm, bal, p_order);
  if bal < cm then update couriers set online = false where id = uid; end if;
  return bal;
end $$;

-- Customer refused: the courier brings it back. No commission.
create or replace function mark_refused(p_order uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier');
begin
  if coalesce(trim(p_reason), '') = '' then perform fail('اكتب سبب الرفض'); end if;
  update orders set status = 'refused', refusal_reason = left(trim(p_reason), 300), refused_at = now(), updated_at = now()
  where id = p_order and courier_id = uid and status = 'picked_up' and order_count = 1 and order_kind = 'shop';
  if not found then perform fail('لا يمكن تنفيذ هذه الخطوة الآن'); end if;
end $$;

-- Merchant (or admin) confirms the refused order is back and the courier got
-- their cash back. This frees the courier for new orders.
create or replace function confirm_return(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if auth.uid() is null then perform fail('يجب تسجيل الدخول'); end if;
  -- In a trip of several orders, the delivered ones stay delivered.
  update orders set
    status = case when exists (select 1 from jsonb_array_elements(stops) e where e->>'status' = 'delivered')
                  then 'delivered' else 'returned' end,
    stops = (select coalesce(jsonb_agg(case when e->>'status' = 'refused'
                                            then e || '{"status": "returned"}' else e end order by i), '[]')
             from jsonb_array_elements(stops) with ordinality t(e, i)),
    returned_at = now(), updated_at = now()
  where id = p_order and status = 'refused' and (merchant_id = auth.uid() or is_admin())
  returning courier_id into cid;
  if not found then perform fail('لا يمكن تنفيذ هذه الخطوة الآن'); end if;
  update couriers set active_order_id = null where id = cid and active_order_id = p_order;
end $$;

-- ---- Several orders in one trip ----
-- The courier is at a customer: save where (his GPS position, or an area he
-- picks) and whether the customer took the order. When every order of the
-- trip is handled, the trip ends; refused orders go back to the shop first.
create or replace function finish_trip(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o orders%rowtype; s settings%rowtype; refused int; delivered int; bal int;
begin
  select * into s from settings where id = 1;
  select * into o from orders where id = p_order for update;
  if o.status <> 'picked_up' or jsonb_array_length(o.stops) < o.order_count then return; end if;
  select count(*) filter (where e->>'status' = 'refused'), count(*) filter (where e->>'status' = 'delivered')
  into refused, delivered from jsonb_array_elements(o.stops) e;
  if refused = 0 then
    update orders set status = 'delivered', delivered_at = now(), updated_at = now() where id = p_order;
    update couriers set active_order_id = null where id = o.courier_id and active_order_id = p_order
    returning balance into bal;
    if bal < s.commission_per_order then update couriers set online = false where id = o.courier_id; end if;
  else
    update orders set status = 'refused', refused_at = now(), updated_at = now(),
      delivered_at = case when delivered > 0 then now() end,
      refusal_reason = left(refused || ' من ' || o.order_count || ' رفضها الزبائن: '
        || (select string_agg(e->>'reason', '، ' order by (e->>'n')::int)
            from jsonb_array_elements(o.stops) e where e->>'status' = 'refused'), 300)
    where id = p_order;
  end if;
end $$;

create or replace function trip_stop_check(p_order uuid, uid uuid) returns orders
language plpgsql security definer set search_path = public as $$
declare o orders%rowtype;
begin
  select * into o from orders where id = p_order and courier_id = uid for update;
  if o.id is null or o.status <> 'picked_up' or o.order_count < 2 then
    perform fail('لا يمكن تنفيذ هذه الخطوة الآن');
  end if;
  if jsonb_array_length(o.stops) >= o.order_count then perform fail('سلّمت كل طلبات هذه الرحلة'); end if;
  return o;
end $$;

-- Delivered to one customer of the trip. Place = p_zone_id when given,
-- otherwise the courier's position. The commission is deducted now.
-- Returns the new balance.
create or replace function deliver_stop(p_order uuid, p_lat double precision default null,
                                        p_lng double precision default null, p_zone_id uuid default null,
                                        p_customer_phone text default null)
returns int language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); s settings%rowtype; o orders%rowtype; z zones%rowtype;
        plat double precision := p_lat; plng double precision := p_lng; zname text; km double precision;
        fee int; phone text; n int; bal int;
begin
  select * into s from settings where id = 1;
  o := trip_stop_check(p_order, uid);
  if p_zone_id is not null then
    select * into z from zones where id = p_zone_id and active;
    if not found then perform fail('المنطقة غير موجودة'); end if;
    plat := z.lat; plng := z.lng; zname := z.name;
  elsif plat is null or plng is null then
    perform fail('حدد موقع الزبون أو اختر منطقته');
  else
    select name into zname from zones where active order by distance_km(lat, lng, plat, plng) limit 1;
  end if;
  km := distance_km(o.merchant_lat, o.merchant_lng, plat, plng);
  fee := order_fee(km, o.vehicle_type);
  if fee is null then perform fail('موقع الزبون خارج نطاق التوصيل، اختر منطقته من القائمة'); end if;
  if coalesce(trim(p_customer_phone), '') <> '' then
    phone := normalize_phone(p_customer_phone);
    if phone is null then perform fail('رقم الزبون غير صحيح'); end if;
  end if;
  n := jsonb_array_length(o.stops) + 1;

  update orders set
    stops = stops || jsonb_build_array(jsonb_build_object(
      'n', n, 'status', 'delivered', 'lat', plat, 'lng', plng, 'zone_name', coalesce(zname, ''),
      'km', round(km::numeric, 1), 'fee', fee, 'commission', s.commission_per_order,
      'phone', phone, 'at', now())),
    delivery_fee = delivery_fee + fee, commission = coalesce(commission, 0) + s.commission_per_order,
    updated_at = now()
  where id = p_order;
  update couriers set balance = balance - s.commission_per_order where id = uid returning balance into bal;
  insert into wallet_transactions (courier_id, type, amount, balance_after, order_id, note)
  values (uid, 'commission', -s.commission_per_order, bal, p_order, 'طلب ' || n || ' من ' || o.order_count);
  perform finish_trip(p_order);
  return bal;
end $$;

-- One customer of the trip refused: no commission; the order goes back to
-- the shop with the others' refusals when the trip is over.
create or replace function refuse_stop(p_order uuid, p_reason text, p_lat double precision default null,
                                       p_lng double precision default null)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); o orders%rowtype; n int;
begin
  if coalesce(trim(p_reason), '') = '' then perform fail('اكتب سبب الرفض'); end if;
  o := trip_stop_check(p_order, uid);
  n := jsonb_array_length(o.stops) + 1;
  update orders set
    stops = stops || jsonb_build_array(jsonb_build_object(
      'n', n, 'status', 'refused', 'lat', p_lat, 'lng', p_lng, 'reason', left(trim(p_reason), 200),
      'fee', 0, 'commission', 0, 'at', now())),
    updated_at = now()
  where id = p_order;
  perform finish_trip(p_order);
end $$;

-- Merchant or admin cancels before pickup.
create or replace function cancel_order(p_order uuid) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if auth.uid() is null then perform fail('يجب تسجيل الدخول'); end if;
  update orders set status = 'cancelled', cancelled_by = case when is_admin() then 'admin' else 'merchant' end,
    round_expires_at = null, updated_at = now()
  where id = p_order and status in ('searching', 'no_courier', 'accepted')
    and (merchant_id = auth.uid() or is_admin())
  returning courier_id into cid;
  if not found then perform fail('لا يمكن إلغاء الطلب بعد استلامه'); end if;
  update offers set status = 'cancelled' where order_id = p_order and status = 'pending';
  if cid is not null then update couriers set active_order_id = null where id = cid and active_order_id = p_order; end if;
end $$;

-- =====================================================================
-- Courier presence and working hours
-- =====================================================================
-- Called when going online/offline and every 60 s while online.
create or replace function courier_heartbeat(p_online boolean, p_lat double precision default null,
                                             p_lng double precision default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); s settings%rowtype; c couriers%rowtype;
        credit int := 0; today date := baghdad_day(now()); secs int;
begin
  select * into s from settings where id = 1;
  select * into c from couriers where id = uid for update;
  if c.status <> 'active' then perform fail('الحساب غير مفعّل من الإدارة'); end if;
  if p_online and c.balance < vehicle_commission(c.vehicle_type) and c.active_order_id is null then
    update couriers set online = false where id = uid;
    perform fail('رصيدك نفد، اشحن محفظتك لتعمل');
  end if;
  -- Gaps longer than 2 minutes (app closed, no network) count as 2 minutes.
  if c.online and c.last_seen_at is not null then
    credit := least(greatest(extract(epoch from now() - c.last_seen_at)::int, 0), 120);
  end if;
  insert into activity_days (courier_id, day, online_seconds) values (uid, today, credit)
  on conflict (courier_id, day) do update set online_seconds = activity_days.online_seconds + credit
  returning online_seconds into secs;
  update couriers set online = p_online, last_seen_at = now(),
    lat = coalesce(p_lat, lat), lng = coalesce(p_lng, lng)
  where id = uid;
  return jsonb_build_object('online', p_online, 'today_seconds', secs,
                            'required_seconds', s.min_daily_online_hours * 3600);
end $$;

-- Nightly (00:10 Baghdad): a courier online less than the minimum yesterday
-- gets a warning; warnings reset each Saturday. From the configured number
-- of warnings in a week, each warning also deducts a fine from the wallet.
-- Featured badge for the most active accounts over the last 30 days:
-- couriers with enough delivered orders and no fine, shops with enough
-- delivered orders. Returns how many accounts have the badge.
create or replace function refresh_badges() returns int
language plpgsql security definer set search_path = public as $$
declare s settings%rowtype; n int;
begin
  select * into s from settings where id = 1;
  update couriers c set featured = c.status = 'active'
    and (select count(*) from orders o where o.courier_id = c.id and o.status = 'delivered'
         and o.delivered_at > now() - interval '30 days') >= s.badge_courier_orders
    and not exists (select 1 from wallet_transactions w where w.courier_id = c.id and w.type = 'fine'
                    and w.created_at > now() - interval '30 days')
  where true;  -- Supabase refuses an UPDATE without WHERE
  update merchants m set featured = m.status = 'active'
    and (select count(*) from orders o where o.merchant_id = m.id and o.status = 'delivered'
         and o.delivered_at > now() - interval '30 days') >= s.badge_merchant_orders
  where true;
  select (select count(*) from couriers where featured) + (select count(*) from merchants where featured) into n;
  return n;
end $$;

-- The courier sends a new live photo; the admin approves or refuses it.
create or replace function request_photo_change(p_path text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier');
begin
  if not storage_path_ok(p_path) then perform fail('الصورة غير صحيحة'); end if;
  update couriers set pending_photo_path = p_path, pending_photo_at = now() where id = uid;
end $$;

create or replace function review_photo_change(p_courier uuid, p_approve boolean) returns void
language plpgsql security definer set search_path = public as $$
declare c couriers%rowtype;
begin
  perform require_role('admin');
  select * into c from couriers where id = p_courier for update;
  if c.pending_photo_path is null then perform fail('لا توجد صورة جديدة'); end if;
  if p_approve then
    update couriers set photo_path = c.pending_photo_path, pending_photo_path = null, pending_photo_at = null
    where id = p_courier;
    perform post_system_message(p_courier, 'تمت الموافقة على صورتك الجديدة.');
  else
    update couriers set pending_photo_path = null, pending_photo_at = null where id = p_courier;
    perform post_system_message(p_courier, 'لم توافق الإدارة على الصورة الجديدة. التقط صورة أوضح لوجهك وأرسلها مرة أخرى.');
  end if;
end $$;

create or replace function daily_activity_review(p_day date default null) returns int
language plpgsql security definer set search_path = public as $$
declare s settings%rowtype; d date := coalesce(p_day, baghdad_day(now()) - 1); wk date := week_start(d);
        c couriers%rowtype; secs int; cnt int; bal int; n int := 0;
begin
  select * into s from settings where id = 1;
  for c in select * from couriers where status = 'active'
             and (approved_at is null or baghdad_day(approved_at) < d) for update loop
    insert into activity_days (courier_id, day) values (c.id, d) on conflict do nothing;
    if (select reviewed from activity_days where courier_id = c.id and day = d) then continue; end if;
    select online_seconds into secs from activity_days where courier_id = c.id and day = d;
    if secs >= s.min_daily_online_hours * 3600 then
      update activity_days set reviewed = true where courier_id = c.id and day = d;
      continue;
    end if;
    cnt := case when c.warnings_week = wk then c.warnings_count else 0 end + 1;
    update couriers set warnings_week = wk, warnings_count = cnt where id = c.id;
    if cnt >= s.warnings_before_fine then
      update couriers set balance = balance - s.fine_amount where id = c.id returning balance into bal;
      insert into wallet_transactions (courier_id, type, amount, balance_after, note)
      values (c.id, 'fine', -s.fine_amount, bal, 'غرامة قلة ساعات العمل (' || d || ')');
      if bal < vehicle_commission(c.vehicle_type) then update couriers set online = false where id = c.id; end if;
    end if;
    update activity_days set reviewed = true, warned = true, fined = (cnt >= s.warnings_before_fine)
    where courier_id = c.id and day = d;
    n := n + 1;
  end loop;
  -- Route trails are kept for 7 days.
  delete from courier_locations where at < now() - interval '7 days';
  perform refresh_badges();
  return n;
end $$;

-- =====================================================================
-- Admin
-- =====================================================================
-- First approval of an invited courier: the inviter earns points, and each
-- full threshold of points becomes wallet balance. Runs once per invitee.
create or replace function reward_referrer(p_courier uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s settings%rowtype; ref_id uuid; pts int; bal int; n int;
begin
  select * into s from settings where id = 1;
  update couriers set referral_rewarded = true
  where id = p_courier and referred_by is not null and not referral_rewarded
  returning referred_by into ref_id;
  if ref_id is null then return; end if;
  update couriers set referral_points = referral_points + greatest(s.referral_points_per_invite, 0)
  where id = ref_id returning referral_points into pts;
  if pts is null or s.referral_points_threshold < 1 or pts < s.referral_points_threshold then
    perform post_system_message(ref_id, 'حصلت على ' || s.referral_points_per_invite
      || ' نقاط لأن صديقك تم تفعيله. مجموع نقاطك الآن ' || coalesce(pts, 0) || ' من ' || s.referral_points_threshold || '.');
    return;
  end if;
  n := pts / s.referral_points_threshold;
  update couriers set referral_points = referral_points - n * s.referral_points_threshold,
    balance = balance + n * s.referral_reward_amount
  where id = ref_id returning balance into bal;
  if n * s.referral_reward_amount > 0 then
    insert into wallet_transactions (courier_id, type, amount, balance_after, note)
    values (ref_id, 'referral_bonus', n * s.referral_reward_amount, bal, 'مكافأة دعوة الأصدقاء');
    perform post_system_message(ref_id, 'مبروك! تم شحن محفظتك بمبلغ ' || (n * s.referral_reward_amount)
      || ' دينار لأنك حققت الهدف وجمعت ' || (n * s.referral_points_threshold) || ' نقطة من دعوة أصدقائك.');
  end if;
end $$;

create or replace function set_account_status(p_kind text, p_id uuid, p_status text, p_note text default '')
returns void language plpgsql security definer set search_path = public as $$
begin
  perform require_role('admin');
  if p_status not in ('active', 'suspended', 'rejected') then perform fail('الحالة غير صحيحة'); end if;
  if p_kind = 'merchant' then
    update merchants set status = p_status, status_note = coalesce(p_note, ''),
      approved_at = case when p_status = 'active' then coalesce(approved_at, now()) else approved_at end,
      reviewed = true, reviewed_at = now()
    where id = p_id;
  elsif p_kind = 'courier' then
    update couriers set status = p_status, status_note = coalesce(p_note, ''),
      online = case when p_status = 'active' then online else false end,
      approved_at = case when p_status = 'active' then coalesce(approved_at, now()) else approved_at end,
      reviewed = true, reviewed_at = now()
    where id = p_id;
    if found and p_status = 'active' then perform reward_referrer(p_id); end if;
  else
    perform fail('نوع الحساب غير صحيح');
  end if;
  if not found then perform fail('الحساب غير موجود'); end if;
end $$;

-- Admin looked at a new signup and everything is right. For an invited
-- courier this is the "approval" that gives the inviter their points.
create or replace function mark_account_reviewed(p_kind text, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare st text;
begin
  perform require_role('admin');
  if p_kind = 'merchant' then
    update merchants set reviewed = true, reviewed_at = now() where id = p_id returning status into st;
  elsif p_kind = 'courier' then
    update couriers set reviewed = true, reviewed_at = now() where id = p_id returning status into st;
    if st = 'active' then perform reward_referrer(p_id); end if;
  else
    perform fail('نوع الحساب غير صحيح');
  end if;
  if st is null then perform fail('الحساب غير موجود'); end if;
end $$;

-- Admin asks a courier or shop to correct their information. The account is
-- paused (no orders) until they send it again from the app.
create or replace function request_account_changes(p_kind text, p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare note text := left(trim(coalesce(p_note, '')), 500); n int;
begin
  perform require_role('admin');
  if note = '' then perform fail('اكتب ما المطلوب تعديله'); end if;
  if p_kind = 'merchant' then
    update merchants set status = 'needs_changes', status_note = note, reviewed = true, reviewed_at = now()
    where id = p_id;
  elsif p_kind = 'courier' then
    if exists (select 1 from couriers where id = p_id and active_order_id is not null) then
      perform fail('المندوب يوصل طلباً الآن. اطلب التعديل بعد أن ينهيه');
    end if;
    update couriers set status = 'needs_changes', status_note = note, online = false,
      reviewed = true, reviewed_at = now()
    where id = p_id;
  else
    perform fail('نوع الحساب غير صحيح');
  end if;
  get diagnostics n = row_count;
  if n = 0 then perform fail('الحساب غير موجود'); end if;
  perform post_system_message(p_id, 'طلبت الإدارة تعديل معلوماتك: ' || note);
end $$;

-- "Delete my account": the courier or shop asks; the account stops and the
-- admin settles any balance, then erases the data (erase_account).
create or replace function request_account_deletion(p_reason text default '') returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r text := my_role();
begin
  if uid is null then perform fail('يجب تسجيل الدخول'); end if;
  if r = 'courier' then
    if exists (select 1 from couriers where id = uid and active_order_id is not null) then
      perform fail('أنهِ الطلب الحالي أولاً');
    end if;
    update couriers set deletion_requested_at = now(), online = false, status = 'suspended',
      status_note = 'طلب صاحب الحساب حذفه' where id = uid;
  elsif r = 'merchant' then
    update merchants set deletion_requested_at = now(), status = 'suspended',
      status_note = 'طلب صاحب الحساب حذفه' where id = uid;
  else
    perform fail('لا يمكن حذف هذا الحساب من التطبيق');
  end if;
  insert into messages (user_id, sender, body) values (uid, 'user',
    'أطلب حذف حسابي وبياناتي.' || case when coalesce(trim(p_reason), '') = '' then '' else ' السبب: ' || left(trim(p_reason), 300) end);
end $$;

-- Admin erases a courier's or shop's personal data (files are removed by the
-- admin app first). Orders and wallet records stay for the accounts, without
-- names or phones, and the login is disabled so the phone can sign up again.
create or replace function erase_account(p_kind text, p_id uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  perform require_role('admin');
  if p_kind = 'courier' then
    if exists (select 1 from couriers where id = p_id and active_order_id is not null) then
      perform fail('المندوب يوصل طلباً الآن');
    end if;
    update couriers set name = 'حساب محذوف', phone = '', national_id_front_path = '', national_id_back_path = '',
      residence_card_path = '', residence_card_back_path = null, pending_photo_path = null, selfie_path = '', signature_path = '', pledge_text = '', photo_path = null,
      national_id_number = null, residence_card_number = null, doc_hashes = '{}', doc_check = '{}', email = null,
      lat = null, lng = null, online = false, status = 'rejected', status_note = 'حُذف الحساب',
      referrer_name = null, referrer_phone = null
    where id = p_id;
    if not found then perform fail('الحساب غير موجود'); end if;
    delete from courier_locations where courier_id = p_id;
    update topup_requests set receipt_path = '' where courier_id = p_id;
    update orders set courier_name = 'حساب محذوف', courier_phone = '' where courier_id = p_id;
  elsif p_kind = 'merchant' then
    update merchants set name = 'حساب محذوف', phone = '', address = '', photo_path = null, email = null,
      status = 'rejected', status_note = 'حُذف الحساب'
    where id = p_id;
    if not found then perform fail('الحساب غير موجود'); end if;
  else
    perform fail('نوع الحساب غير صحيح');
  end if;
  delete from messages where user_id = p_id;
  update profiles set email = null where id = p_id;
  update auth.users set email = 'deleted-' || p_id || '@deleted.qwk.app', phone = null,
    raw_user_meta_data = '{}', encrypted_password = ''
  where id = p_id;
end $$;

-- Admin moves a courier to another vehicle (after checking the papers);
-- not during an order.
create or replace function set_courier_vehicle(p_courier uuid, p_vehicle text, p_plate text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform require_role('admin');
  if not exists (select 1 from vehicle_types where code = p_vehicle) then perform fail('نوع العجلة غير موجود'); end if;
  update couriers set vehicle_type = p_vehicle,
    vehicle_plate = coalesce(nullif(trim(p_plate), ''), vehicle_plate)
  where id = p_courier and active_order_id is null;
  if not found then perform fail('لا يمكن التغيير والمندوب في طلب'); end if;
end $$;

-- Admin edits a vehicle type: shown or hidden (stuta, Kia), commission and
-- smallest top-up (stuta, Kia), prices of personal trips, search area.
create or replace function update_vehicle_type(p_code text, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform require_role('admin');
  update vehicle_types set
    name = coalesce(nullif(trim(p->>'name'), ''), name),
    commission = coalesce((p->>'commission')::int, commission),
    min_top_up = coalesce((p->>'min_top_up')::int, min_top_up),
    fee_bands = coalesce(p->'fee_bands', fee_bands),
    dispatch_km = case when p ? 'dispatch_km' then nullif((p->>'dispatch_km')::numeric, 0) else dispatch_km end,
    -- Bike and car always stay on: the shops depend on them.
    active = case when code in ('bike', 'car') then true else coalesce((p->>'active')::boolean, active) end
  where code = p_code;
  if not found then perform fail('نوع العجلة غير موجود'); end if;
  if exists (select 1 from vehicle_types where code = p_code and
             (jsonb_typeof(fee_bands) <> 'array' or jsonb_array_length(fee_bands) = 0
              or commission < 0 or min_top_up < 0)) then
    perform fail('قيمة غير صحيحة');
  end if;
end $$;

-- Admin records a top-up after receiving the money (cash, Zain Cash, Qi Card).
create or replace function top_up_wallet(p_courier uuid, p_amount int, p_method text, p_reference text default '')
returns int language plpgsql security definer set search_path = public as $$
declare admin_id uuid := require_role('admin'); bal int;
        mn int := vehicle_min_top_up((select vehicle_type from couriers where id = p_courier));
begin
  if p_amount is null or p_amount < mn then
    perform fail('أقل مبلغ للشحن هو ' || mn || ' دينار');
  end if;
  if p_method not in ('cash', 'zain_cash', 'qi_card') then perform fail('طريقة الدفع غير صحيحة'); end if;
  update couriers set balance = balance + p_amount where id = p_courier returning balance into bal;
  if not found then perform fail('المندوب غير موجود'); end if;
  insert into wallet_transactions (courier_id, type, amount, balance_after, method, reference, created_by)
  values (p_courier, 'topup', p_amount, bal, p_method, left(coalesce(p_reference, ''), 100), admin_id);
  perform post_system_message(p_courier, 'تم شحن محفظتك بمبلغ ' || p_amount || ' دينار. رصيدك الآن ' || bal || ' دينار.');
  return bal;
end $$;

-- Manual correction (positive or negative) with a reason.
create or replace function adjust_wallet(p_courier uuid, p_amount int, p_note text)
returns int language plpgsql security definer set search_path = public as $$
declare admin_id uuid := require_role('admin'); s settings%rowtype; bal int;
begin
  select * into s from settings where id = 1;
  if coalesce(p_amount, 0) = 0 then perform fail('المبلغ لا يمكن أن يكون صفراً'); end if;
  if coalesce(trim(p_note), '') = '' then perform fail('اكتب السبب'); end if;
  update couriers set balance = balance + p_amount where id = p_courier returning balance into bal;
  if not found then perform fail('المندوب غير موجود'); end if;
  insert into wallet_transactions (courier_id, type, amount, balance_after, note, created_by)
  values (p_courier, 'adjustment', p_amount, bal, left(trim(p_note), 300), admin_id);
  if bal < vehicle_commission((select vehicle_type from couriers where id = p_courier)) then
    update couriers set online = false where id = p_courier;
  end if;
  return bal;
end $$;

create or replace function update_settings(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform require_role('admin');
  update settings set
    commission_per_order = coalesce((p->>'commission_per_order')::int, commission_per_order),
    min_top_up = coalesce((p->>'min_top_up')::int, min_top_up),
    offer_timeout_sec = coalesce((p->>'offer_timeout_sec')::int, offer_timeout_sec),
    min_daily_online_hours = coalesce((p->>'min_daily_online_hours')::int, min_daily_online_hours),
    warnings_before_fine = coalesce((p->>'warnings_before_fine')::int, warnings_before_fine),
    fine_amount = coalesce((p->>'fine_amount')::int, fine_amount),
    fee_bands = coalesce(p->'fee_bands', fee_bands),
    referral_points_per_invite = coalesce((p->>'referral_points_per_invite')::int, referral_points_per_invite),
    referral_points_threshold = coalesce((p->>'referral_points_threshold')::int, referral_points_threshold),
    dispatch_hex_km = coalesce((p->>'dispatch_hex_km')::numeric, dispatch_hex_km),
    dispatch_search_sec = coalesce((p->>'dispatch_search_sec')::int, dispatch_search_sec),
    referral_reward_amount = coalesce((p->>'referral_reward_amount')::int, referral_reward_amount),
    zain_cash_number = coalesce(nullif(trim(p->>'zain_cash_number'), ''), zain_cash_number),
    qi_card_number = coalesce(nullif(trim(p->>'qi_card_number'), ''), qi_card_number),
    auto_approve = coalesce((p->>'auto_approve')::boolean, auto_approve),
    require_email = coalesce((p->>'require_email')::boolean, require_email),
    badge_courier_orders = coalesce((p->>'badge_courier_orders')::int, badge_courier_orders),
    badge_merchant_orders = coalesce((p->>'badge_merchant_orders')::int, badge_merchant_orders),
    car_extra_fee = coalesce((p->>'car_extra_fee')::int, car_extra_fee),
    personal_enabled = coalesce((p->>'personal_enabled')::boolean, personal_enabled),
    passengers_enabled = coalesce((p->>'passengers_enabled')::boolean, passengers_enabled)
  where id = 1;
  if exists (select 1 from settings where commission_per_order < 0 or min_top_up < 0 or offer_timeout_sec < 3
             or min_daily_online_hours < 0 or warnings_before_fine < 1 or fine_amount < 0
             or referral_points_per_invite < 0 or referral_points_threshold < 1 or referral_reward_amount < 0
             or badge_courier_orders < 1 or badge_merchant_orders < 1 or car_extra_fee < 0
             or dispatch_hex_km < 1 or dispatch_hex_km > 30 or dispatch_search_sec < 15) then
    perform fail('قيمة غير صحيحة في الإعدادات');
  end if;
  perform refresh_badges();
end $$;

-- Money summary for the admin between two moments: profit per trip
-- (commissions), fines, invite rewards paid, wallet top-ups received and the
-- admin's own entries. net_profit = commissions + fines + other income
-- - invite rewards - expenses (top-ups are the couriers' money, not profit).
create or replace function finance_summary(p_from timestamptz, p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform require_role('admin');
  with t as (
    select coalesce(sum(case when order_count > 1
                             then (select count(*) from jsonb_array_elements(stops) e where e->>'status' = 'delivered')
                             else 1 end), 0) as trips,
           coalesce(sum(commission), 0) as commissions,
           coalesce(sum(delivery_fee), 0) as delivery_fees
    from orders where status = 'delivered' and delivered_at >= p_from and delivered_at < p_to
  ), w as (
    select coalesce(sum(-amount) filter (where type = 'fine'), 0) as fines,
           coalesce(sum(amount) filter (where type = 'referral_bonus'), 0) as rewards,
           coalesce(sum(amount) filter (where type = 'topup'), 0) as deposits,
           count(*) filter (where type = 'topup') as deposit_count
    from wallet_transactions where created_at >= p_from and created_at < p_to
  ), e as (
    select coalesce(sum(amount) filter (where kind = 'income'), 0) as income,
           coalesce(sum(amount) filter (where kind = 'expense'), 0) as expenses
    from finance_entries where at >= p_from::date and at < (p_to::date + 1)
  )
  select jsonb_build_object(
    'trips', t.trips, 'commissions', t.commissions, 'delivery_fees', t.delivery_fees,
    'fines', w.fines, 'rewards', w.rewards, 'deposits', w.deposits, 'deposit_count', w.deposit_count,
    'income', e.income, 'expenses', e.expenses,
    'net_profit', t.commissions + w.fines + e.income - w.rewards - e.expenses)
  into r from t, w, e;
  return r;
end $$;

-- Makes the account with this phone number an admin. Run it yourself in the
-- SQL editor after signing up once in the admin app:
--   select make_admin('+9647XXXXXXXXX');
create or replace function make_admin(p_phone text) returns text
language plpgsql security definer set search_path = public, auth as $$
declare uid uuid;
begin
  select id into uid from auth.users u where user_phone(u) = normalize_phone(p_phone) limit 1;
  if uid is null then return 'لا يوجد حساب بهذا الرقم. سجّل أولاً من لوحة الإدارة.'; end if;
  insert into profiles (id, role) values (uid, 'admin') on conflict (id) do update set role = 'admin';
  return 'تم: هذا الرقم أصبح مديراً';
end $$;
revoke execute on function make_admin(text) from public, anon, authenticated;
revoke execute on function reward_referrer(uuid) from public, anon, authenticated;

-- =====================================================================
-- Messages and live location
-- =====================================================================
create or replace function post_system_message(p_user uuid, p_body text) returns void
language sql security definer set search_path = public as $$
  insert into messages (user_id, sender, body, read_by_admin) values (p_user, 'system', p_body, true)
$$;

-- Courier or merchant writes to the administration ("help").
create or replace function send_message(p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null or my_role() not in ('courier', 'merchant') then perform fail('يجب تسجيل الدخول'); end if;
  if coalesce(trim(p_body), '') = '' then perform fail('اكتب رسالتك'); end if;
  insert into messages (user_id, sender, body, read_by_user) values (uid, 'user', left(trim(p_body), 1000), true);
end $$;

create or replace function admin_send_message(p_user uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform require_role('admin');
  if coalesce(trim(p_body), '') = '' then perform fail('اكتب الرسالة'); end if;
  insert into messages (user_id, sender, body, read_by_admin) values (p_user, 'admin', left(trim(p_body), 1000), true);
end $$;

-- The signed-in user (or, for the admin, the given account's conversation)
-- has read the messages.
create or replace function mark_messages_read(p_user uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_user is null then
    update messages set read_by_user = true where user_id = auth.uid() and not read_by_user;
  else
    perform require_role('admin');
    update messages set read_by_admin = true where user_id = p_user and not read_by_admin;
  end if;
end $$;

-- The courier's photo is the one selfie taken with the camera at signup and
-- can't be changed from the app (the admin can ask for a new one with a
-- change request). Earlier changed photos are dropped.
drop function if exists set_courier_photo(text);
update couriers set photo_path = null where photo_path is not null;

-- Real email address of the account (shown to the admin). The app verifies
-- it with a code sent by Supabase Auth, which then becomes the login email;
-- this copies it to the account rows.
create or replace function sync_my_email() returns text
language plpgsql security definer set search_path = public, auth as $$
declare uid uuid := auth.uid(); e text;
begin
  if uid is null then perform fail('يجب تسجيل الدخول'); end if;
  select lower(email) into e from auth.users where id = uid;
  if e is null or e like '%@phone.albab.app' then return null; end if;
  update profiles set email = e where id = uid;
  update couriers set email = e where id = uid;
  update merchants set email = e where id = uid;
  return e;
end $$;

-- Shop settings: name and photo. Earlier orders keep the name they had.
create or replace function update_merchant_profile(p_name text default null, p_photo_path text default null)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('merchant');
begin
  if p_name is not null and trim(p_name) = '' then perform fail('اكتب اسم المحل'); end if;
  if p_photo_path is not null and not storage_path_ok(p_photo_path) then perform fail('الصورة غير صحيحة'); end if;
  update merchants set name = coalesce(left(trim(p_name), 80), name),
    photo_path = coalesce(p_photo_path, photo_path)
  where id = uid;
end $$;

-- Courier: "I sent the money, here is the receipt".
create or replace function request_top_up(p_method text, p_amount int, p_receipt_path text) returns uuid
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); new_id uuid;
        mn int := vehicle_min_top_up((select vehicle_type from couriers where id = uid));
begin
  if p_method not in ('zain_cash', 'qi_card') then perform fail('اختر طريقة الدفع'); end if;
  if p_amount is null or p_amount < mn then
    perform fail('أقل مبلغ للشحن هو ' || mn || ' دينار');
  end if;
  if not storage_path_ok(p_receipt_path) then perform fail('ارفع صورة وصل الإرسال'); end if;
  if (select count(*) from topup_requests where courier_id = uid and status = 'pending') >= 3 then
    perform fail('لديك طلبات شحن قيد المراجعة، انتظر قليلاً');
  end if;
  insert into topup_requests (courier_id, method, amount, receipt_path)
  values (uid, p_method, p_amount, p_receipt_path) returning id into new_id;
  perform post_system_message(uid, 'استلمنا وصل الإرسال بمبلغ ' || p_amount
    || ' دينار. سيتم شحن محفظتك بعد قليل بعد مراجعة الإدارة.');
  return new_id;
end $$;

-- Admin: credit the wallet (optionally with a corrected amount) or reject.
create or replace function review_top_up(p_id uuid, p_approve boolean, p_amount int default null,
                                         p_note text default '')
returns void language plpgsql security definer set search_path = public as $$
declare admin_id uuid := require_role('admin'); r topup_requests%rowtype;
begin
  select * into r from topup_requests where id = p_id for update;
  if not found then perform fail('الطلب غير موجود'); end if;
  if r.status <> 'pending' then perform fail('تمت مراجعة هذا الطلب مسبقاً'); end if;
  if p_approve then
    perform top_up_wallet(r.courier_id, coalesce(p_amount, r.amount), r.method, 'وصل ' || left(r.id::text, 8));
    update topup_requests set status = 'approved', amount = coalesce(p_amount, r.amount),
      note = coalesce(p_note, ''), reviewed_by = admin_id, reviewed_at = now() where id = p_id;
  else
    update topup_requests set status = 'rejected', note = coalesce(p_note, ''),
      reviewed_by = admin_id, reviewed_at = now() where id = p_id;
    perform post_system_message(r.courier_id, 'لم يتم قبول طلب الشحن بمبلغ ' || r.amount || ' دينار'
      || case when coalesce(trim(p_note), '') <> '' then ': ' || p_note else '.' end
      || ' تواصل مع الدعم إن كان هناك خطأ.');
  end if;
end $$;

-- Live position from the courier app (every few seconds while online). It
-- moves the courier's dot for the administration and adds to the route
-- trail; it does not count working hours (courier_heartbeat does).
create or replace function courier_location(p_lat double precision, p_lng double precision) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := require_role('courier'); c couriers%rowtype; last courier_locations%rowtype;
begin
  if p_lat is null or p_lng is null or abs(p_lat) > 90 or abs(p_lng) > 180 then return; end if;
  select * into c from couriers where id = uid;
  if c.status <> 'active' then return; end if;
  update couriers set lat = p_lat, lng = p_lng, location_at = now() where id = uid;
  select * into last from courier_locations where courier_id = uid order by at desc limit 1;
  if last.id is null or (last.at < now() - interval '5 seconds'
     and (distance_km(last.lat, last.lng, p_lat, p_lng) >= 0.015 or last.at < now() - interval '2 minutes')) then
    insert into courier_locations (courier_id, order_id, lat, lng) values (uid, c.active_order_id, p_lat, p_lng);
  end if;
end $$;

-- =====================================================================
-- Row level security: read-only access for the right people.
-- =====================================================================
alter table settings enable row level security;
alter table profiles enable row level security;
alter table merchants enable row level security;
alter table couriers enable row level security;
alter table zones enable row level security;
alter table orders enable row level security;
alter table offers enable row level security;
alter table wallet_transactions enable row level security;
alter table activity_days enable row level security;
alter table messages enable row level security;
alter table topup_requests enable row level security;
alter table vehicle_types enable row level security;
drop policy if exists read_vehicle_types on vehicle_types;
create policy read_vehicle_types on vehicle_types for select to authenticated using (true);

drop policy if exists read_topups on topup_requests;
create policy read_topups on topup_requests for select to authenticated using (courier_id = auth.uid() or is_admin());
alter table courier_locations enable row level security;
alter table finance_entries enable row level security;
drop policy if exists admin_finance on finance_entries;
create policy admin_finance on finance_entries for all to authenticated using (is_admin()) with check (is_admin());
grant select, insert, update, delete on finance_entries to authenticated;

drop policy if exists read_messages on messages;
create policy read_messages on messages for select to authenticated using (user_id = auth.uid() or is_admin());

drop policy if exists read_courier_locations on courier_locations;
create policy read_courier_locations on courier_locations for select to authenticated using (is_admin());

drop policy if exists read_settings on settings;
create policy read_settings on settings for select to authenticated using (true);

drop policy if exists read_profiles on profiles;
create policy read_profiles on profiles for select to authenticated using (id = auth.uid() or is_admin());

-- Couriers see merchants as points on their map.
drop policy if exists read_merchants on merchants;
create policy read_merchants on merchants for select to authenticated
  using (id = auth.uid() or is_admin() or my_role() = 'courier');

drop policy if exists read_couriers on couriers;
create policy read_couriers on couriers for select to authenticated using (id = auth.uid() or is_admin());

drop policy if exists read_zones on zones;
create policy read_zones on zones for select to authenticated using (true);
drop policy if exists admin_zones on zones;
create policy admin_zones on zones for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists read_orders on orders;
create policy read_orders on orders for select to authenticated
  using (merchant_id = auth.uid() or courier_id = auth.uid() or is_admin());

drop policy if exists read_offers on offers;
create policy read_offers on offers for select to authenticated using (courier_id = auth.uid() or is_admin());

drop policy if exists read_wallet on wallet_transactions;
create policy read_wallet on wallet_transactions for select to authenticated using (courier_id = auth.uid() or is_admin());

drop policy if exists read_activity on activity_days;
create policy read_activity on activity_days for select to authenticated using (courier_id = auth.uid() or is_admin());

-- Newer Supabase projects no longer give the apps access to new tables
-- automatically, so grant it here. Row level security above still decides
-- which rows each person can see.
grant usage on schema public to anon, authenticated;
grant select on all tables in schema public to authenticated;
grant insert, update, delete on zones to authenticated;
grant execute on all functions in schema public to authenticated;

-- Internal functions are not callable from the apps.
revoke execute on function run_dispatch_round(uuid) from public, anon, authenticated;
revoke execute on function dispatch_tick() from public, anon, authenticated;
revoke execute on function finish_trip(uuid) from public, anon, authenticated;
revoke execute on function trip_stop_check(uuid, uuid) from public, anon, authenticated;
revoke execute on function daily_activity_review(date) from public, anon, authenticated;
revoke execute on function refresh_badges() from public, anon, authenticated;
revoke execute on function make_admin(text) from public, anon, authenticated;
revoke execute on function reward_referrer(uuid) from public, anon, authenticated;
revoke execute on function post_system_message(uuid, text) from public, anon, authenticated;
-- Used on the login screen before signing in.
grant execute on function login_email(text, text) to anon, authenticated;
grant execute on function phone_registered(text) to anon, authenticated;

-- Live updates for vehicle types (shown/hidden by the admin) without
-- re-running platform.sql.
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime'
                     and schemaname = 'public' and tablename = 'vehicle_types') then
    alter publication supabase_realtime add table public.vehicle_types;
  end if;
end $$;

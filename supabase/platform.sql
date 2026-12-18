-- =====================================================================
-- QWK — Supabase platform setup. Run after schema.sql.
-- Storage for photos, live updates for the apps, and the two timers.
-- =====================================================================

-- ---------- Photos: ID cards, selfies, signatures, receipts ----------
-- Path inside the bucket: {user id}/{file}. Receipts: {user id}/receipts/{file}.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('uploads', 'uploads', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do nothing;

drop policy if exists uploads_insert_own on storage.objects;
create policy uploads_insert_own on storage.objects for insert to authenticated
  with check (bucket_id = 'uploads' and (storage.foldername(name))[1] = auth.uid()::text);

-- Owner and admin see everything; couriers also see order receipts and shop photos.
-- The admin removes a deleted account's files.
drop policy if exists uploads_delete_admin on storage.objects;
create policy uploads_delete_admin on storage.objects for delete to authenticated
  using (bucket_id = 'uploads' and public.is_admin());

drop policy if exists uploads_read on storage.objects;
create policy uploads_read on storage.objects for select to authenticated
  using (bucket_id = 'uploads' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
    or (public.my_role() = 'courier' and (storage.foldername(name))[2] = 'receipts')
  ));

-- ---------- Live updates (offers appear and disappear instantly) ----------
do $$
declare t text;
begin
  foreach t in array array['orders', 'offers', 'couriers', 'merchants', 'zones', 'settings', 'wallet_transactions', 'messages', 'topup_requests', 'vehicle_types'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ---------- Timers ----------
create extension if not exists pg_cron;

-- Every 5 seconds: expire offers and move searching orders to the next round.
select cron.unschedule(jobid) from cron.job where jobname = 'albab-dispatch';
select cron.schedule('albab-dispatch', '2 seconds', 'select public.dispatch_tick()');

-- 00:10 Baghdad time (21:10 UTC): working-hours warnings and fines.
select cron.unschedule(jobid) from cron.job where jobname = 'albab-daily-review';
select cron.schedule('albab-daily-review', '10 21 * * *', 'select public.daily_activity_review()');

-- ---------- Launch delivery areas: Najaf governorate (approximate centers; edit in the admin app).
-- The full list of Najaf and Kufa neighbourhoods is in zones_najaf.sql. ----------
insert into public.zones (name, lat, lng)
select * from (values
  ('النجف - المدينة القديمة', 31.9961, 44.3147), ('الكوفة', 32.0300, 44.4000),
  ('الحيرة', 31.8850, 44.4500), ('الحرية', 32.0700, 44.3700), ('العباسية', 32.1100, 44.4700),
  ('المناذرة - أبو صخير', 31.7965, 44.4116), ('المشخاب', 31.8042, 44.4892),
  ('القادسية', 31.6800, 44.5500), ('الحيدرية', 32.2800, 44.2100)
) as v(name, lat, lng)
where not exists (select 1 from public.zones);

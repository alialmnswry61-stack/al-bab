-- =====================================================================
-- علباب — Supabase platform setup. Run after schema.sql.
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
  foreach t in array array['orders', 'offers', 'couriers', 'merchants', 'zones', 'settings', 'wallet_transactions'] loop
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
select cron.schedule('albab-dispatch', '5 seconds', 'select public.dispatch_tick()');

-- 00:10 Baghdad time (21:10 UTC): working-hours warnings and fines.
select cron.unschedule(jobid) from cron.job where jobname = 'albab-daily-review';
select cron.schedule('albab-daily-review', '10 21 * * *', 'select public.daily_activity_review()');

-- ---------- Sample delivery areas in Baghdad (approximate; edit in the admin app) ----------
insert into public.zones (name, lat, lng)
select * from (values
  ('المنصور', 33.3152, 44.3366), ('الكرادة', 33.3070, 44.4310), ('زيونة', 33.3290, 44.4560),
  ('الأعظمية', 33.3770, 44.3700), ('الكاظمية', 33.3800, 44.3390), ('اليرموك', 33.3000, 44.3360),
  ('الجادرية', 33.2780, 44.3800), ('الدورة', 33.2490, 44.3990), ('مدينة الصدر', 33.3900, 44.4600),
  ('البياع', 33.2710, 44.3290)
) as v(name, lat, lng)
where not exists (select 1 from public.zones);

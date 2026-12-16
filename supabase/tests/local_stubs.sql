-- Minimal stand-ins for Supabase's auth schema so schema.sql can be tested on
-- plain PostgreSQL. Not for Supabase itself.
create extension if not exists pgcrypto;
do $$ begin
  if not exists (select from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
end $$;
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key, phone text, email text, raw_user_meta_data jsonb,
                                      encrypted_password text);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid
$$;

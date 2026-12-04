-- Execute in Supabase SQL editor.
create table if not exists public.characters (
id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade, name text not null, world text, description text, details jsonb not null default '{}', created_at timestamptz not null default now());
create table if not exists public.events (
id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade, name text not null, world text, description text, details jsonb not null default '{}', created_at timestamptz not null default now());
alter table public.characters enable row level security;
alter table public.events enable row level security;
create policy "own characters" on public.characters for all to authenticated using (auth.uid()=owner_id) with check (auth.uid()=owner_id);
create policy "own events" on public.events for all to authenticated using (auth.uid()=owner_id) with check (auth.uid()=owner_id);
begin;
create table if not exists public.user_roles (
 user_id uuid primary key references auth.users(id) on delete cascade,
 role text not null check(role in ('player','master','admin'))
);
alter table public.user_roles enable row level security;
create or replace function public.my_role() returns text language sql stable security definer set search_path='' as $$
 select coalesce((select role from public.user_roles where user_id=auth.uid()),'player')
$$;
revoke all on function public.my_role() from public;
grant execute on function public.my_role() to authenticated, anon;
drop policy if exists roles_read on public.user_roles;
create policy roles_read on public.user_roles for select to authenticated using(user_id=auth.uid() or public.my_role()='admin');
revoke insert,update,delete on public.user_roles from anon,authenticated;
grant select on public.user_roles to authenticated;
create or replace function public.admin_users() returns table(user_id uuid,email text,role text) language plpgsql security definer set search_path='' as $$
begin
 if public.my_role()<>'admin' then raise exception 'Forbidden'; end if;
 return query select u.id,u.email::text,coalesce(r.role,'player') from auth.users u left join public.user_roles r on r.user_id=u.id order by u.created_at;
end $$;
create or replace function public.set_user_role(target uuid,new_role text) returns void language plpgsql security definer set search_path='' as $$
begin
 if public.my_role()<>'admin' or target=auth.uid() then raise exception 'Forbidden'; end if;
 if new_role not in ('player','master','admin') then raise exception 'Invalid role'; end if;
 insert into public.user_roles values(target,new_role) on conflict(user_id) do update set role=excluded.role;
end $$;
revoke all on function public.admin_users() from public;
revoke all on function public.set_user_role(uuid,text) from public;
grant execute on function public.admin_users(),public.set_user_role(uuid,text) to authenticated;
alter table public.characters add column if not exists status text not null default 'draft' check(status in ('draft','pending','approved','rejected'));
alter table public.characters add column if not exists portrait_path text;
alter table public.characters add column if not exists review_note text not null default '';
create or replace function public.guard_character() returns trigger language plpgsql set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if new.portrait_path is not null and split_part(new.portrait_path,'/',1)<>new.owner_id::text then raise exception 'Invalid portrait owner'; end if;
 if tg_op='INSERT' then
  if new.owner_id<>auth.uid() then raise exception 'Invalid owner'; end if;
  new.status=case when new.status='pending' then 'pending' else 'draft' end; new.review_note='';
 else
  if new.owner_id<>old.owner_id or new.id<>old.id then raise exception 'Immutable identity'; end if;
  if public.my_role() not in ('admin','master') or old.owner_id=auth.uid() then
   new.status=case when new.status='pending' then 'pending' else 'draft' end; new.review_note='';
  end if;
 end if;
 return new;
end $$;
drop trigger if exists guard_character on public.characters;
create trigger guard_character before insert or update on public.characters for each row execute function public.guard_character();
drop policy if exists "own characters" on public.characters;
drop policy if exists character_read on public.characters;
drop policy if exists character_insert on public.characters;
drop policy if exists character_update on public.characters;
drop policy if exists character_delete on public.characters;
create policy character_read on public.characters for select to authenticated,anon using(status='approved' or owner_id=auth.uid() or public.my_role() in ('master','admin'));
create policy character_insert on public.characters for insert to authenticated with check(owner_id=auth.uid());
create policy character_update on public.characters for update to authenticated using(owner_id=auth.uid() or public.my_role() in ('master','admin')) with check(owner_id=auth.uid() or public.my_role() in ('master','admin'));
create policy character_delete on public.characters for delete to authenticated using(owner_id=auth.uid() or public.my_role()='admin');
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('portraits','portraits',false,5242880,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
drop policy if exists portrait_insert on storage.objects;
drop policy if exists portrait_read on storage.objects;
create policy portrait_insert on storage.objects for insert to authenticated with check(bucket_id='portraits' and (storage.foldername(name))[1]=auth.uid()::text);
create policy portrait_read on storage.objects for select to authenticated,anon using(bucket_id='portraits' and ((storage.foldername(name))[1]=auth.uid()::text or public.my_role() in ('master','admin') or exists(select 1 from public.characters c where c.portrait_path=name and c.status='approved')));
commit;

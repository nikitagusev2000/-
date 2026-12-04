begin;
alter table public.rp_channels add column if not exists unit_id uuid references public.aot_units(id) on delete restrict;
alter table public.rp_posts add column if not exists reply_id uuid references public.rp_posts(id) on delete set null,add column if not exists narrator boolean not null default false,add column if not exists pinned boolean not null default false;
create function public.rp_access(ch uuid,uid uuid) returns boolean language sql stable security definer set search_path='' as $access$
with recursive parents as (select id,parent_id,unit_id,array[id] as visited from public.rp_channels where id=ch union all select c.id,c.parent_id,c.unit_id,p.visited||c.id from public.rp_channels c join parents p on c.id=p.parent_id where not c.id=any(p.visited))
select uid is not null and exists(select 1 from parents) and not exists(select 1 from parents p where p.unit_id is not null and not exists(select 1 from public.aot_members m join public.characters c on c.id=m.character_id where m.unit_id=p.unit_id and c.owner_id=uid and c.status='approved' and c.life_state='active'))
$access$;
revoke all on function public.rp_access(uuid,uuid) from public,anon,authenticated;
create function public.rp_visible(ch uuid) returns boolean language sql stable security definer set search_path='' as $visible$ select auth.uid() is not null and (public.my_role() in ('admin','master') or public.rp_access(ch,auth.uid())) $visible$;
revoke all on function public.rp_visible(uuid) from public,anon;
grant execute on function public.rp_visible(uuid) to authenticated;
create policy rp_channel_private on public.rp_channels as restrictive for select to authenticated using(public.rp_visible(id));
create policy rp_post_private on public.rp_posts as restrictive for select to authenticated using(public.rp_visible(channel_id));
create policy rp_npc_private on public.rp_npcs as restrictive for select to authenticated using(public.rp_visible(channel_id));
create function public.rp_post_guard() returns trigger language plpgsql security definer set search_path='' as $guard$
begin
if auth.uid() is not null and not public.rp_visible(new.channel_id) then raise exception 'Нет доступа к каналу';end if;
if new.reply_id is not null and not exists(select 1 from public.rp_posts where id=new.reply_id and channel_id=new.channel_id) then raise exception 'Ответ из другого канала';end if;
return new;
end $guard$;
create trigger rp_post_guard before insert or update on public.rp_posts for each row execute function public.rp_post_guard();
create function public.rp_publish(ch uuid,cid uuid,message text,reply uuid default null,story boolean default false) returns uuid language plpgsql security definer set search_path='' as $publish$
declare pid uuid;
begin
if not public.rp_visible(ch) then raise exception 'Нет доступа';end if;
if story then
if public.my_role() not in ('admin','master') or not exists(select 1 from public.rp_channels where id=ch and not closed and not is_category) then raise exception 'Нет доступа';end if;
insert into public.rp_posts(channel_id,author_id,character_name,player_name,body,reply_id,narrator) values(ch,auth.uid(),'Рассказчик','Мастер',trim(message),reply,true) returning id into pid;
else
pid:=public.rp_send_npc(ch,cid,message);
update public.rp_posts set reply_id=reply where id=pid;
end if;return pid;
end $publish$;
revoke all on function public.rp_publish(uuid,uuid,text,uuid,boolean) from public,anon;
grant execute on function public.rp_publish(uuid,uuid,text,uuid,boolean) to authenticated;
create function public.rp_pin(pid uuid,value boolean) returns void language plpgsql security definer set search_path='' as $pin$
begin if auth.uid() is null or public.my_role() not in ('admin','master') then raise exception 'Нет доступа';end if;update public.rp_posts set pinned=value where id=pid;end $pin$;
revoke all on function public.rp_pin(uuid,boolean) from public,anon;
grant execute on function public.rp_pin(uuid,boolean) to authenticated;
create table public.rp_presence(user_id uuid primary key,channel_id uuid references public.rp_channels on delete cascade,seen_at timestamptz not null default now());
alter table public.rp_presence enable row level security;
create function public.rp_heartbeat(ch uuid) returns integer language plpgsql security definer set search_path='' as $beat$
begin if not public.rp_visible(ch) then raise exception 'Нет доступа';end if;insert into public.rp_presence values(auth.uid(),ch,now()) on conflict(user_id) do update set channel_id=excluded.channel_id,seen_at=excluded.seen_at;return (select count(*)::int from public.rp_presence where channel_id=ch and seen_at>now()-interval '90 seconds');end $beat$;
revoke all on function public.rp_heartbeat(uuid) from public,anon;
grant execute on function public.rp_heartbeat(uuid) to authenticated;
commit;
begin;
create table public.rpn_locations(character_id uuid primary key references public.characters on delete cascade,channel_id uuid not null references public.rp_channels on delete restrict,destination_id uuid references public.rp_channels on delete restrict,arrival_at timestamptz,check((destination_id is null)=(arrival_at is null)));
create table public.rpn_routes(origin_id uuid references public.rp_channels on delete cascade,destination_id uuid references public.rp_channels on delete cascade,minutes int not null check(minutes between 1 and 10080),primary key(origin_id,destination_id),check(origin_id<>destination_id));
alter table public.rpn_locations enable row level security;
alter table public.rpn_routes enable row level security;
create policy locations_read on public.rpn_locations for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()) or (public.rp_visible(channel_id) and destination_id is null));
create policy routes_read on public.rpn_routes for select to authenticated using(public.rp_visible(origin_id) and public.rp_visible(destination_id));
create policy routes_staff on public.rpn_routes for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create function public.rpn_travel(cid uuid,dest uuid,action text) returns void language plpgsql security definer set search_path='' as $travel$
declare c public.characters%rowtype;l public.rpn_locations%rowtype;d public.rp_channels%rowtype;m int;w text;
begin
if auth.uid() is null then raise exception 'Войдите';end if;
perform pg_catalog.pg_advisory_xact_lock(hashtextextended(cid::text,660));
select * into c from public.characters where id=cid and world='Атака титанов' and status='approved' and life_state='active';
if not found or (c.owner_id<>auth.uid() and public.my_role() not in ('admin','master')) then raise exception 'Персонаж недоступен';end if;
select * into l from public.rpn_locations where character_id=cid;
if action='arrive' then
if l.arrival_at is null or l.arrival_at>now() then raise exception 'Путешествие не завершено';end if;
dest:=l.destination_id;
end if;
select * into d from public.rp_channels where id=dest and not closed and not is_category;
if not found or not public.rp_visible(dest) or (d.faction<>'Общий' and d.faction is distinct from c.details->>'faction') then raise exception 'Локация недоступна';end if;
if action='place' then
if l.character_id is not null and public.my_role() not in ('admin','master') then raise exception 'Начальная позиция уже задана';end if;
insert into public.rpn_locations(character_id,channel_id) values(cid,dest) on conflict(character_id) do update set channel_id=excluded.channel_id,destination_id=null,arrival_at=null;
elsif action='arrive' then update public.rpn_locations set channel_id=dest,destination_id=null,arrival_at=null where character_id=cid;
elsif action='travel' then
if l.character_id is null or l.destination_id is not null then raise exception 'Персонаж не размещён или уже в пути';end if;
select minutes into m from public.rpn_routes where origin_id=l.channel_id and destination_id=dest;
if not found then raise exception 'Маршрут отсутствует';end if;
with recursive parents as (select id,parent_id,0 depth,array[id] seen from public.rp_channels where id=dest union all select p.id,p.parent_id,a.depth+1,a.seen||p.id from public.rp_channels p join parents a on p.id=a.parent_id where not p.id=any(a.seen)) select condition into w from parents join public.rpn_weather on channel_id=id order by depth limit 1;
m:=ceil(m*(case w when 'Шторм' then 2 when 'Снег' then 1.5 when 'Гроза' then 1.5 when 'Туман' then 1.25 when 'Дождь' then 1.2 else 1 end));
update public.rpn_locations set destination_id=dest,arrival_at=now()+make_interval(mins=>m) where character_id=cid;
else raise exception 'Неизвестное действие';end if;
end $travel$;
revoke all on function public.rpn_travel(uuid,uuid,text) from public,anon;
grant execute on function public.rpn_travel(uuid,uuid,text) to authenticated;
commit;
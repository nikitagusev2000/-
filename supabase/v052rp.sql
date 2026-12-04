begin;
create table public.rp_channels(id uuid primary key default gen_random_uuid(),name text not null check(length(trim(name)) between 1 and 80),faction text not null check(faction in ('Парадиз','Марли','Общий')),description text not null default '',closed boolean not null default false);
create table public.rp_posts(id uuid primary key default gen_random_uuid(),channel_id uuid not null references public.rp_channels(id) on delete cascade,character_id uuid references public.characters(id) on delete set null,author_id uuid not null default auth.uid(),character_name text not null,player_name text not null,body text not null check(length(trim(body)) between 1 and 12000),created_at timestamptz not null default now());
create index rp_posts_channel_time on public.rp_posts(channel_id,created_at desc);
alter table public.rp_channels enable row level security;
alter table public.rp_posts enable row level security;
create policy rp_channel_read on public.rp_channels for select to authenticated using(true);
create policy rp_channel_staff on public.rp_channels for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create policy rp_post_read on public.rp_posts for select to authenticated using(true);
create policy rp_post_delete on public.rp_posts for delete to authenticated using(public.my_role() in ('admin','master'));
create function public.rp_send(ch uuid,cid uuid,message text) returns void language plpgsql security definer set search_path='' as $$
declare c public.characters%rowtype; room public.rp_channels%rowtype; nick text;
begin
if auth.uid() is null then raise exception 'Войдите в аккаунт';end if;
select * into room from public.rp_channels where id=ch for share;
if not found or room.closed then raise exception 'Канал закрыт или отсутствует';end if;
select * into c from public.characters where id=cid;
if not found or c.owner_id<>auth.uid() or c.world<>'Атака титанов' or c.status<>'approved' or c.life_state<>'active' or (room.faction<>'Общий' and coalesce(c.details->>'faction','')<>room.faction) then raise exception 'Персонаж недоступен для этой локации';end if;
select coalesce(nullif(trim(raw_user_meta_data->>'display_name'),''),'Игрок '||left(id::text,8)) into nick from auth.users where id=auth.uid();
insert into public.rp_posts(channel_id,character_id,author_id,character_name,player_name,body) values(ch,cid,auth.uid(),c.name,nick,trim(message));
end $$;
revoke all on function public.rp_send(uuid,uuid,text) from public,anon;
grant execute on function public.rp_send(uuid,uuid,text) to authenticated;
insert into public.rp_channels(name,faction,description) values ('Казармы','Парадиз','Повседневная жизнь солдат'),('Тренировочная площадка','Парадиз','Тренировки и спарринги'),('Трост','Парадиз','Городские сцены'),('Либерио','Марли','Городские сцены'),('Военная база','Марли','Служба и подготовка'),('Общие локации','Общий','Межфракционные сцены');
commit;
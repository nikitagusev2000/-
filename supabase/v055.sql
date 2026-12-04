begin;
create table public.rp_npcs(id uuid primary key default gen_random_uuid(),channel_id uuid not null references public.rp_channels(id),name text not null check(length(trim(name)) between 1 and 80),profession text not null default '',personality text not null default '',biography text not null default '',portrait_url text check(portrait_url is null or portrait_url like 'https://%'),enabled boolean not null default true,automatic boolean not null default true,unique(channel_id,name));
alter table public.rp_npcs enable row level security;
create policy npc_read on public.rp_npcs for select to authenticated using(true);
create policy npc_staff on public.rp_npcs for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
alter table public.rp_posts add column npc_id uuid references public.rp_npcs(id) on delete set null;
alter table public.rp_posts add column npc_portrait text;
create table public.rp_npc_relations(npc_id uuid references public.rp_npcs(id) on delete cascade,character_id uuid references public.characters(id) on delete cascade,score integer not null default 0 check(score between -100 and 100),notes text not null default '',primary key(npc_id,character_id));
alter table public.rp_npc_relations enable row level security;
create policy npc_rel_staff on public.rp_npc_relations for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create table public.rp_npc_usage(id uuid primary key default gen_random_uuid(),user_id uuid not null,npc_id uuid references public.rp_npcs(id),post_id uuid not null unique,created_at timestamptz not null default now(),status text not null default 'reserved');
alter table public.rp_npc_usage enable row level security;
create policy npc_usage_staff on public.rp_npc_usage for select to authenticated using(public.my_role() in ('admin','master'));
create table public.rp_npc_news(id uuid primary key default gen_random_uuid(),channel_id uuid references public.rp_channels(id),body text not null,created_at timestamptz default now());
alter table public.rp_npc_news enable row level security;
create policy npc_news_staff on public.rp_npc_news for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
insert into public.rp_npcs(channel_id,name,profession,personality,biography) select id,'Ганс Вебер','Бармен','Общительный, осторожный, наблюдательный','43 года. Владелец таверны Троста.' from public.rp_channels where id='a0700000-0000-4000-8000-000000000021';
create function public.npc_reserve(uid uuid,pid uuid,nid uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.rp_posts%rowtype;n public.rp_npcs%rowtype;c public.characters%rowtype;r public.rp_channels%rowtype;j uuid;ctx jsonb;
begin
perform pg_catalog.pg_advisory_xact_lock(550055);
select * into p from public.rp_posts where id=pid and author_id=uid and npc_id is null;
if not found then raise exception 'Пост недоступен';end if;
select * into n from public.rp_npcs where id=nid and enabled and automatic and channel_id=p.channel_id;
if not found or position(lower('@'||n.name) in lower(p.body))=0 then raise exception 'NPC недоступен или не упомянут';end if;
select * into r from public.rp_channels where id=p.channel_id and not closed and not is_category;
if not found then raise exception 'Канал закрыт';end if;
select * into c from public.characters where id=p.character_id and owner_id=uid and status='approved' and life_state='active' and world='Атака титанов';
if not found or (r.faction<>'Общий' and coalesce(c.details->>'faction','')<>r.faction) then raise exception 'Персонаж недоступен';end if;
if exists(select 1 from public.rp_npc_usage where post_id=pid) then raise exception 'Пост уже обработан';end if;
if (select count(*) from public.rp_npc_usage where created_at>now()-interval '24 hours')>=20 or (select count(*) from public.rp_npc_usage where user_id=uid and created_at>now()-interval '24 hours')>=4 or exists(select 1 from public.rp_npc_usage where created_at>now()-interval '30 seconds') then raise exception 'Лимит NPC. Попробуйте позже';end if;
insert into public.rp_npc_usage(user_id,npc_id,post_id) values(uid,nid,pid) returning id into j;
select jsonb_build_object('job',j,'npc',to_jsonb(n),'location',r.name,'description',r.description,'character',jsonb_build_object('name',c.name,'faction',c.details->>'faction','rank',c.details->>'rank','organization',c.details->>'organization'),'message',left(p.body,4000),'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at) from (select character_name,left(body,1000) as body,created_at from public.rp_posts where channel_id=r.id and created_at<=p.created_at order by created_at desc limit 12) h),'[]'::jsonb),'relation',coalesce((select score from public.rp_npc_relations where npc_id=nid and character_id=c.id),0),'news',coalesce((select jsonb_agg(left(x.body,1000)) from (select body from public.rp_npc_news where channel_id=r.id order by created_at desc limit 5)x),'[]'::jsonb)) into ctx;
return ctx;end $$;
revoke all on function public.npc_reserve(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.npc_reserve(uuid,uuid,uuid) to service_role;
create function public.npc_finish(jid uuid,reply text,outcome text) returns void language plpgsql security definer set search_path='' as $$
declare j public.rp_npc_usage%rowtype;n public.rp_npcs%rowtype;
begin
select * into j from public.rp_npc_usage where id=jid and status='reserved' for update;
if not found then raise exception 'Запрос завершён';end if;
select * into n from public.rp_npcs where id=j.npc_id and enabled and automatic;
if not found or not exists(select 1 from public.rp_posts p join public.rp_channels r on r.id=p.channel_id where p.id=j.post_id and p.channel_id=n.channel_id and not r.closed) then update public.rp_npc_usage set status='cancelled' where id=jid;return;end if;
insert into public.rp_posts(channel_id,author_id,character_name,player_name,body,npc_id,npc_portrait) values(n.channel_id,j.user_id,n.name,'NPC · '||outcome,left(trim(reply),12000),n.id,n.portrait_url);
update public.rp_npc_usage set status=outcome where id=jid;
end $$;
revoke all on function public.npc_finish(uuid,text,text) from public,anon,authenticated;
grant execute on function public.npc_finish(uuid,text,text) to service_role;
create function public.npc_manual(nid uuid,message text) returns void language plpgsql security definer set search_path='' as $$
declare n public.rp_npcs%rowtype;
begin
if auth.uid() is null or public.my_role() not in ('admin','master') then raise exception 'Нет доступа';end if;
select * into n from public.rp_npcs where id=nid and enabled;
if not found or exists(select 1 from public.rp_channels where id=n.channel_id and closed) then raise exception 'NPC недоступен';end if;
insert into public.rp_posts(channel_id,author_id,character_name,player_name,body,npc_id,npc_portrait) values(n.channel_id,auth.uid(),n.name,'NPC · мастер',trim(message),n.id,n.portrait_url);
end $$;
revoke all on function public.npc_manual(uuid,text) from public,anon;
grant execute on function public.npc_manual(uuid,text) to authenticated;
create or replace function public.rp_edit(pid uuid,message text) returns void language plpgsql security definer set search_path='' as $$
declare p public.rp_posts%rowtype; staff boolean;
begin
if auth.uid() is null then raise exception 'Войдите в аккаунт';end if;
staff:=public.my_role() in ('admin','master');
select * into p from public.rp_posts where id=pid for update;
if not found or (not staff and (p.author_id<>auth.uid() or p.npc_id is not null)) then raise exception 'Нет доступа';end if;
if not staff and exists(select 1 from public.rp_channels where id=p.channel_id and closed) then raise exception 'Канал закрыт';end if;
if message is null or length(trim(message)) not between 1 and 12000 then raise exception 'Недопустимая длина поста';end if;
update public.rp_posts set body=trim(message),edited_at=now() where id=pid;
end $$;
create function public.rp_send_npc(ch uuid,cid uuid,message text) returns uuid language plpgsql security definer set search_path='' as $npc_send$
declare p uuid;c public.characters%rowtype;r public.rp_channels%rowtype;nick text;
begin
if auth.uid() is null then raise exception 'Войдите в аккаунт';end if;
select * into r from public.rp_channels where id=ch and not closed and not is_category for share;
if not found then raise exception 'Канал недоступен';end if;
select * into c from public.characters where id=cid and owner_id=auth.uid() and world='Атака титанов' and status='approved' and life_state='active';
if not found or (r.faction<>'Общий' and coalesce(c.details->>'faction','')<>r.faction) then raise exception 'Персонаж недоступен';end if;
select coalesce(nullif(trim(raw_user_meta_data->>'display_name'),''),'Игрок '||left(id::text,8)) into nick from auth.users where id=auth.uid();
insert into public.rp_posts(channel_id,character_id,author_id,character_name,player_name,body) values(ch,cid,auth.uid(),c.name,nick,trim(message)) returning id into p;
return p;end $npc_send$;
revoke all on function public.rp_send_npc(uuid,uuid,text) from public,anon;
grant execute on function public.rp_send_npc(uuid,uuid,text) to authenticated;
commit;
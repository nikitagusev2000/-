begin;
create table public.npc_memory(npc_id uuid references public.rp_npcs on delete cascade,character_id uuid references public.characters on delete cascade,memory jsonb not null default '[]',primary key(npc_id,character_id));
alter table public.npc_memory enable row level security;
create policy npc_memory_staff on public.npc_memory for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create table public.npc_private(npc_id uuid primary key references public.rp_npcs on delete cascade,secrets text not null default '',style text not null default '',world_context text not null default '',start_hour int not null default 0 check(start_hour between 0 and 23),end_hour int not null default 24 check(end_hour between 1 and 24));
alter table public.npc_private enable row level security;
create policy npc_private_staff on public.npc_private for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create or replace function public.npc_reserve(uid uuid,pid uuid,nid uuid) returns jsonb language plpgsql security definer set search_path='' as $npc_reserve_auto$
declare p public.rp_posts%rowtype;n public.rp_npcs%rowtype;c public.characters%rowtype;r public.rp_channels%rowtype;j uuid;ctx jsonb;
begin
perform pg_catalog.pg_advisory_xact_lock(550055);
select * into p from public.rp_posts where id=pid and author_id=uid and npc_id is null;
if not found then raise exception 'Пост недоступен';end if;
select * into n from public.rp_npcs where id=nid and enabled and automatic and channel_id=p.channel_id;
if not found then raise exception 'NPC недоступен';end if;
if exists(select 1 from public.npc_private s where s.npc_id=nid and not (case when s.start_hour<s.end_hour then extract(hour from now() at time zone 'UTC')>=s.start_hour and extract(hour from now() at time zone 'UTC')<s.end_hour else extract(hour from now() at time zone 'UTC')>=s.start_hour or extract(hour from now() at time zone 'UTC')<s.end_hour end)) then raise exception 'NPC отдыхает';end if;
if position('@' in p.body)>0 and position(lower('@'||n.name) in lower(p.body))=0 then raise exception 'Упомянут другой NPC';end if;
select * into r from public.rp_channels where id=p.channel_id and not closed and not is_category;
if not found then raise exception 'Канал закрыт';end if;
select * into c from public.characters where id=p.character_id and owner_id=uid and status='approved' and life_state='active' and world='Атака титанов';
if not found or (r.faction<>'Общий' and coalesce(c.details->>'faction','')<>r.faction) then raise exception 'Персонаж недоступен';end if;
if exists(select 1 from public.rp_npc_usage where post_id=pid) then raise exception 'Пост уже обработан';end if;
if (select count(*) from public.rp_npc_usage where created_at>now()-interval '24 hours')>=250 or (select count(*) from public.rp_npc_usage where user_id=uid and created_at>now()-interval '24 hours')>=50 or exists(select 1 from public.rp_npc_usage where created_at>now()-interval '6 seconds') then raise exception 'Лимит NPC. Попробуйте позже';end if;
insert into public.rp_npc_usage(user_id,npc_id,post_id) values(uid,nid,pid) returning id into j;
select jsonb_build_object('job',j,'npc',to_jsonb(n),'location',r.name,'description',r.description,'character',jsonb_build_object('name',c.name,'faction',c.details->>'faction','rank',c.details->>'rank','organization',c.details->>'organization'),'private',coalesce((select to_jsonb(s) from public.npc_private s where s.npc_id=nid),'{}'::jsonb),'memory',coalesce((select memory from public.npc_memory where npc_id=nid and character_id=c.id),'[]'::jsonb),'message',left(p.body,4000),'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at) from (select character_name,left(body,1000) as body,created_at from public.rp_posts where channel_id=r.id and created_at<=p.created_at order by created_at desc limit 12) h),'[]'::jsonb),'relation',coalesce((select score from public.rp_npc_relations where npc_id=nid and character_id=c.id),0),'news',coalesce((select jsonb_agg(left(x.body,1000)) from (select body from public.rp_npc_news where channel_id=r.id order by created_at desc limit 5)x),'[]'::jsonb)) into ctx;
return ctx;end $npc_reserve_auto$;

create function public.npc_remember(jid uuid,summary text,delta int) returns void language plpgsql security definer set search_path='' as $remember$
declare j public.rp_npc_usage%rowtype; cid uuid;
begin
select * into j from public.rp_npc_usage where id=jid and status='reserved' for update;
if not found then return;end if;
select character_id into cid from public.rp_posts where id=j.post_id;
if cid is null then return;end if;
insert into public.npc_memory(npc_id,character_id,memory) values(j.npc_id,cid,jsonb_build_array(left(summary,600))) on conflict(npc_id,character_id) do update set memory=(select jsonb_agg(v order by ord) from (select v,ord from jsonb_array_elements(public.npc_memory.memory||excluded.memory) with ordinality as t(v,ord) order by ord desc limit 30) q);
insert into public.rp_npc_relations(npc_id,character_id,score) values(j.npc_id,cid,greatest(-3,least(3,delta))) on conflict(npc_id,character_id) do update set score=greatest(-100,least(100,public.rp_npc_relations.score+excluded.score));
end $remember$;
revoke all on function public.npc_remember(uuid,text,int) from public,anon,authenticated;
grant execute on function public.npc_remember(uuid,text,int) to service_role;
commit;
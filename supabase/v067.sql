begin;
alter table public.rp_npcs add column health int not null default 100 check(health between 0 and 100);
alter table public.npc_private add column knowledge text not null default '',add column autonomy_minutes int not null default 0 check(autonomy_minutes between 0 and 1440);
create or replace function public.npc_reserve(uid uuid,pid uuid,nid uuid) returns jsonb language plpgsql security definer set search_path='' as $npc_reserve_auto$
declare p public.rp_posts%rowtype;n public.rp_npcs%rowtype;c public.characters%rowtype;r public.rp_channels%rowtype;j uuid;ctx jsonb;
begin
perform pg_catalog.pg_advisory_xact_lock(550055);
select * into p from public.rp_posts where id=pid and author_id=uid and npc_id is null;
if not found or not public.rp_access(p.channel_id,uid) then raise exception 'Пост недоступен';end if;
select * into n from public.rp_npcs where id=nid and enabled and automatic and channel_id=p.channel_id and health>0;
if not found then raise exception 'NPC недоступен';end if;
if exists(select 1 from public.npc_private s where s.npc_id=nid and not (case when s.start_hour<s.end_hour then (select hour from public.rpn_clock where id=1)>=s.start_hour and (select hour from public.rpn_clock where id=1)<s.end_hour else (select hour from public.rpn_clock where id=1)>=s.start_hour or (select hour from public.rpn_clock where id=1)<s.end_hour end)) then raise exception 'NPC отдыхает';end if;
if position('@' in p.body)>0 and position(lower('@'||n.name) in lower(p.body))=0 then raise exception 'Упомянут другой NPC';end if;
select * into r from public.rp_channels where id=p.channel_id and not closed and not is_category;
if not found then raise exception 'Канал закрыт';end if;
select * into c from public.characters where id=p.character_id and owner_id=uid and status='approved' and life_state='active' and world='Атака титанов';
if not found or (r.faction<>'Общий' and coalesce(c.details->>'faction','')<>r.faction) then raise exception 'Персонаж недоступен';end if;
if exists(select 1 from public.rp_npc_usage where post_id=pid) then raise exception 'Пост уже обработан';end if;
if (select count(*) from public.rp_npc_usage where created_at>now()-interval '24 hours')>=250 or (select count(*) from public.rp_npc_usage where user_id=uid and created_at>now()-interval '24 hours')>=50 or exists(select 1 from public.rp_npc_usage where created_at>now()-interval '6 seconds') then raise exception 'Лимит NPC. Попробуйте позже';end if;
insert into public.rp_npc_usage(user_id,npc_id,post_id) values(uid,nid,pid) returning id into j;
select jsonb_build_object('job',j,'npc',to_jsonb(n),'location',r.name,'description',r.description,'character',jsonb_build_object('name',c.name,'faction',c.details->>'faction','rank',c.details->>'rank','organization',c.details->>'organization'),'private',coalesce((select to_jsonb(s) from public.npc_private s where s.npc_id=nid),'{}'::jsonb),'memory',coalesce((select memory from public.npc_memory where npc_id=nid and character_id=c.id),'[]'::jsonb),'trade_goods',coalesce((select jsonb_agg(jsonb_build_object('name',g.name,'price',g.price,'sell_price',g.sell_price,'stock',g.stock)) from public.rpn_goods g where g.npc_id=nid),'[]'::jsonb),'trust',coalesce((select trust from public.rp_npc_relations where npc_id=nid and character_id=c.id),0),'fear',coalesce((select fear from public.rp_npc_relations where npc_id=nid and character_id=c.id),0),'message',left(p.body,4000),'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at) from (select character_name,left(body,1000) as body,created_at from public.rp_posts where channel_id=r.id and created_at<=p.created_at order by created_at desc limit 12) h),'[]'::jsonb),'relation',coalesce((select score from public.rp_npc_relations where npc_id=nid and character_id=c.id),0),'news',coalesce((select jsonb_agg(left(x.body,1000)) from (select body from public.rp_npc_news where channel_id=r.id order by created_at desc limit 5)x),'[]'::jsonb)) into ctx;
return ctx || jsonb_build_object('world',jsonb_build_object('moscow_time',now() at time zone 'Europe/Moscow','calendar',(select game_date+case when running then (now() at time zone 'Europe/Moscow')::date-anchor_date else 0 end from public.rpn_calendar where id=1),'season',(select season from public.rpn_climate where id=1),'weather',(with recursive parents as (select id,parent_id,0 depth,array[id] seen from public.rp_channels where id=r.id union all select a.id,a.parent_id,b.depth+1,b.seen||a.id from public.rp_channels a join parents b on a.id=b.parent_id where not a.id=any(b.seen)) select jsonb_build_object('condition',w.condition,'temperature',w.temperature) from parents join public.rpn_weather w on w.channel_id=parents.id order by depth limit 1),'events',coalesce((select jsonb_agg(to_jsonb(x)) from (select title,left(body,1000) body,kind from public.rpn_world_news where faction in ('Общий',r.faction) order by created_at desc limit 5)x),'[]'::jsonb)));end $npc_reserve_auto$;



commit;
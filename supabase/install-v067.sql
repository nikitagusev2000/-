begin;

-- v067.sql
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





-- v067b.sql
create table public.npc_links(npc_id uuid references public.rp_npcs on delete cascade,other_id uuid references public.rp_npcs on delete cascade,kind text not null check(kind in ('Семья','Друг','Коллега','Соперник','Враг')),primary key(npc_id,other_id),check(npc_id<>other_id));
create table public.npc_rumors(id uuid primary key default gen_random_uuid(),body text not null check(length(body) between 1 and 1000),created_at timestamptz not null default now());
create table public.npc_rumor_known(npc_id uuid references public.rp_npcs on delete cascade,rumor_id uuid references public.npc_rumors on delete cascade,learned_at timestamptz not null default now(),primary key(npc_id,rumor_id));
alter table public.npc_links enable row level security;
alter table public.npc_rumors enable row level security;
alter table public.npc_rumor_known enable row level security;
create policy links_staff on public.npc_links for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create policy rumors_staff on public.npc_rumors for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create policy known_staff on public.npc_rumor_known for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
alter table public.npc_private add column last_autonomy timestamptz;
create function public.npc_social_tick() returns void language plpgsql security definer set search_path='' as $tick$
declare n record;
begin
perform pg_catalog.pg_advisory_xact_lock(670067);
for n in select p.npc_id from public.npc_private p join public.rp_npcs a on a.id=p.npc_id join public.rp_channels c on c.id=a.channel_id where p.autonomy_minutes>0 and a.enabled and a.health>0 and not c.closed and not c.is_category and (p.last_autonomy is null or p.last_autonomy+make_interval(mins=>p.autonomy_minutes)<=now()) order by p.last_autonomy nulls first limit 50 loop
insert into public.npc_rumor_known(npc_id,rumor_id)
select l.other_id,k.rumor_id from public.npc_links l join public.npc_rumor_known k on k.npc_id=l.npc_id join public.rp_npcs a on a.id=l.npc_id join public.rp_npcs b on b.id=l.other_id join public.rp_channels c on c.id=a.channel_id join public.rp_channels d on d.id=b.channel_id where l.npc_id=n.npc_id and l.kind in ('Семья','Друг','Коллега') and b.enabled and b.health>0 and c.faction=d.faction and not d.closed and not d.is_category and k.learned_at<now()-interval '5 minutes' and not exists(select 1 from public.npc_rumor_known z where z.npc_id=l.other_id and z.rumor_id=k.rumor_id) order by k.learned_at limit 3 on conflict do nothing;
update public.npc_private set last_autonomy=now() where npc_id=n.npc_id;
end loop;
end $tick$;
revoke all on function public.npc_social_tick() from public,anon,authenticated;
grant execute on function public.npc_social_tick() to service_role;
create function public.npc_finish_memory(jid uuid,reply text,outcome text,summary text,delta int,trust_delta int,fear_delta int) returns void language plpgsql security definer set search_path='' as $finish$
declare j public.rp_npc_usage%rowtype; n public.rp_npcs%rowtype;
begin
select * into j from public.rp_npc_usage where id=jid and status='reserved' for update;
if not found then raise exception 'Запрос завершён';end if;
select * into n from public.rp_npcs where id=j.npc_id and enabled and automatic and health>0;
if not found or not exists(select 1 from public.rp_posts p join public.rp_channels c on c.id=p.channel_id join public.characters a on a.id=p.character_id where p.id=j.post_id and p.channel_id=n.channel_id and not c.closed and a.status='approved' and a.life_state='active' and public.rp_access(c.id,j.user_id)) then update public.rp_npc_usage set status='cancelled' where id=jid;return;end if;
if outcome='ИИ' and length(trim(summary))>0 then perform public.npc_remember(jid,summary,delta);perform public.npc_relationship_update(jid,trust_delta,fear_delta);end if;
perform public.npc_finish(jid,reply,outcome);
if not exists(select 1 from public.rp_npc_usage where id=jid and status=outcome) then raise exception 'Ответ отменён';end if;
end $finish$;
revoke all on function public.npc_finish_memory(uuid,text,text,text,int,int,int) from public,anon,authenticated;
grant execute on function public.npc_finish_memory(uuid,text,text,text,int,int,int) to service_role;


-- v067c.sql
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
return ctx || jsonb_build_object('rumors',coalesce((select jsonb_agg(x.body) from (select a.body from public.npc_rumor_known k join public.npc_rumors a on a.id=k.rumor_id where k.npc_id=nid order by k.learned_at desc limit 10)x),'[]'::jsonb),'links',coalesce((select jsonb_agg(jsonb_build_object('name',b.name,'kind',l.kind)) from public.npc_links l join public.rp_npcs b on b.id=l.other_id where l.npc_id=nid),'[]'::jsonb)) || jsonb_build_object('world',jsonb_build_object('moscow_time',now() at time zone 'Europe/Moscow','calendar',(select game_date+case when running then (now() at time zone 'Europe/Moscow')::date-anchor_date else 0 end from public.rpn_calendar where id=1),'season',(select season from public.rpn_climate where id=1),'weather',(with recursive parents as (select id,parent_id,0 depth,array[id] seen from public.rp_channels where id=r.id union all select a.id,a.parent_id,b.depth+1,b.seen||a.id from public.rp_channels a join parents b on a.id=b.parent_id where not a.id=any(b.seen)) select jsonb_build_object('condition',w.condition,'temperature',w.temperature) from parents join public.rpn_weather w on w.channel_id=parents.id order by depth limit 1),'events',coalesce((select jsonb_agg(to_jsonb(x)) from (select title,left(body,1000) body,kind from public.rpn_world_news where faction in ('Общий',r.faction) order by created_at desc limit 5)x),'[]'::jsonb)));end $npc_reserve_auto$;






-- v067d.sql
create table public.npc_quests(id uuid primary key default gen_random_uuid(),npc_id uuid not null references public.rp_npcs on delete restrict,title text not null check(length(title) between 1 and 200),body text not null check(length(body) between 1 and 4000),destination_id uuid references public.rp_channels on delete restrict,reward int not null default 0 check(reward between 0 and 1000000),goods_id uuid references public.rpn_goods on delete restrict,quantity int not null default 0 check(quantity between 0 and 1000),reputation int not null default 0 check(reputation between 0 and 20),enabled boolean not null default true,check((goods_id is null and quantity=0) or (goods_id is not null and quantity>0)));
create table public.npc_quest_log(quest_id uuid references public.npc_quests on delete restrict,character_id uuid references public.characters on delete cascade,status text not null default 'active' check(status in ('active','completed','failed')),accepted_at timestamptz not null default now(),completed_at timestamptz,primary key(quest_id,character_id));
create table public.npc_reputation(character_id uuid references public.characters on delete cascade,faction text check(faction in ('Парадиз','Марли')),score int not null default 0 check(score between -100 and 100),primary key(character_id,faction));
create table public.npc_companions(npc_id uuid primary key references public.rp_npcs on delete cascade,character_id uuid not null references public.characters on delete cascade,assigned_at timestamptz not null default now());
alter table public.npc_quests enable row level security;
alter table public.npc_quest_log enable row level security;
alter table public.npc_reputation enable row level security;
alter table public.npc_companions enable row level security;
create policy quests_staff on public.npc_quests for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create policy quests_read on public.npc_quests for select to authenticated using(exists(select 1 from public.rp_npcs n join public.rp_channels r on r.id=n.channel_id join public.characters c on c.owner_id=auth.uid() where n.id=npc_id and c.world='Атака титанов' and c.status='approved' and c.life_state='active' and (r.faction='Общий' or r.faction=c.details->>'faction') and public.rp_visible(r.id)));
create policy quest_log_read on public.npc_quest_log for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy reputation_read on public.npc_reputation for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy companions_read on public.npc_companions for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy companions_staff on public.npc_companions for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create function public.npc_quest_action(qid uuid,cid uuid,action text) returns void language plpgsql security definer set search_path='' as $q$
declare q public.npc_quests%rowtype;c public.characters%rowtype;n public.rp_npcs%rowtype;l public.npc_quest_log%rowtype;f text;
begin
if auth.uid() is null then raise exception 'Войдите';end if;
perform pg_catalog.pg_advisory_xact_lock(600060);
select * into c from public.characters where id=cid and world='Атака титанов' and status='approved' and life_state='active';
if not found then raise exception 'Персонаж недоступен';end if;
select * into q from public.npc_quests where id=qid for share;
if not found then raise exception 'Задание отсутствует';end if;
select * into n from public.rp_npcs where id=q.npc_id;
f:=c.details->>'faction';
if action='accept' then
if c.owner_id<>auth.uid() or not q.enabled or not n.enabled or n.health=0 or not public.rp_visible(n.channel_id) or not public.rpn_character_access(n.channel_id,cid) or not exists(select 1 from public.rp_channels r join public.rpn_locations loc on loc.channel_id=r.id where r.id=n.channel_id and loc.character_id=cid and loc.destination_id is null and not r.closed and (r.faction='Общий' or r.faction=f)) then raise exception 'Задание недоступно';end if;
insert into public.npc_quest_log(quest_id,character_id) values(qid,cid);
elsif action in ('complete','fail') then
if public.my_role() not in ('admin','master') then raise exception 'Требуется подтверждение мастера';end if;
select * into l from public.npc_quest_log where quest_id=qid and character_id=cid and status='active' for update;
if not found then raise exception 'Задание уже закрыто или не принято';end if;
if action='complete' then
if q.destination_id is not null and not exists(select 1 from public.rpn_locations where character_id=cid and channel_id=q.destination_id and destination_id is null) then raise exception 'Персонаж не достиг цели';end if;
if q.reward>0 then
insert into public.rpn_wallets(character_id) values(cid) on conflict do nothing;
update public.rpn_wallets set balance=balance+q.reward where character_id=cid;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,q.reward,'Задание: '||q.title);
end if;
if q.quantity>0 then
insert into public.rpn_bag(character_id,goods_id,quantity) values(cid,q.goods_id,q.quantity) on conflict(character_id,goods_id) do update set quantity=public.rpn_bag.quantity+excluded.quantity;
end if;
if f in ('Парадиз','Марли') then insert into public.npc_reputation values(cid,f,q.reputation) on conflict(character_id,faction) do update set score=least(100,public.npc_reputation.score+excluded.score);end if;
end if;
update public.npc_quest_log set status=case when action='complete' then 'completed' else 'failed' end,completed_at=now() where quest_id=qid and character_id=cid;
else raise exception 'Неизвестное действие';end if;
end $q$;
revoke all on function public.npc_quest_action(uuid,uuid,text) from public,anon;
grant execute on function public.npc_quest_action(uuid,uuid,text) to authenticated;


-- v067e.sql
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
return ctx || jsonb_build_object('quests',coalesce((select jsonb_agg(to_jsonb(x)) from (select q.title,q.body,q.reward,q.reputation from public.npc_quests q where q.npc_id=nid and q.enabled and not exists(select 1 from public.npc_quest_log l where l.quest_id=q.id and l.character_id=c.id) limit 10)x),'[]'::jsonb)) || jsonb_build_object('rumors',coalesce((select jsonb_agg(x.body) from (select a.body from public.npc_rumor_known k join public.npc_rumors a on a.id=k.rumor_id where k.npc_id=nid order by k.learned_at desc limit 10)x),'[]'::jsonb),'links',coalesce((select jsonb_agg(jsonb_build_object('name',b.name,'kind',l.kind)) from public.npc_links l join public.rp_npcs b on b.id=l.other_id where l.npc_id=nid),'[]'::jsonb)) || jsonb_build_object('world',jsonb_build_object('moscow_time',now() at time zone 'Europe/Moscow','calendar',(select game_date+case when running then (now() at time zone 'Europe/Moscow')::date-anchor_date else 0 end from public.rpn_calendar where id=1),'season',(select season from public.rpn_climate where id=1),'weather',(with recursive parents as (select id,parent_id,0 depth,array[id] seen from public.rp_channels where id=r.id union all select a.id,a.parent_id,b.depth+1,b.seen||a.id from public.rp_channels a join parents b on a.id=b.parent_id where not a.id=any(b.seen)) select jsonb_build_object('condition',w.condition,'temperature',w.temperature) from parents join public.rpn_weather w on w.channel_id=parents.id order by depth limit 1),'events',coalesce((select jsonb_agg(to_jsonb(x)) from (select title,left(body,1000) body,kind from public.rpn_world_news where faction in ('Общий',r.faction) order by created_at desc limit 5)x),'[]'::jsonb)));end $npc_reserve_auto$;






-- v067f.sql
alter table public.npc_quest_log add column snapshot jsonb;
update public.npc_quest_log l set snapshot=to_jsonb(q) from public.npc_quests q where q.id=l.quest_id;
alter table public.npc_quest_log alter column snapshot set not null;
create or replace function public.npc_quest_action(qid uuid,cid uuid,action text) returns void language plpgsql security definer set search_path='' as $q$
declare q public.npc_quests%rowtype;c public.characters%rowtype;n public.rp_npcs%rowtype;l public.npc_quest_log%rowtype;f text;
begin
if auth.uid() is null then raise exception 'Войдите';end if;
perform pg_catalog.pg_advisory_xact_lock(600060);
select * into c from public.characters where id=cid and world='Атака титанов' and status='approved' and life_state='active';
if not found then raise exception 'Персонаж недоступен';end if;
select * into q from public.npc_quests where id=qid for share;
if not found then raise exception 'Задание отсутствует';end if;
select * into n from public.rp_npcs where id=q.npc_id;
f:=c.details->>'faction';
if action='accept' then
if c.owner_id<>auth.uid() or not q.enabled or not n.enabled or n.health=0 or not public.rp_visible(n.channel_id) or not public.rpn_character_access(n.channel_id,cid) or not exists(select 1 from public.rp_channels r join public.rpn_locations loc on loc.channel_id=r.id where r.id=n.channel_id and loc.character_id=cid and loc.destination_id is null and not r.closed and (r.faction='Общий' or r.faction=f)) then raise exception 'Задание недоступно';end if;
insert into public.npc_quest_log(quest_id,character_id,snapshot) values(qid,cid,to_jsonb(q));
elsif action in ('complete','fail') then
if public.my_role() not in ('admin','master') then raise exception 'Требуется подтверждение мастера';end if;
select * into l from public.npc_quest_log where quest_id=qid and character_id=cid and status='active' for update;
if not found then raise exception 'Задание уже закрыто или не принято';end if;
q:=jsonb_populate_record(null::public.npc_quests,l.snapshot);
if action='complete' then
if q.destination_id is not null and not exists(select 1 from public.rpn_locations where character_id=cid and channel_id=q.destination_id and destination_id is null) then raise exception 'Персонаж не достиг цели';end if;
if q.reward>0 then
insert into public.rpn_wallets(character_id) values(cid) on conflict do nothing;
update public.rpn_wallets set balance=balance+q.reward where character_id=cid;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,q.reward,'Задание: '||q.title);
end if;
if q.quantity>0 then
insert into public.rpn_bag(character_id,goods_id,quantity) values(cid,q.goods_id,q.quantity) on conflict(character_id,goods_id) do update set quantity=public.rpn_bag.quantity+excluded.quantity;
end if;
if f in ('Парадиз','Марли') then insert into public.npc_reputation values(cid,f,q.reputation) on conflict(character_id,faction) do update set score=least(100,public.npc_reputation.score+excluded.score);end if;
end if;
update public.npc_quest_log set status=case when action='complete' then 'completed' else 'failed' end,completed_at=now() where quest_id=qid and character_id=cid;
else raise exception 'Неизвестное действие';end if;
end $q$;

create or replace function public.rpn_economy(cid uuid,operation text,amount int,target uuid default null,reason text default '') returns void language plpgsql security definer set search_path='' as $economy$
declare c public.characters%rowtype;g public.rpn_goods%rowtype;cost bigint; bal bigint;
begin
if auth.uid() is null or amount is null or amount not between 1 and 1000000 then raise exception 'Недопустимая операция';end if;
perform pg_catalog.pg_advisory_xact_lock(600060);
select * into c from public.characters where id=cid and world='Атака титанов' and status='approved' and life_state='active';
if not found then raise exception 'Персонаж недоступен';end if;
if operation='credit' then
if public.my_role()<>'admin' then raise exception 'Нет доступа';end if;
if length(trim(reason))=0 then raise exception 'Укажите основание';end if;
else
if c.owner_id<>auth.uid() then raise exception 'Нет доступа';end if;
end if;
insert into public.rpn_wallets(character_id) values(cid) on conflict do nothing;
select balance into bal from public.rpn_wallets where character_id=cid for update;
if operation='credit' then
update public.rpn_wallets set balance=balance+amount where character_id=cid;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,amount,left(reason,300));
elsif operation='transfer' then
if target is null or target=cid or not exists(select 1 from public.characters where id=target and world=c.world and status='approved' and life_state='active' and campaign_id is not distinct from c.campaign_id and details->>'faction'=c.details->>'faction') then raise exception 'Получатель недоступен';end if;
if bal<amount then raise exception 'Недостаточно монет';end if;
insert into public.rpn_wallets(character_id) values(target) on conflict do nothing;
update public.rpn_wallets set balance=balance-amount where character_id=cid;
update public.rpn_wallets set balance=balance+amount where character_id=target;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,-amount,'Перевод: '||target::text),(target,amount,'Перевод от: '||cid::text);
elsif operation in ('buy','sell') then
select * into g from public.rpn_goods where id=target for update;
if not found or not exists(select 1 from public.rp_npcs n join public.rp_channels r on r.id=n.channel_id where n.id=g.npc_id and public.rp_visible(r.id) and n.enabled and n.health>0 and not r.closed and (r.faction='Общий' or r.faction=c.details->>'faction')) then raise exception 'Торговец недоступен';end if;
if operation='buy' then
cost:=g.price::bigint*amount;
if g.stock<amount or bal<cost then raise exception 'Недостаточно товара или монет';end if;
update public.rpn_goods set stock=stock-amount where id=g.id;
insert into public.rpn_bag(character_id,goods_id,quantity) values(cid,g.id,amount) on conflict(character_id,goods_id) do update set quantity=public.rpn_bag.quantity+excluded.quantity;
update public.rpn_wallets set balance=balance-cost where character_id=cid;
else
cost:=-g.sell_price::bigint*amount;
update public.rpn_bag set quantity=quantity-amount where character_id=cid and goods_id=g.id and quantity>=amount;
if not found then raise exception 'Недостаточно предметов';end if;
update public.rpn_goods set stock=stock+amount where id=g.id;
update public.rpn_wallets set balance=balance-cost where character_id=cid;
end if;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,-cost,(case when operation='buy' then 'Покупка: ' else 'Продажа: ' end)||g.name||' × '||amount);
else raise exception 'Неизвестная операция';end if;
end $economy$;



create function public.npc_companion_guard() returns trigger language plpgsql security definer set search_path='' as $g$
begin
if not exists(select 1 from public.rp_npcs n join public.rp_channels r on r.id=n.channel_id join public.characters c on c.id=new.character_id where n.id=new.npc_id and n.enabled and n.health>0 and c.world='Атака титанов' and c.status='approved' and c.life_state='active' and (r.faction='Общий' or r.faction=c.details->>'faction') and public.rpn_character_access(r.id,c.id)) then raise exception 'Компаньон недоступен персонажу';end if;
return new;
end $g$;
create trigger npc_companion_guard before insert or update on public.npc_companions for each row execute function public.npc_companion_guard();
create function public.npc_death_guard() returns trigger language plpgsql security definer set search_path='' as $g$
begin
if new.health=0 then new.enabled=false;new.automatic=false;delete from public.npc_companions where npc_id=new.id;end if;
return new;
end $g$;
create trigger npc_death_guard before update of health,enabled,automatic on public.rp_npcs for each row execute function public.npc_death_guard();


-- v067g.sql
create function public.npc_follow() returns void language plpgsql security definer set search_path='' as $f$
declare a record;
begin
for a in select n.id,l.channel_id from public.npc_companions cp join public.rp_npcs n on n.id=cp.npc_id join public.characters c on c.id=cp.character_id join public.rpn_locations l on l.character_id=c.id join public.rp_channels d on d.id=l.channel_id join public.rp_channels o on o.id=n.channel_id where n.enabled and n.health>0 and c.status='approved' and c.life_state='active' and l.destination_id is null and n.channel_id<>l.channel_id and not d.closed and not d.is_category and d.unit_id is null and o.faction=d.faction and (d.faction='Общий' or d.faction=c.details->>'faction') and public.rpn_character_access(d.id,c.id) and not exists(with recursive ancestors as (select id,parent_id,unit_id,array[id] seen from public.rp_channels where id=d.id union all select p.id,p.parent_id,p.unit_id,a.seen||p.id from public.rp_channels p join ancestors a on p.id=a.parent_id where not p.id=any(a.seen)) select 1 from ancestors where unit_id is not null) loop
begin update public.rp_npcs set channel_id=a.channel_id where id=a.id;exception when unique_violation then null;end;
end loop;
end $f$;
revoke all on function public.npc_follow() from public,anon,authenticated;
grant execute on function public.npc_follow() to service_role;
create or replace function public.rpn_tick() returns void language plpgsql security definer set search_path='' as $tick$
declare k public.rpn_clock%rowtype; steps int; r record; period_date date:=date_trunc('week',now() at time zone 'UTC')::date;
begin
perform pg_catalog.pg_advisory_xact_lock(600060);
select * into k from public.rpn_clock where id=1 for update;
update public.rpn_clock set hour=extract(hour from now() at time zone 'Europe/Moscow')::int,last_tick=now(),running=false where id=1 returning * into k;
begin update public.rp_npcs n set channel_id=case when (case when s.start_hour<s.end_hour then k.hour>=s.start_hour and k.hour<s.end_hour else k.hour>=s.start_hour or k.hour<s.end_hour end) then s.work_channel_id else s.rest_channel_id end from public.npc_private s where s.npc_id=n.id and n.enabled and n.health>0 and not exists(select 1 from public.npc_companions cp where cp.npc_id=n.id) and s.work_channel_id is not null and s.rest_channel_id is not null and exists(select 1 from public.rp_channels a join public.rp_channels b on b.id=s.rest_channel_id where a.id=s.work_channel_id and a.faction=b.faction and not a.is_category and not b.is_category and not a.closed and not b.closed); exception when unique_violation then null; end;
perform public.rpn_arrivals();
perform public.npc_follow();
for r in select c.id,p.amount from public.aot_members m join public.characters c on c.id=m.character_id join public.rpn_pay_rates p on p.unit_id=m.unit_id and p.rank=m.rank where c.status='approved' and c.life_state='active' and c.world='Атака титанов' loop
insert into public.rpn_wallets(character_id) values(r.id) on conflict do nothing;
if (select balance from public.rpn_wallets where character_id=r.id)+r.amount<=1000000000 then
insert into public.rpn_payments values(r.id,period_date) on conflict do nothing;
if found then update public.rpn_wallets set balance=balance+r.amount where character_id=r.id;insert into public.rpn_money_log(character_id,amount,reason) values(r.id,r.amount,'Автоматическая зарплата за неделю '||period_date);end if;
end if;
end loop;
end $tick$;
revoke all on function public.rpn_tick() from public,anon,authenticated;
grant execute on function public.rpn_tick() to service_role;




-- v067h.sql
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
return ctx || jsonb_build_object('reputation',coalesce((select score from public.npc_reputation where character_id=c.id and faction=c.details->>'faction'),0)) || jsonb_build_object('quests',coalesce((select jsonb_agg(to_jsonb(x)) from (select q.title,q.body,q.reward,q.reputation from public.npc_quests q where q.npc_id=nid and q.enabled and not exists(select 1 from public.npc_quest_log l where l.quest_id=q.id and l.character_id=c.id) limit 10)x),'[]'::jsonb)) || jsonb_build_object('rumors',coalesce((select jsonb_agg(x.body) from (select a.body from public.npc_rumor_known k join public.npc_rumors a on a.id=k.rumor_id where k.npc_id=nid order by k.learned_at desc limit 10)x),'[]'::jsonb),'links',coalesce((select jsonb_agg(jsonb_build_object('name',b.name,'kind',l.kind)) from public.npc_links l join public.rp_npcs b on b.id=l.other_id where l.npc_id=nid),'[]'::jsonb)) || jsonb_build_object('world',jsonb_build_object('moscow_time',now() at time zone 'Europe/Moscow','calendar',(select game_date+case when running then (now() at time zone 'Europe/Moscow')::date-anchor_date else 0 end from public.rpn_calendar where id=1),'season',(select season from public.rpn_climate where id=1),'weather',(with recursive parents as (select id,parent_id,0 depth,array[id] seen from public.rp_channels where id=r.id union all select a.id,a.parent_id,b.depth+1,b.seen||a.id from public.rp_channels a join parents b on a.id=b.parent_id where not a.id=any(b.seen)) select jsonb_build_object('condition',w.condition,'temperature',w.temperature) from parents join public.rpn_weather w on w.channel_id=parents.id order by depth limit 1),'events',coalesce((select jsonb_agg(to_jsonb(x)) from (select title,left(body,1000) body,kind from public.rpn_world_news where faction in ('Общий',r.faction) order by created_at desc limit 5)x),'[]'::jsonb)));end $npc_reserve_auto$;






-- v067i.sql
create table public.npc_social_events(id uuid primary key default gen_random_uuid(),npc_id uuid not null references public.rp_npcs on delete cascade,other_id uuid not null references public.rp_npcs on delete cascade,channel_id uuid not null references public.rp_channels on delete cascade,body text not null,created_at timestamptz not null default now());
alter table public.npc_social_events enable row level security;
create policy social_events_read on public.npc_social_events for select to authenticated using(public.rp_visible(channel_id));
create index npc_social_events_channel_time on public.npc_social_events(channel_id,created_at desc);
create function public.npc_dialogue_tick() returns void language plpgsql security definer set search_path='' as $t$
declare a record;
begin
perform pg_catalog.pg_advisory_xact_lock(670068);
for a in select n.id,n.name,b.id other_id,b.name other_name,n.channel_id,l.kind from public.npc_links l join public.rp_npcs n on n.id=l.npc_id join public.rp_npcs b on b.id=l.other_id join public.npc_private p on p.npc_id=n.id join public.rp_channels c on c.id=n.channel_id where n.enabled and b.enabled and n.health>0 and b.health>0 and n.channel_id=b.channel_id and not c.closed and not c.is_category and p.autonomy_minutes>0 and not exists(select 1 from public.npc_social_events e where e.npc_id=n.id and e.created_at>now()-make_interval(mins=>p.autonomy_minutes)) order by n.id,b.id limit 10 loop
if not exists(select 1 from public.npc_social_events e where e.npc_id=a.id and e.created_at>now()-interval '5 minutes') then
insert into public.npc_social_events(npc_id,other_id,channel_id,body) values(a.id,a.other_id,a.channel_id,case when a.kind in ('Враг','Соперник') then a.name||' и '||a.other_name||' обменялись напряжёнными замечаниями.' else a.name||' и '||a.other_name||' ненадолго остановились, чтобы поговорить.' end);
end if;
end loop;
delete from public.npc_social_events where created_at<now()-interval '30 days';
end $t$;
revoke all on function public.npc_dialogue_tick() from public,anon,authenticated;
grant execute on function public.npc_dialogue_tick() to service_role;
create function public.npc_v067_ready() returns boolean language sql stable as 'select true';
revoke all on function public.npc_v067_ready() from public,anon;
grant execute on function public.npc_v067_ready() to authenticated;

commit;

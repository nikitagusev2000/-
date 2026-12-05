begin;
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
commit;
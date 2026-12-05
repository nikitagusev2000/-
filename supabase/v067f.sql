begin;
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
commit;
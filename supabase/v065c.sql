begin;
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
if not found or not exists(select 1 from public.rp_npcs n join public.rp_channels r on r.id=n.channel_id where n.id=g.npc_id and public.rp_visible(r.id) and n.enabled and not r.closed and (r.faction='Общий' or r.faction=c.details->>'faction')) then raise exception 'Торговец недоступен';end if;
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


create or replace function public.npc_reserve(uid uuid,pid uuid,nid uuid) returns jsonb language plpgsql security definer set search_path='' as $npc_reserve_auto$
declare p public.rp_posts%rowtype;n public.rp_npcs%rowtype;c public.characters%rowtype;r public.rp_channels%rowtype;j uuid;ctx jsonb;
begin
perform pg_catalog.pg_advisory_xact_lock(550055);
select * into p from public.rp_posts where id=pid and author_id=uid and npc_id is null;
if not found or not public.rp_access(p.channel_id,uid) then raise exception 'Пост недоступен';end if;
select * into n from public.rp_npcs where id=nid and enabled and automatic and channel_id=p.channel_id;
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
return ctx;end $npc_reserve_auto$;


create policy rp_goods_private on public.rpn_goods as restrictive for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.rp_npcs n where n.id=npc_id and public.rp_visible(n.channel_id)));
create policy rp_relations_private on public.rp_npc_relations as restrictive for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.rp_npcs n where n.id=npc_id and public.rp_visible(n.channel_id)));
commit;
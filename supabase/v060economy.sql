begin;
create table public.rpn_wallets(character_id uuid primary key references public.characters on delete cascade,balance bigint not null default 0 check(balance between 0 and 1000000000));
create table public.rpn_goods(id uuid primary key default gen_random_uuid(),npc_id uuid not null references public.rp_npcs,name text not null,price int not null check(price between 1 and 1000000),stock int not null check(stock between 0 and 1000000));
create table public.rpn_bag(character_id uuid references public.characters on delete cascade,goods_id uuid references public.rpn_goods,quantity int not null check(quantity>=0),primary key(character_id,goods_id));
create table public.rpn_money_log(id uuid primary key default gen_random_uuid(),character_id uuid references public.characters on delete set null,amount bigint not null,reason text not null,created_at timestamptz default now());
alter table public.rpn_wallets enable row level security;
alter table public.rpn_goods enable row level security;
alter table public.rpn_bag enable row level security;
alter table public.rpn_money_log enable row level security;
create policy wallet_read on public.rpn_wallets for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy bag_read on public.rpn_bag for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy money_read on public.rpn_money_log for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy goods_read on public.rpn_goods for select to authenticated using(true);
create policy goods_staff on public.rpn_goods for all to authenticated using(public.my_role()='admin') with check(public.my_role()='admin');
create function public.rpn_economy(cid uuid,operation text,amount int,target uuid default null,reason text default '') returns void language plpgsql security definer set search_path='' as $economy$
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
if not found or not exists(select 1 from public.rp_npcs n join public.rp_channels r on r.id=n.channel_id where n.id=g.npc_id and n.enabled and not r.closed and (r.faction='Общий' or r.faction=c.details->>'faction')) then raise exception 'Торговец недоступен';end if;
if operation='buy' then
cost:=g.price::bigint*amount;
if g.stock<amount or bal<cost then raise exception 'Недостаточно товара или монет';end if;
update public.rpn_goods set stock=stock-amount where id=g.id;
insert into public.rpn_bag(character_id,goods_id,quantity) values(cid,g.id,amount) on conflict(character_id,goods_id) do update set quantity=public.rpn_bag.quantity+excluded.quantity;
update public.rpn_wallets set balance=balance-cost where character_id=cid;
else
cost:=-greatest(1,g.price/2)::bigint*amount;
update public.rpn_bag set quantity=quantity-amount where character_id=cid and goods_id=g.id and quantity>=amount;
if not found then raise exception 'Недостаточно предметов';end if;
update public.rpn_goods set stock=stock+amount where id=g.id;
update public.rpn_wallets set balance=balance-cost where character_id=cid;
end if;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,-cost,(case when operation='buy' then 'Покупка: ' else 'Продажа: ' end)||g.name||' × '||amount);
else raise exception 'Неизвестная операция';end if;
end $economy$;
revoke all on function public.rpn_economy(uuid,text,int,uuid,text) from public,anon;
grant execute on function public.rpn_economy(uuid,text,int,uuid,text) to authenticated;
commit;
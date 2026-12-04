begin;
alter table public.rpn_goods add column sell_price int;
update public.rpn_goods set sell_price=greatest(1,price/2);
alter table public.rpn_goods alter column sell_price set not null;
alter table public.rpn_goods add constraint goods_sell_price check(sell_price between 0 and price);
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
if not found or not exists(select 1 from public.rp_npcs n join public.rp_channels r on r.id=n.channel_id where n.id=g.npc_id and n.enabled and not r.closed and (r.faction='Общий' or r.faction=c.details->>'faction')) then raise exception 'Торговец недоступен';end if;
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

create table public.rpn_pay_rates(unit_id uuid references public.aot_units on delete cascade,rank text,amount int not null check(amount between 1 and 1000000),primary key(unit_id,rank));
create table public.rpn_payments(character_id uuid references public.characters on delete cascade,period date,primary key(character_id,period));
alter table public.rpn_pay_rates enable row level security;
alter table public.rpn_payments enable row level security;
create policy pay_admin on public.rpn_pay_rates for all to authenticated using(public.my_role()='admin') with check(public.my_role()='admin');
create function public.rpn_payroll() returns int language plpgsql security definer set search_path='' as $pay$
declare r record;n int:=0;period_date date:=date_trunc('week',now() at time zone 'UTC')::date;
begin
if auth.uid() is null or public.my_role()<>'admin' then raise exception 'Нет доступа';end if;
perform pg_catalog.pg_advisory_xact_lock(600060);
for r in select c.id,p.amount from public.aot_members m join public.characters c on c.id=m.character_id join public.rpn_pay_rates p on p.unit_id=m.unit_id and p.rank=m.rank where c.status='approved' and c.life_state='active' and c.world='Атака титанов' loop
insert into public.rpn_payments values(r.id,period_date) on conflict do nothing;
if found then
perform public.rpn_economy(r.id,'credit',r.amount,null,'Зарплата за неделю '||period_date);n:=n+1;
end if;
end loop;return n;
end $pay$;
revoke all on function public.rpn_payroll() from public,anon;
grant execute on function public.rpn_payroll() to authenticated;
alter table public.rp_npc_relations add column fear int not null default 0 check(fear between 0 and 100),add column trust int not null default 0 check(trust between -100 and 100);
create table public.rpn_clock(id int primary key check(id=1),hour int not null check(hour between 0 and 23));
insert into public.rpn_clock values(1,12);
alter table public.rpn_clock enable row level security;
create policy clock_read on public.rpn_clock for select to authenticated using(true);
create policy clock_admin on public.rpn_clock for update to authenticated using(public.my_role()='admin') with check(public.my_role()='admin');
commit;
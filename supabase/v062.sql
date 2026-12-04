begin;
alter table public.rpn_clock add column running boolean not null default false,add column minutes_per_hour int not null default 60 check(minutes_per_hour between 1 and 1440),add column last_tick timestamptz not null default now();
alter table public.npc_private add column rest_channel_id uuid references public.rp_channels,add column work_channel_id uuid references public.rp_channels;
create policy relations_owner_read on public.rp_npc_relations for select to authenticated using(exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create function public.rpn_tick() returns void language plpgsql security definer set search_path='' as $tick$
declare k public.rpn_clock%rowtype; steps int; r record; period_date date:=date_trunc('week',now() at time zone 'UTC')::date;
begin
perform pg_catalog.pg_advisory_xact_lock(600060);
select * into k from public.rpn_clock where id=1 for update;
if k.running then
steps:=floor(extract(epoch from now()-k.last_tick)/60/k.minutes_per_hour);
if steps>0 then update public.rpn_clock set hour=(hour+steps)%24,last_tick=last_tick+make_interval(mins=>steps*k.minutes_per_hour) where id=1 returning * into k;end if;
else update public.rpn_clock set last_tick=now() where id=1;end if;
update public.rp_npcs n set channel_id=case when (case when s.start_hour<s.end_hour then k.hour>=s.start_hour and k.hour<s.end_hour else k.hour>=s.start_hour or k.hour<s.end_hour end) then s.work_channel_id else s.rest_channel_id end from public.npc_private s where s.npc_id=n.id and s.work_channel_id is not null and s.rest_channel_id is not null and exists(select 1 from public.rp_channels a join public.rp_channels b on b.id=s.rest_channel_id where a.id=s.work_channel_id and a.faction=b.faction and not a.is_category and not b.is_category and not a.closed and not b.closed);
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
create function public.rpn_use_item(cid uuid,gid uuid,qty int) returns void language plpgsql security definer set search_path='' as $use$
begin
if auth.uid() is null or qty is null or qty not between 1 and 1000 or not exists(select 1 from public.characters where id=cid and owner_id=auth.uid() and status='approved' and life_state='active' and world='Атака титанов') then raise exception 'Нет доступа';end if;
perform pg_catalog.pg_advisory_xact_lock(600060);
update public.rpn_bag set quantity=quantity-qty where character_id=cid and goods_id=gid and quantity>=qty;
if not found then raise exception 'Недостаточно предметов';end if;
insert into public.rpn_money_log(character_id,amount,reason) values(cid,0,'Использован предмет: '||(select name from public.rpn_goods where id=gid)||' × '||qty);
end $use$;
revoke all on function public.rpn_use_item(uuid,uuid,int) from public,anon;
grant execute on function public.rpn_use_item(uuid,uuid,int) to authenticated;
commit;
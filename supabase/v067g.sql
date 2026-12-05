begin;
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


commit;
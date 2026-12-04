begin;
alter table public.rp_channels add column map_x numeric check(map_x between 0 and 100),add column map_y numeric check(map_y between 0 and 100);
create function public.rpn_arrivals() returns void language plpgsql security definer set search_path='' as $arr$
begin
update public.rpn_locations l set channel_id=l.destination_id,destination_id=null,arrival_at=null from public.characters c,public.rp_channels d where c.id=l.character_id and d.id=l.destination_id and l.arrival_at<=now() and c.status='approved' and c.life_state='active' and not d.closed and not d.is_category and (d.faction='Общий' or d.faction=c.details->>'faction') and public.rpn_character_access(d.id,c.id);
end $arr$;
revoke all on function public.rpn_arrivals() from public,anon,authenticated;
grant execute on function public.rpn_arrivals() to service_role;
create or replace function public.rpn_tick() returns void language plpgsql security definer set search_path='' as $tick$
declare k public.rpn_clock%rowtype; steps int; r record; period_date date:=date_trunc('week',now() at time zone 'UTC')::date;
begin
perform pg_catalog.pg_advisory_xact_lock(600060);
select * into k from public.rpn_clock where id=1 for update;
update public.rpn_clock set hour=extract(hour from now() at time zone 'Europe/Moscow')::int,last_tick=now(),running=false where id=1 returning * into k;
begin update public.rp_npcs n set channel_id=case when (case when s.start_hour<s.end_hour then k.hour>=s.start_hour and k.hour<s.end_hour else k.hour>=s.start_hour or k.hour<s.end_hour end) then s.work_channel_id else s.rest_channel_id end from public.npc_private s where s.npc_id=n.id and s.work_channel_id is not null and s.rest_channel_id is not null and exists(select 1 from public.rp_channels a join public.rp_channels b on b.id=s.rest_channel_id where a.id=s.work_channel_id and a.faction=b.faction and not a.is_category and not b.is_category and not a.closed and not b.closed); exception when unique_violation then null; end;
perform public.rpn_arrivals();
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
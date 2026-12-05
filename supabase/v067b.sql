begin;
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
commit;
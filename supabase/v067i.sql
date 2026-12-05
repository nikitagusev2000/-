begin;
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
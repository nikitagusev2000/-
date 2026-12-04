begin;
create or replace function public.rpn_character_access(ch uuid,cid uuid) returns boolean language sql stable security definer set search_path='' as $access$
with recursive parents as (select id,parent_id,unit_id,array[id] seen from public.rp_channels where id=ch union all select c.id,c.parent_id,c.unit_id,p.seen||c.id from public.rp_channels c join parents p on c.id=p.parent_id where not c.id=any(p.seen))
select exists(select 1 from parents) and not exists(select 1 from parents p where p.unit_id is not null and not exists(select 1 from public.aot_members m where m.character_id=cid and m.unit_id=p.unit_id))
$access$;
revoke all on function public.rpn_character_access(uuid,uuid) from public,anon,authenticated;
create function public.rpn_location_guard() returns trigger language plpgsql security definer set search_path='' as $guard$
begin
if not public.rpn_character_access(new.channel_id,new.character_id) or (new.destination_id is not null and not public.rpn_character_access(new.destination_id,new.character_id)) then raise exception 'Персонаж не имеет доступа к территории';end if;
return new;
end $guard$;
create trigger rpn_location_guard before insert or update on public.rpn_locations for each row execute function public.rpn_location_guard();
commit;
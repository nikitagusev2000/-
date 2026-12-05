begin;
create or replace function public.rpn_reputation_directory()
returns table(character_id uuid,character_name text,faction text,life_state text,approval text,paradis int,marley int)
language sql stable security definer set search_path='' as $rep$
select c.id,c.name::text,coalesce(c.details->>'faction','Не указана'),c.life_state::text,c.status::text,
coalesce(p.score,0),coalesce(m.score,0)
from public.characters c
left join public.npc_reputation p on p.character_id=c.id and p.faction='Парадиз'
left join public.npc_reputation m on m.character_id=c.id and m.faction='Марли'
where auth.uid() is not null and c.world='Атака титанов'
and (c.status='approved' or c.owner_id=auth.uid() or public.my_role() in ('admin','master'))
order by c.name,c.id;
$rep$;
revoke all on function public.rpn_reputation_directory() from public,anon;
grant execute on function public.rpn_reputation_directory() to authenticated;
commit;
begin;
create or replace function public.rpn_player_directory() returns table(player_id uuid,player_name text,characters jsonb) language sql stable security definer set search_path='' as $$
select u.id,coalesce(nullif(trim(u.raw_user_meta_data->>'display_name'),''),'Игрок '||left(u.id::text,8)),coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'world',c.world,'faction',c.details->>'faction') order by c.name) from public.characters c where c.owner_id=u.id and c.status='approved'),'[]'::jsonb)
from auth.users u where u.email_confirmed_at is not null and auth.uid() is not null order by 2;
$$;
revoke all on function public.rpn_player_directory() from public,anon;
grant execute on function public.rpn_player_directory() to authenticated;
commit;
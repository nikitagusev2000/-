begin;
alter table public.dice_log add column if not exists character_id uuid references public.characters(id) on delete set null;
alter table public.dice_log add column if not exists character_name text;
alter table public.dice_log add column if not exists action text;
create or replace function public.roll_character_dice(cid uuid,sides_arg integer,action_arg text default '') returns integer language plpgsql security definer set search_path='' as $$
declare c public.characters%rowtype; n integer;
begin
if auth.uid() is null or sides_arg is null or sides_arg not in (4,6,8,10,12,20,100) then raise exception 'Недопустимый бросок'; end if;
select * into c from public.characters where id=cid;
if not found or c.status<>'approved' or c.life_state<>'active' or (c.owner_id<>auth.uid() and coalesce(public.my_role(),'player') not in ('admin','master')) then raise exception 'Персонаж недоступен'; end if;
n:=1+floor(random()*sides_arg)::integer;
insert into public.dice_log(owner_id,sides,result,character_id,character_name,action) values(auth.uid(),sides_arg,n,c.id,c.name,left(coalesce(action_arg,''),300));
return n;
end $$;
revoke all on function public.roll_character_dice(uuid,integer,text) from public,anon;
grant execute on function public.roll_character_dice(uuid,integer,text) to authenticated;
commit;
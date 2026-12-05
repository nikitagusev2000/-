begin;
create table if not exists public.rpn_reputation_audit(id uuid primary key default gen_random_uuid(),character_id uuid not null references public.characters on delete cascade,staff_id uuid not null,faction text not null check(faction in ('Парадиз','Марли')),old_score int not null,new_score int not null,reason text not null,created_at timestamptz not null default now());
alter table public.rpn_reputation_audit enable row level security;
create policy reputation_audit_staff on public.rpn_reputation_audit for select to authenticated using(public.my_role() in ('admin','master'));
create function public.rpn_set_reputation(cid uuid,p int,m int,why text) returns void language plpgsql security definer set search_path='' as $r$
declare f text;v int;old int;
begin
if auth.uid() is null or coalesce(public.my_role(),'') not in ('admin','master') then raise exception 'Нет доступа';end if;
if p is null or m is null or p not between -100 and 100 or m not between -100 and 100 or why is null or length(trim(why)) not between 1 and 1000 then raise exception 'Проверьте значения и причину';end if;
perform pg_catalog.pg_advisory_xact_lock(600060);
if not exists(select 1 from public.characters where id=cid and world='Атака титанов') then raise exception 'Персонаж не найден';end if;
foreach f in array array['Парадиз','Марли'] loop
v:=case when f='Парадиз' then p else m end;
select score into old from public.npc_reputation where character_id=cid and faction=f;
old:=coalesce(old,0);
if old<>v then
insert into public.npc_reputation(character_id,faction,score) values(cid,f,v) on conflict(character_id,faction) do update set score=excluded.score;
insert into public.rpn_reputation_audit(character_id,staff_id,faction,old_score,new_score,reason) values(cid,auth.uid(),f,old,v,trim(why));
end if;
end loop;
end $r$;
revoke all on function public.rpn_set_reputation(uuid,int,int,text) from public,anon;
grant execute on function public.rpn_set_reputation(uuid,int,int,text) to authenticated;
commit;
begin;
create table if not exists public.aot_state(character_id uuid primary key references public.characters(id) on delete cascade, form text not null default 'human' check(form in ('human','titan')), stamina int not null default 100 check(stamina between 0 and 100), gas int not null default 100 check(gas between 0 and 100), blades int not null default 8 check(blades between 0 and 20), titan_health int not null default 100 check(titan_health between 0 and 100), transformations int not null default 3 check(transformations between 0 and 10), titan_height numeric check(titan_height>0 and titan_height<=200), abilities text not null default '', updated_at timestamptz default now());
alter table public.aot_state enable row level security;
create policy aot_state_read on public.aot_state for select to authenticated using(exists(select 1 from public.characters c where c.id=character_id and (c.owner_id=auth.uid() or public.my_role() in ('admin','master') or (c.status='approved' and c.life_state='active'))));
create policy aot_state_staff on public.aot_state for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create or replace function public.aot_guard() returns trigger language plpgsql set search_path='' as $$
begin
if not exists(select 1 from public.characters c where c.id=new.character_id and c.world='Атака титанов' and c.status='approved' and c.life_state='active' and (new.form='human' or c.details->>'race'='Шифтер')) then raise exception 'Недоступная форма или персонаж'; end if;
new.updated_at=now();return new;
end $$;
create trigger aot_guard before insert or update on public.aot_state for each row execute function public.aot_guard();
create or replace function public.aot_action(cid uuid,act text) returns void language plpgsql security definer set search_path='' as $$
declare c public.characters%rowtype; s public.aot_state%rowtype;
begin
select * into c from public.characters where id=cid for update;
if auth.uid() is null or not found or c.world<>'Атака титанов' or c.status<>'approved' or c.life_state<>'active' or (c.owner_id<>auth.uid() and public.my_role() not in ('admin','master')) then raise exception 'Персонаж недоступен'; end if;
insert into public.aot_state(character_id) values(cid) on conflict do nothing;
select * into s from public.aot_state where character_id=cid for update;
case act
when 'transform' then
if coalesce(c.details->>'race','')<>'Шифтер' or s.form<>'human' or s.transformations<1 or s.stamina<30 or s.titan_health=0 then raise exception 'Трансформация недоступна'; end if;
update public.aot_state set form='titan',transformations=transformations-1,stamina=stamina-30 where character_id=cid;
when 'human' then update public.aot_state set form='human' where character_id=cid;
when 'odm' then
if s.form<>'human' or s.gas<10 or s.stamina<5 then raise exception 'Недостаточно ресурсов или неверная форма'; end if;
update public.aot_state set gas=gas-10,stamina=stamina-5 where character_id=cid;
when 'blade' then
if s.form<>'human' or s.blades<1 then raise exception 'Нет доступных лезвий'; end if;
update public.aot_state set blades=blades-1 where character_id=cid;
else raise exception 'Неизвестное действие';
end case;
end $$;
revoke all on function public.aot_action(uuid,text) from public,anon;
grant execute on function public.aot_action(uuid,text) to authenticated;
commit;
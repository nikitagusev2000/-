begin;
create table if not exists public.worlds(name text primary key, factions text[] not null default '{}', organizations text[] not null default '{}', ranks text[] not null default '{}');
insert into public.worlds values ('Атака титанов',array['Парадиз','Марли'],array['Разведкорпус','Гарнизон','Военная полиция','Кадетский корпус','Армия Марли','Воины'],array['Рядовой','Капрал','Лейтенант','Капитан','Майор','Полковник']),('Аватар',array['Народ Огня','Царство Земли','Племена Воды','Воздушные кочевники'],array['Белый Лотос','Дай Ли','Армия'],array['Ученик','Воин','Мастер']) on conflict do nothing;
alter table public.worlds enable row level security;
create policy world_read on public.worlds for select using(true);
create policy world_admin on public.worlds for all to authenticated using(public.my_role()='admin') with check(public.my_role()='admin');
alter table public.characters add column if not exists life_state text not null default 'active' check(life_state in ('active','inactive','dead','archived'));
alter table public.characters add column if not exists stats_locked boolean not null default false;
-- Existing approved sheets are locked without invoking old authentication trigger.
alter table public.characters disable trigger guard_character;
update public.characters set stats_locked=true where status='approved';
alter table public.characters enable trigger guard_character;
create or replace function public.lock_gameplay() returns trigger language plpgsql set search_path='' as $$
begin
 if tg_op='INSERT' then
 new.stats_locked=false;
 if public.my_role() not in ('admin','master') then
 new.life_state='active';
 new.details=jsonb_set(new.details,'{xp}','0'::jsonb);
 new.details=new.details-'health'-'items'-'injuries';
 end if;
 else
 new.stats_locked=old.stats_locked or old.status='approved' or new.status='approved';
 if public.my_role() not in ('admin','master') then
 if new.life_state<>old.life_state then raise exception 'Статус жизни меняет мастер'; end if;
 if new.details->'xp' is distinct from old.details->'xp' or new.details->'health' is distinct from old.details->'health' or new.details->'items' is distinct from old.details->'items' or new.details->'injuries' is distinct from old.details->'injuries' or (new.stats_locked and new.details->'stats' is distinct from old.details->'stats') then raise exception 'Игровые параметры меняет мастер'; end if;
 end if;
 end if;
 return new;
end $$;
create trigger lock_gameplay before insert or update on public.characters for each row execute function public.lock_gameplay();
drop policy character_read on public.characters;
create policy character_read on public.characters for select using((status='approved' and life_state='active') or owner_id=auth.uid() or public.my_role() in ('master','admin'));
drop policy character_delete on public.characters;
create policy character_delete on public.characters for delete to authenticated using((owner_id=auth.uid() and not stats_locked) or public.my_role()='admin');
create table public.character_secrets(character_id uuid primary key references public.characters(id) on delete cascade, body text not null default '');
alter table public.character_secrets enable row level security;
create policy secret_access on public.character_secrets for all to authenticated using(exists(select 1 from public.characters c where c.id=character_id and (c.owner_id=auth.uid() or public.my_role() in ('master','admin')))) with check(exists(select 1 from public.characters c where c.id=character_id and (c.owner_id=auth.uid() or public.my_role() in ('master','admin'))));
create table public.audit_log(id bigint generated always as identity primary key, actor uuid, action text not null, target text, created_at timestamptz default now());
alter table public.audit_log enable row level security;
create policy audit_read on public.audit_log for select to authenticated using(public.my_role() in ('admin','master'));
create function public.audit_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.audit_log(actor,action,target) values(auth.uid(),tg_table_name||' '||tg_op,case when tg_op='DELETE' then to_jsonb(old)->>'id' else coalesce(to_jsonb(new)->>'id',to_jsonb(new)->>'user_id',to_jsonb(new)->>'name') end);
 return null;
end $$;
create trigger audit_character after insert or update or delete on public.characters for each row execute function public.audit_change();
create trigger audit_roles after insert or update or delete on public.user_roles for each row execute function public.audit_change();
create trigger audit_worlds after insert or update or delete on public.worlds for each row execute function public.audit_change();
create table public.dice_log(id bigint generated always as identity primary key, owner_id uuid not null references auth.users(id), sides int not null, result int not null, created_at timestamptz default now());
alter table public.dice_log enable row level security;
create policy dice_read on public.dice_log for select to authenticated using(true);
create function public.roll_dice(sides_arg int) returns int language plpgsql security definer set search_path='' as $$
declare n int;
begin
 if auth.uid() is null or sides_arg not in (4,6,8,10,12,20,100) then raise exception 'Invalid roll'; end if;
 n=1+floor(random()*sides_arg)::int;
 insert into public.dice_log(owner_id,sides,result) values(auth.uid(),sides_arg,n);
 return n;
end $$;
revoke all on function public.roll_dice(int) from public;
grant execute on function public.roll_dice(int) to authenticated;
alter table public.events add column if not exists enrollment boolean not null default false;
alter table public.events add column if not exists capacity int not null default 8 check(capacity between 1 and 100);
drop policy "own events" on public.events;
create policy event_read on public.events for select to authenticated using(true);
create policy event_staff on public.events for all to authenticated using(public.my_role() in ('admin','master') ) with check(public.my_role() in ('admin','master'));
create table public.event_entries(event_id uuid references public.events(id) on delete cascade, character_id uuid references public.characters(id) on delete cascade, status text not null default 'pending' check(status in ('pending','accepted','rejected','rewarded')), primary key(event_id,character_id));
alter table public.event_entries enable row level security;
create policy entry_read on public.event_entries for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.characters c where c.id=character_id and c.owner_id=auth.uid()));
create policy entry_insert on public.event_entries for insert to authenticated with check(status='pending' and exists(select 1 from public.characters c join public.events e on e.id=event_id where c.id=character_id and c.owner_id=auth.uid() and c.status='approved' and c.life_state='active' and c.world=e.world and e.enrollment));
create function public.decide_entry(eid uuid,cid uuid,decision text,reward int default 0) returns void language plpgsql security definer set search_path='' as $$
declare cap int; st text;
begin
 if public.my_role() not in ('admin','master') then raise exception 'Forbidden'; end if;
 select capacity into cap from public.events where id=eid for update;
 select status into st from public.event_entries where event_id=eid and character_id=cid for update;
 if st='pending' and decision in ('accepted','rejected') then
 if decision='accepted' and (select count(*) from public.event_entries where event_id=eid and status in ('accepted','rewarded'))>=cap then raise exception 'Нет мест'; end if;
 elsif st='accepted' and decision='rewarded' and reward between 0 and 100000 then
 update public.characters set details=jsonb_set(details,'{xp}',to_jsonb(coalesce((details->>'xp')::int,0)+reward)) where id=cid;
 else raise exception 'Invalid transition'; end if;
 update public.event_entries set status=decision where event_id=eid and character_id=cid;
 insert into public.audit_log(actor,action,target) values(auth.uid(),'event '||decision,cid::text);
end $$;
revoke all on function public.decide_entry(uuid,uuid,text,int) from public;
grant execute on function public.decide_entry(uuid,uuid,text,int) to authenticated;
commit;
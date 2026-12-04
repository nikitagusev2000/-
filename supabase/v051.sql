begin;
create table public.aot_units(id uuid primary key default gen_random_uuid(), faction text not null check(faction in ('Парадиз','Марли')), branch text not null, name text not null check(length(trim(name)) between 1 and 100), commander_id uuid references public.characters(id) on delete set null, description text not null default '', unique(faction,branch,name));
create table public.aot_members(character_id uuid primary key references public.characters(id) on delete cascade, unit_id uuid not null references public.aot_units(id) on delete cascade, rank text not null check(length(trim(rank)) between 1 and 80));
create table public.aot_orders(id uuid primary key default gen_random_uuid(), unit_id uuid not null references public.aot_units(id) on delete cascade, title text not null, description text not null default '', status text not null default 'active' check(status in ('active','completed','cancelled')), created_at timestamptz not null default now());
alter table public.aot_units enable row level security;
alter table public.aot_members enable row level security;
alter table public.aot_orders enable row level security;
create policy unit_read on public.aot_units for select to authenticated using(true);
create policy member_read on public.aot_members for select to authenticated using(exists(select 1 from public.characters c where c.id=character_id and c.status='approved' and c.life_state='active'));
create policy order_read on public.aot_orders for select to authenticated using(public.my_role() in ('admin','master') or exists(select 1 from public.aot_members m join public.characters c on c.id=m.character_id where m.unit_id=aot_orders.unit_id and c.owner_id=auth.uid() and c.status='approved' and c.life_state='active'));
create policy unit_staff on public.aot_units for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create policy member_staff on public.aot_members for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create policy order_staff on public.aot_orders for all to authenticated using(public.my_role() in ('admin','master')) with check(public.my_role() in ('admin','master'));
create function public.aot_member_guard() returns trigger language plpgsql set search_path='' as $$
begin
if not exists(select 1 from public.characters c join public.aot_units u on u.id=new.unit_id where c.id=new.character_id and c.world='Атака титанов' and c.status='approved' and c.life_state='active' and c.details->>'faction'=u.faction) then raise exception 'Персонаж должен быть активным, одобренным и принадлежать фракции подразделения';end if;
return new;
end $$;
create trigger aot_member_guard before insert or update on public.aot_members for each row execute function public.aot_member_guard();
create function public.aot_commander_guard() returns trigger language plpgsql set search_path='' as $$
begin
if new.commander_id is not null and not exists(select 1 from public.aot_members m join public.characters c on c.id=m.character_id where m.unit_id=new.id and c.id=new.commander_id and c.status='approved' and c.life_state='active' and c.details->>'faction'=new.faction) then raise exception 'Командир должен состоять в подразделении';end if;
return new;
end $$;
create trigger aot_commander_guard before insert or update on public.aot_units for each row execute function public.aot_commander_guard();
create function public.aot_clear_commander() returns trigger language plpgsql security definer set search_path='' as $$
begin
if tg_op='DELETE' then update public.aot_units set commander_id=null where id=old.unit_id and commander_id=old.character_id;return old;end if;
if old.unit_id<>new.unit_id then update public.aot_units set commander_id=null where id=old.unit_id and commander_id=old.character_id;end if;return new;
end $$;
create trigger aot_clear_commander after delete or update on public.aot_members for each row execute function public.aot_clear_commander();
insert into public.aot_units(faction,branch,name) values ('Парадиз','Кадетский корпус','104-й набор'),('Парадиз','Разведкорпус','Основной состав'),('Парадиз','Гарнизон','Основной состав'),('Парадиз','Военная полиция','Основной состав'),('Марли','Армия Марли','Основной состав'),('Марли','Подразделение воинов','Основной состав');
commit;
begin;
create or replace function public.guard_racial_features() returns trigger language plpgsql set search_path='' as $$
begin
 if tg_op='UPDATE' then
 if old.stats_locked and public.my_role() not in ('admin','master') and (new.details->'race' is distinct from old.details->'race' or new.details->'ackerman_awakened' is distinct from old.details->'ackerman_awakened' or new.details->'titan_type' is distinct from old.details->'titan_type') then raise exception 'Расу, пробуждение и титана утверждённого персонажа меняет администрация'; end if;
 end if;
 if new.details->>'race'='Шифтер' and (tg_op='INSERT' or new.status='pending') and coalesce(new.details->>'titan_type','') not in ('Атакующий','Бронированный','Колоссальный','Женская особь','Звероподобный','Челюстной','Титан-перевозчик','Молот Войны','Прародитель') then raise exception 'Выберите одного из девяти титанов'; end if;
 return new;
end $$;
drop trigger if exists guard_racial_features on public.characters;
create trigger guard_racial_features before insert or update on public.characters for each row execute function public.guard_racial_features();
commit;
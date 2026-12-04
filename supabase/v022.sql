begin;
create or replace function public.check_stat_budget() returns trigger language plpgsql set search_path='' as $$
declare k text; v jsonb; total integer:=0;
begin
 if tg_op='UPDATE' then
  if new.details->'stats' is not distinct from old.details->'stats' then return new; end if;
 end if;
 if tg_op='UPDATE' and public.my_role() in ('admin','master') then return new; end if;
 if jsonb_typeof(new.details->'stats') is distinct from 'object' then raise exception 'Требуются характеристики'; end if;
 foreach k in array array['Сила','Скорость','Ловкость','Выносливость','Интеллект','Восприятие'] loop
  v:=new.details->'stats'->k;
  if v is null or jsonb_typeof(v)<>'number' or v::text !~ '^(10|[1-9])$' then raise exception 'Характеристика должна быть целым числом от 1 до 10: %',k; end if;
  total:=total+v::text::integer;
 end loop;
 if total>30 then raise exception 'Максимум 30 очков характеристик'; end if;
 return new;
end $$;
drop trigger if exists check_stat_budget on public.characters;
create trigger check_stat_budget before insert or update on public.characters for each row execute function public.check_stat_budget();
commit;
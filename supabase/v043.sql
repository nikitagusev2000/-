begin;
create or replace function public.rpn_medical_change(cid uuid,zone text,method text,points integer,reason text) returns integer language plpgsql security invoker set search_path='' as $$
declare c public.characters%rowtype; hp integer; next_hp integer; health jsonb;
begin
if coalesce(public.my_role(),'player') not in ('admin','master') then raise exception 'Только администрация'; end if;
if zone is null or zone not in ('Голова','Туловище','Правая рука','Левая рука','Правая нога','Левая нога') or method is null or method not in ('Лечение','Регенерация шифтера','Нанесение повреждения') or points is null or points not between 1 and 100 or coalesce(trim(reason),'')='' then raise exception 'Некорректные параметры'; end if;
select * into c from public.characters where id=cid for update;
if not found or c.status<>'approved' or c.life_state not in ('active','inactive') then raise exception 'Персонаж недоступен'; end if;
if method='Регенерация шифтера' and coalesce(c.details->>'race','')<>'Шифтер' then raise exception 'Только шифтеры'; end if;
health:=coalesce(c.details->'health','{}'::jsonb);
hp:=coalesce((health->>zone)::integer,100);
next_hp:=greatest(0,least(100,hp+case when method='Нанесение повреждения' then -points else points end));
update public.characters set details=jsonb_set(details,'{health}',jsonb_set(health,array[zone],to_jsonb(next_hp),true),true) where id=cid;
insert into public.rpn_records(campaign_id,character_id,kind,title,body) values(coalesce(c.campaign_id,'00000000-0000-4000-8000-000000000001'::uuid),cid,'injury',method,jsonb_build_object('Часть тела',zone,'До',hp,'После',next_hp,'Описание',reason));
return next_hp;
end $$;
revoke all on function public.rpn_medical_change(uuid,text,text,integer,text) from public,anon;
grant execute on function public.rpn_medical_change(uuid,text,text,integer,text) to authenticated;
commit;
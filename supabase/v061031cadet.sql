begin;
do $$
declare camp uuid; rose uuid; loc record;
begin
perform pg_advisory_xact_lock(61031);
select id into rose from public.rp_channels where faction='Парадиз' and name='Стена Роза' order by is_category desc,id limit 1;
select id into camp from public.rp_channels where faction='Парадиз' and lower(trim(name)) in ('кадетский лагерь','лагерь кадетов','учебный лагерь кадетов','лагерь кадетского корпуса') order by (name='Кадетский лагерь') desc,id limit 1;
if camp is null then
 insert into public.rp_channels(name,faction,description,parent_id,is_category,image_key,sort_order) values('Кадетский лагерь','Парадиз','Учебный комплекс кадетского корпуса внутри стены Роза. Расположение условное для кампании.',rose,true,'fort',61031) returning id into camp;
end if;
for loc in select * from (values
('Главные ворота','Вход в учебный лагерь.','fort',50::numeric,80::numeric,1),
('Казармы кадетов','Спальные помещения, отдых и быт кадетов.','fort',30.5,31,2),
('Столовая','Общие приёмы пищи и встречи кадетов.','house',49.2,27,3),
('Штаб инструкторов','Кабинеты инструкторов, распоряжения и учебные документы.','fort',68.8,27,4),
('Плац','Построения, общие занятия и объявления.','field',50.5,55,5),
('Полоса препятствий','Учебные упражнения и физическая подготовка.','field',29.8,55,6),
('Площадка УПМ','Учебная площадка для работы с УПМ.','fort',69.7,55,7),
('Лазарет','Медицинская помощь и осмотры кадетов.','house',30.9,74,8),
('Арсенал','Хранение учебного снаряжения.','fort',69.1,74,9),
('Лесной полигон','Лесная территория для учебных занятий.','forest',89.5,49,10)
) as v(n,d,k,x,y,ord) loop
if not exists(select 1 from public.rp_channels where parent_id=camp and lower(trim(name))=lower(loc.n)) then
insert into public.rp_channels(name,faction,description,parent_id,is_category,image_key,map_x,map_y,sort_order) values(loc.n,'Парадиз',loc.d,camp,false,loc.k,loc.x,loc.y,loc.ord);
end if;
end loop;
end $$;
commit;
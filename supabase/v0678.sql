begin;
-- Additive seed: existing rooms and their posts are retained.
do $$
declare city uuid; district uuid; port uuid; base uuid; row record; lib record;
begin
perform pg_advisory_xact_lock(6078);
select id into city from public.rp_channels where faction='Марли' and name='Город Марли' order by id limit 1;
if city is null then insert into public.rp_channels(name,faction,description,is_category,image_key) values('Город Марли','Марли','Городская агломерация игрового мира; Либерио является её районом.',true,'city') returning id into city; end if;
for lib in select id from public.rp_channels where faction='Марли' and name='Либерио' and id<>city loop
if not exists(with recursive ancestors as (select id,parent_id from public.rp_channels where id=city union select c.id,c.parent_id from public.rp_channels c join ancestors a on c.id=a.parent_id) select 1 from ancestors where id=lib.id) then update public.rp_channels set parent_id=city where id=lib.id; end if;
end loop;
select id into district from public.rp_channels where parent_id=city and name='Либерио' order by id limit 1;
if district is null then insert into public.rp_channels(name,faction,parent_id,is_category,image_key) values('Либерио','Марли',city,true,'city') returning id into district;end if;
for row in select * from (values
(city,'Центральная площадь','street'),(city,'Административный квартал','city'),(city,'Железнодорожный вокзал','city'),(city,'Промышленный квартал','city'),(city,'Торговый квартал','market'),(city,'Госпиталь','house'),(city,'Жилой квартал','house'),(district,'Пропускной пункт','fort'),(district,'Улицы Либерио','street'),(district,'Рынок Либерио','market'),(district,'Жилые дома Либерио','house')) as t(parent,n,k) loop
if not exists(select 1 from public.rp_channels where parent_id=row.parent and name=row.n) then insert into public.rp_channels(name,faction,parent_id,description,is_category,image_key) values(row.n,'Марли',row.parent,'Игровая локация Марли.',false,row.k);end if;
end loop;
end $$;
commit;
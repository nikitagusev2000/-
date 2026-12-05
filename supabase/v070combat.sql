begin;

-- First release: consensual two-character sparring, isolated combat HP/stamina.
-- No changes to characters.details, medical records, inventories or titan resources.
create table if not exists public.rpn_duels(
 id uuid primary key default gen_random_uuid(),
 challenger_id uuid not null references public.characters(id) on delete cascade,
 opponent_id uuid not null references public.characters(id) on delete cascade,
 challenger_owner uuid not null references auth.users(id) on delete cascade,
 opponent_owner uuid not null references auth.users(id) on delete cascade,
 channel_id uuid not null references public.rp_channels(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','active','finished','declined','cancelled')),
 turn_id uuid references public.characters(id) on delete cascade,
 winner_id uuid references public.characters(id) on delete cascade,
 round_no integer not null default 1 check(round_no>=1),
 version integer not null default 0,
 fighter_a jsonb not null default '{}',
 fighter_b jsonb not null default '{}',
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(challenger_id<>opponent_id and challenger_owner<>opponent_owner),
 check(turn_id is null or turn_id in (challenger_id,opponent_id)),
 check(winner_id is null or winner_id in (challenger_id,opponent_id))
);
create index if not exists rpn_duels_a_idx on public.rpn_duels(challenger_owner,status);
create index if not exists rpn_duels_b_idx on public.rpn_duels(opponent_owner,status);
create table if not exists public.rpn_duel_log(
 duel_id uuid not null references public.rpn_duels(id) on delete cascade,
 step integer not null,
 actor_id uuid not null,
 action text not null,
 roll integer check(roll between 1 and 20),
 total integer,
 defense integer,
 damage integer not null default 0,
 body text not null,
 created_at timestamptz not null default now(),
 primary key(duel_id,step)
);
alter table public.rpn_duels enable row level security;
alter table public.rpn_duel_log enable row level security;
revoke all on public.rpn_duels,public.rpn_duel_log from public,anon,authenticated;
grant select on public.rpn_duels,public.rpn_duel_log to authenticated;
drop policy if exists duel_read on public.rpn_duels;
create policy duel_read on public.rpn_duels for select to authenticated using(
 auth.uid() in (challenger_owner,opponent_owner) or public.my_role() in ('admin','master')
);
drop policy if exists duel_log_read on public.rpn_duel_log;
create policy duel_log_read on public.rpn_duel_log for select to authenticated using(
 exists(select 1 from public.rpn_duels d where d.id=duel_id)
);

-- Strict parsing also handles old or incomplete character sheets.
create or replace function public.rpn_duel_stat(d jsonb,k text) returns integer
language sql immutable set search_path='' as $stat$
 select case when coalesce(d->'stats'->>k,'') ~ '^[0-9]{1,2}$'
 then greatest(1,least(10,(d->'stats'->>k)::integer)) else 1 end
 + case when d->>'race'='Аккерман' and d->>'ackerman_awakened'='Да' then 5 else 0 end
$stat$;
create or replace function public.rpn_duel_fighter(c public.characters) returns jsonb
language sql stable set search_path='' as $fighter$
 select jsonb_build_object('name',c.name,'hp',100,'stamina',100,'guard',false,
 'strength',public.rpn_duel_stat(c.details,'Сила'),'speed',public.rpn_duel_stat(c.details,'Скорость'),
 'agility',public.rpn_duel_stat(c.details,'Ловкость'),'endurance',public.rpn_duel_stat(c.details,'Выносливость'),
 'intellect',public.rpn_duel_stat(c.details,'Интеллект'),'perception',public.rpn_duel_stat(c.details,'Восприятие'))
$fighter$;
revoke all on function public.rpn_duel_stat(jsonb,text),public.rpn_duel_fighter(public.characters) from public,anon,authenticated;

-- Serialize creation/acceptance and moves. This avoids two simultaneous active duels.
create or replace function public.rpn_duel_challenge(aid uuid,bid uuid) returns uuid
language plpgsql security definer set search_path='' as $challenge$
declare a public.characters%rowtype; b public.characters%rowtype; ch uuid; result uuid;
begin
 if auth.uid() is null or aid is null or bid is null or aid=bid then raise exception 'Некорректные участники'; end if;
 perform pg_advisory_xact_lock(700070);
 select * into a from public.characters where id=aid;
 select * into b from public.characters where id=bid;
 if a.id is null or b.id is null or a.owner_id is distinct from auth.uid() or a.owner_id=b.owner_id
 or a.world<>'Атака титанов' or b.world<>'Атака титанов' or a.status<>'approved' or b.status<>'approved'
 or a.life_state<>'active' or b.life_state<>'active' or coalesce(a.campaign_id,'00000000-0000-4000-8000-000000000001'::uuid)<>coalesce(b.campaign_id,'00000000-0000-4000-8000-000000000001'::uuid)
 then raise exception 'Нужны два активных одобренных персонажа разных игроков одной кампании'; end if;
 select l.channel_id into ch from public.rpn_locations l join public.rpn_locations t on t.channel_id=l.channel_id
 join public.rp_channels c on c.id=l.channel_id
 where l.character_id=aid and t.character_id=bid and l.destination_id is null and t.destination_id is null
 and not c.closed and not c.is_category;
 if ch is null or not public.rpn_character_access(ch,aid) or not public.rpn_character_access(ch,bid) then raise exception 'Оба персонажа должны находиться в одной доступной игровой локации';end if;
 if exists(select 1 from public.rpn_duels d where d.status='active' and (aid in(d.challenger_id,d.opponent_id) or bid in(d.challenger_id,d.opponent_id))) then raise exception 'Один из персонажей уже участвует в бою';end if;
 if exists(select 1 from public.rpn_duels d where d.status='pending' and d.created_at>now()-interval '24 hours' and d.challenger_owner=auth.uid()) then raise exception 'Сначала завершите предыдущий исходящий вызов';end if;
 if (select count(*) from public.rpn_duels d where d.status='pending' and d.created_at>now()-interval '24 hours' and d.opponent_owner=b.owner_id)>=5 then raise exception 'У игрока слишком много ожидающих вызовов';end if;
 insert into public.rpn_duels(challenger_id,opponent_id,challenger_owner,opponent_owner,channel_id,fighter_a,fighter_b)
 values(aid,bid,a.owner_id,b.owner_id,ch,public.rpn_duel_fighter(a),public.rpn_duel_fighter(b)) returning id into result;
 return result;
end $challenge$;

create or replace function public.rpn_duel_action(did uuid,cid uuid,move text,expected integer) returns void
language plpgsql security definer set search_path='' as $move$
declare d public.rpn_duels%rowtype; a public.characters%rowtype; b public.characters%rowtype;
 own jsonb; enemy jsonb; other_id uuid; is_a boolean; cost integer; roll integer; total integer; defense integer;
 damage integer:=0; msg text; hp integer; stam integer; initiative_a integer; initiative_b integer;
begin
 if auth.uid() is null then raise exception 'Войдите в аккаунт';end if;
 if move is null or move not in ('accept','decline','cancel','surrender','attack','quick','guard','rest') then raise exception 'Неизвестное действие';end if;
 perform pg_advisory_xact_lock(700070);
 select * into d from public.rpn_duels where id=did for update;
 if d.id is null or not (auth.uid() in(d.challenger_owner,d.opponent_owner) or public.my_role() in('admin','master')) then raise exception 'Бой недоступен';end if;
 if expected is distinct from d.version then raise exception 'Бой уже изменился, обновите страницу';end if;
 if move='cancel' and (d.status='pending' or d.status='active') then
   update public.rpn_duels set status='cancelled',turn_id=null,version=version+1,updated_at=now() where id=did;
   insert into public.rpn_duel_log(duel_id,step,actor_id,action,body) values(did,d.version+1,case when auth.uid()=d.opponent_owner then d.opponent_id else d.challenger_id end,'cancel','Бой отменён без изменения медицинской карты.');
   return;
 end if;
 if cid is null or cid not in(d.challenger_id,d.opponent_id) then raise exception 'Неверный персонаж';end if;
 is_a:=cid=d.challenger_id;
 if (is_a and auth.uid()<>d.challenger_owner) or (not is_a and auth.uid()<>d.opponent_owner) then raise exception 'Управлять можно только своим персонажем';end if;
 select * into a from public.characters where id=d.challenger_id;
 select * into b from public.characters where id=d.opponent_id;
 if d.status='pending' then
  if is_a or move not in ('accept','decline') then raise exception 'Ответить на вызов может только приглашённый игрок';end if;
  if move='decline' then
   update public.rpn_duels set status='declined',version=version+1,updated_at=now() where id=did;
   return;
  end if;
  if d.created_at<=now()-interval '24 hours' then raise exception 'Срок вызова истёк';end if;
 elsif d.status='active' then
  if move='surrender' then
   update public.rpn_duels set status='finished',winner_id=case when is_a then d.opponent_id else d.challenger_id end,turn_id=null,version=version+1,updated_at=now() where id=did;
   insert into public.rpn_duel_log(duel_id,step,actor_id,action,body) values(did,d.version+1,cid,move,'Персонаж сдался.');
   return;
  end if;
  if d.turn_id is distinct from cid or move not in('attack','quick','guard','rest') then raise exception 'Сейчас не ваш ход или действие недоступно';end if;
 else raise exception 'Бой завершён';end if;
 if a.owner_id is distinct from d.challenger_owner or b.owner_id is distinct from d.opponent_owner
 or a.status<>'approved' or b.status<>'approved' or a.life_state<>'active' or b.life_state<>'active'
 or a.world<>'Атака титанов' or b.world<>'Атака титанов'
 or coalesce(a.campaign_id,'00000000-0000-4000-8000-000000000001'::uuid)<>coalesce(b.campaign_id,'00000000-0000-4000-8000-000000000001'::uuid)
 or not exists(select 1 from public.rp_channels c where c.id=d.channel_id and not c.closed and not c.is_category)
 or (select count(*) from public.rpn_locations l where l.character_id in(a.id,b.id) and l.channel_id=d.channel_id and l.destination_id is null)<>2
 or not public.rpn_character_access(d.channel_id,a.id) or not public.rpn_character_access(d.channel_id,b.id)
 then raise exception 'Участники больше не подходят для боя. Отмените поединок';end if;
 if d.status='pending' then
  if exists(select 1 from public.rpn_duels x where x.status='active' and x.id<>did and (a.id in(x.challenger_id,x.opponent_id) or b.id in(x.challenger_id,x.opponent_id))) then raise exception 'Участник уже занят другим боем';end if;
  own:=public.rpn_duel_fighter(a);enemy:=public.rpn_duel_fighter(b);
  initiative_a:=1+floor(random()*20)::int+(own->>'speed')::int;
  initiative_b:=1+floor(random()*20)::int+(enemy->>'speed')::int;
  update public.rpn_duels set status='active',fighter_a=own,fighter_b=enemy,turn_id=case when initiative_a>=initiative_b then a.id else b.id end,version=version+1,updated_at=now() where id=did;
  insert into public.rpn_duel_log(duel_id,step,actor_id,action,body) values(did,d.version+1,cid,'accept','Вызов принят. Инициатива: '||a.name||' — '||initiative_a||', '||b.name||' — '||initiative_b||'.');
  return;
 end if;
 own:=case when is_a then d.fighter_a else d.fighter_b end;enemy:=case when is_a then d.fighter_b else d.fighter_a end;
 other_id:=case when is_a then d.opponent_id else d.challenger_id end;
 stam:=(own->>'stamina')::int;
 own:=jsonb_set(own,'{guard}','false');
 if move in('attack','quick') then
  cost:=case when move='attack' then 12 else 7 end;
  if stam<cost then raise exception 'Недостаточно выносливости';end if;
  roll:=1+floor(random()*20)::int;
  total:=roll+case when move='attack' then (own->>'strength')::int else (own->>'agility')::int end;
  defense:=10+(enemy->>'speed')::int/2+case when (enemy->>'guard')::boolean then 4 else 0 end;
  if roll=20 or (roll<>1 and total>=defense) then
   damage:=case when move='attack' then 8+(own->>'strength')::int else 5+(own->>'agility')::int end;
   damage:=greatest(1,damage-(enemy->>'endurance')::int/3);
   if roll=20 then damage:=damage*2;end if;
  end if;
  hp:=greatest(0,(enemy->>'hp')::int-damage);
  enemy:=jsonb_set(jsonb_set(enemy,'{hp}',to_jsonb(hp)),'{guard}','false');
  own:=jsonb_set(own,'{stamina}',to_jsonb(stam-cost));
  msg:=case when damage=0 then 'Промах.' when roll=20 then 'Критическое попадание: '||damage||' урона.' else 'Попадание: '||damage||' урона.' end;
 elsif move='guard' then
  own:=jsonb_set(own,'{guard}','true');msg:='Защита: +4 к сложности следующей атаки противника.';
 else
  own:=jsonb_set(own,'{stamina}',to_jsonb(least(100,stam+15+(own->>'endurance')::int/2)));msg:='Восстановление выносливости.';
 end if;
 update public.rpn_duels set fighter_a=case when is_a then own else enemy end,fighter_b=case when is_a then enemy else own end,
 status=case when (enemy->>'hp')::int=0 then 'finished' else 'active' end,
 winner_id=case when (enemy->>'hp')::int=0 then cid else null end,
 turn_id=case when (enemy->>'hp')::int=0 then null else other_id end,
 round_no=round_no+1,version=version+1,updated_at=now() where id=did;
 insert into public.rpn_duel_log(duel_id,step,actor_id,action,roll,total,defense,damage,body)
 values(did,d.version+1,cid,move,roll,total,defense,damage,msg);
end $move$;
revoke all on function public.rpn_duel_challenge(uuid,uuid),public.rpn_duel_action(uuid,uuid,text,integer) from public,anon,authenticated;
grant execute on function public.rpn_duel_challenge(uuid,uuid),public.rpn_duel_action(uuid,uuid,text,integer) to authenticated;
commit;

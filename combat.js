// Server owns every roll, turn, and state transition.
const states={pending:'Ожидает согласия',active:'В процессе',finished:'Завершён',declined:'Отклонён',cancelled:'Отменён'};
const actions={accept:'Начало боя',decline:'Отказ',cancel:'Отмена',surrender:'Сдача',attack:'Силовая атака',quick:'Быстрая атака',guard:'Защита',rest:'Передышка'};
export function combatMoves(duel,uid){
 const cid=duel.challenger_owner===uid?duel.challenger_id:duel.opponent_owner===uid?duel.opponent_id:null;
 if(!cid)return {cid,moves:[]};
 if(duel.status==='pending')return {cid,moves:cid===duel.opponent_id?['accept','decline']:['cancel']};
 if(duel.status!=='active')return {cid,moves:[]};
 const f=cid===duel.challenger_id?duel.fighter_a:duel.fighter_b;
 return {cid,moves:[...(duel.turn_id===cid?[...(f.stamina>=12?['attack']:[]),...(f.stamina>=7?['quick']:[]),'guard','rest']:[]),'surrender']};
}
export async function combat({client,user,role,root,el,button,choice,query,heading}){
 heading('Боевая система');
 if(!client||!user){root.append(el('p','Войдите в аккаунт'));return}
 const host=el('section',null,{class:'combat-screen'});root.append(host);
 const staff=['admin','master'].includes(role);
 const intro=el('article');intro.append(el('h3','Учебные поединки · 0.7.0'),el('p','Два игрока, одна локация, взаимное согласие. Боевое здоровье и выносливость не изменяют медкарту, снаряжение и ресурсы титана.'));
 const setup=el('article'),list=el('article'),panel=el('article'),status=el('small','Загрузка…',{role:'status'});host.append(intro,status,setup,list,panel);
 let duels=[],chars=[],locs=[],channels=[],logs=[],selected=null,activeBusy=false,lastSignature='',first=true,actor=null,target=null;
 const campaign=c=>c.campaign_id||'00000000-0000-4000-8000-000000000001';
 const location=c=>locs.find(l=>l.character_id===c.id&&!l.destination_id)?.channel_id;
 const label=c=>c.name+(location(c)?' · '+(channels.find(ch=>ch.id===location(c))?.name||'Локация'):' · Нет местоположения');
 function replaceOptions(sel,items,previous,placeholder){
  sel.replaceChildren(el('option',placeholder,{value:''}));for(const c of items)sel.append(el('option',label(c),{value:c.id}));sel.value=items.some(c=>c.id===previous)?previous:'';
 }
 function updateTargets(){
  const me=chars.find(c=>c.id===actor?.value),old=target?.value;
  if(!target)return;
  replaceOptions(target,me&&location(me)?chars.filter(c=>c.owner_id!==user.id&&campaign(c)===campaign(me)&&location(c)===location(me)):[],old,'Выберите соперника');
 }
 function renderSetup(){
  if(!actor){
   setup.append(el('h3','Вызвать на поединок'));actor=choice(setup,'Ваш персонаж','combat_actor','',[]);target=choice(setup,'Соперник в той же локации','combat_target','',[]);
   actor.onchange=updateTargets;
   setup.append(button('Отправить вызов',async()=>{if(!actor.value||!target.value)throw Error('Выберите участников');if(activeBusy)return;activeBusy=true;try{selected=await query(client.rpc('rpn_duel_challenge',{aid:actor.value,bid:target.value}));await refresh(true)}finally{activeBusy=false}}),el('small','Приглашение действительно 24 часа. Соперник должен принять его.'));
  }
  const own=chars.filter(c=>c.owner_id===user.id),old=actor.value;
  replaceOptions(actor,own,old,'Выберите персонажа');if(!actor.value&&own.length===1)actor.value=own[0].id;updateTargets();
 }
 function fighter(f,turn,own){
  const card=el('div',null,{class:'combat-fighter'+(turn?' turn':'')});card.append(el('h3',f.name||'Персонаж'),el('small',(own?'Ваш персонаж · ':'')+(turn?'Сейчас ходит':'Ожидает хода')));
  for(const [k,title] of [['hp','Боевое здоровье'],['stamina','Выносливость']]){
   const val=Math.max(0,Math.min(100,Number(f[k])||0)),meter=el('div',null,{class:'combat-meter'}),bar=el('div',null,{class:k});bar.style.width=val+'%';meter.append(bar);card.append(el('p',title+' · '+val+'/100'),meter);
  }
  card.append(el('small','Сила '+f.strength+' · Скорость '+f.speed+' · Ловкость '+f.agility+' · Выносливость '+f.endurance+(f.guard?' · Защита +4':'')));return card;
 }
 async function move(d,cid,action){
  if(activeBusy)return;if(['surrender','cancel'].includes(action)&&!confirm(action==='surrender'?'Сдаться и завершить поединок?':'Отменить поединок?'))return;
  activeBusy=true;try{await query(client.rpc('rpn_duel_action',{did:d.id,cid,move:action,expected:d.version}));await refresh(true)}catch(e){await refresh(true);throw e}finally{activeBusy=false}
 }
 function renderList(){
  list.replaceChildren(el('h3','Поединки и приглашения'));
  if(!duels.length)list.append(el('p','Пока нет поединков.'));
  const ordered=[...duels].sort((a,b)=>Number(['active','pending'].includes(b.status))-Number(['active','pending'].includes(a.status))||String(b.updated_at).localeCompare(String(a.updated_at)));
  for(const d of ordered){const incoming=d.status==='pending'&&d.opponent_owner===user.id,b=button((incoming?'Входящий вызов · ':'')+(d.fighter_a.name||'Персонаж')+' / '+(d.fighter_b.name||'Персонаж')+' · '+states[d.status],async()=>{selected=d.id;await refresh(true)});b.className='combat-list-row'+(d.id===selected?' selected':'');list.append(b)}
 }
 function renderPanel(){
  const d=duels.find(x=>x.id===selected);panel.replaceChildren();
  if(!d){panel.append(el('p','Выберите поединок из списка.'));return}
  panel.append(el('h3',states[d.status]),el('small',channels.find(c=>c.id===d.channel_id)?.name||'Локация недоступна'));
  const fighters=el('div',null,{class:'combat-fighters'});fighters.append(fighter(d.fighter_a,d.turn_id===d.challenger_id,d.challenger_owner===user.id),fighter(d.fighter_b,d.turn_id===d.opponent_id,d.opponent_owner===user.id));panel.append(fighters);
  if(d.status==='active')panel.append(el('p','Ход '+d.round_no+' · '+(d.turn_id===d.challenger_id?d.fighter_a.name:d.fighter_b.name)));
  if(d.winner_id)panel.append(el('h3','Победитель: '+(d.winner_id===d.challenger_id?d.fighter_a.name:d.fighter_b.name)));
  const {cid,moves}=combatMoves(d,user.id),controls=el('div',null,{class:'combat-actions'});
  const labels={accept:'Принять вызов',decline:'Отклонить',cancel:'Отозвать вызов',attack:'Силовая атака (12 В)',quick:'Быстрая атака (7 В)',guard:'Защита (+4)',rest:'Передышка',surrender:'Сдаться'};
  for(const a of moves)controls.append(button(labels[a],()=>move(d,cid,a)));
  if(d.status==='active'&&(cid||staff))controls.append(button('Отменить без результата',()=>move(d,cid,'cancel')));
  if(d.status==='pending'&&staff&&!moves.includes('cancel'))controls.append(button('Отменить вызов',()=>move(d,cid,'cancel')));
  if(d.status==='active'&&cid&&d.turn_id!==cid)panel.append(el('p','Ожидается ход соперника.'));
  panel.append(controls,el('h4','Журнал боя'));
  const journal=el('div',null,{class:'combat-journal'});for(const entry of logs){const row=el('div',null,{class:'combat-log-row'});row.append(el('strong',(entry.actor_id===d.challenger_id?d.fighter_a.name:d.fighter_b.name)+' · '+(actions[entry.action]||entry.action)),el('p',entry.body));if(entry.roll!=null)row.append(el('small','D20: '+entry.roll+' · Итог: '+entry.total+' · Защита: '+entry.defense+' · Урон: '+entry.damage));journal.append(row)}if(!logs.length)journal.append(el('p','Действий ещё нет.'));panel.append(journal);
 }
 let fetching=false;
 async function refresh(force=false){
  if(!host.isConnected)return;if(fetching){if(force)status.textContent='Обновление уже выполняется';return}
  fetching=true;try{
   const [d,c,l,ch]=await Promise.all([query(client.from('rpn_duels').select('*').order('updated_at',{ascending:false}).limit(100)),query(client.from('characters').select('id,name,owner_id,campaign_id').eq('world','Атака титанов').eq('status','approved').eq('life_state','active')),query(client.from('rpn_locations').select('character_id,channel_id,destination_id')),query(client.from('rp_channels').select('id,name').eq('closed',false))]);
   if(!host.isConnected)return;
   duels=d||[];chars=c||[];locs=l||[];channels=ch||[];
   if(!duels.some(x=>x.id===selected))selected=duels.find(x=>x.status==='active'||x.status==='pending')?.id||duels[0]?.id||null;
   logs=selected?await query(client.from('rpn_duel_log').select('*').eq('duel_id',selected).order('step',{ascending:false}).limit(100)):[];
   if(!host.isConnected)return;
   const signature=JSON.stringify([duels,chars,locs,channels,selected,logs]);
   if(force||first||signature!==lastSignature){renderSetup();renderList();renderPanel();lastSignature=signature;first=false}
   status.textContent='Автообновление каждые 5 секунд';
  }catch(e){if(!host.isConnected)return;status.textContent='Боевая система недоступна: '+(e.message||String(e));if(first){setup.replaceChildren(el('p','Если обновление ещё не установлено, выполните SQL-файл supabase/v070combat.sql.'));}}finally{fetching=false}
 }
 intro.append(button('Обновить',()=>refresh(true)));
 await refresh(true);
 const timer=setInterval(()=>{if(!host.isConnected){clearInterval(timer);return}if(!activeBusy)refresh()},5000);
}

import {gameDate,locationWeather,setGameCalendar} from '../weather.js?v=6074';

const clock=new Intl.DateTimeFormat('ru-RU',{timeZone:'Europe/Moscow',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
const dateFmt=new Intl.DateTimeFormat('ru-RU',{timeZone:'UTC',day:'numeric',month:'long',year:'numeric'});
const phases=[['night','Ночь'],['dawn','Рассвет'],['day','День'],['dusk','Сумерки']];
const seasonClass={'Зима':'winter','Весна':'spring','Лето':'summer','Осень':'autumn'};
const weatherClass={'Ясно':'clear','Переменная облачность':'partly','Пасмурно':'cloudy','Дождь':'rain','Туман':'fog','Сильный ветер':'wind','Гроза':'storm','Снег':'snow','Шторм':'sea-storm'};
export function atmosphereState(now,calendar,room,channels,overrides=[],underground=false){
 const h=(now.getUTCHours()+3)%24,phase=phases[h<5||h>=22?0:h<7?1:h<19?2:3],date=gameDate(calendar,now);
 const local=calendar&&date&&room?locationWeather(room,channels,now,{calendar,overrides}):null;
 return {clock:clock.format(now),date:date?dateFmt.format(date):null,phase:phase[0],phaseName:phase[1],weather:local,season:local?seasonClass[local.season]||'none':'none',condition:local?weatherClass[local.name]||'clear':'none',underground};
}
export function atmosphereController({client,query,el,map,surface,getContext}){
 const bar=el('div',null,{class:'atlas-atmosphere-bar'}),clockText=el('span'),weatherText=el('span'),stateText=el('small');
 bar.append(clockText,weatherText,stateText);
 let calendar=null,overrides=[],loaded=false,failed=false,enabled=true,animated=true,layer=null,signature='',busy=false;
 function paint(){
  if(!map.isConnected)return;
  const ctx=getContext(),s=atmosphereState(new Date(),calendar,ctx.room,ctx.channels,overrides,ctx.underground);
  clockText.textContent=s.clock+' МСК · '+(s.date||'Дата недоступна')+' · '+s.phaseName;
  const w=s.weather;
  weatherText.textContent=w?w.icon+' '+w.name+' · '+(w.temp>0?'+':'')+w.temp+' °C · '+w.season+(ctx.underground?' (на поверхности)':''):'Выберите локацию для местной погоды';
  stateText.textContent=failed?(loaded?'Последние полученные данные погоды':'Погода недоступна'):!loaded?'Загрузка игрового климата':ctx.overview?'Обзор территории: без местных погодных эффектов':ctx.underground?'Подземная карта: постоянное освещение':ctx.room?'Погода: '+ctx.room.name+(w?.region&&w.region!==ctx.room.name?' / '+w.region:''):'Нет игрового канала для определения погоды';
  if(!layer||layer.parentNode!==surface){layer=el('div',null,{class:'atlas-atmosphere','aria-hidden':'true'});for(const cls of ['atlas-season-tint','atlas-light-tint','atlas-weather-tint','atlas-precipitation','atlas-mist'])layer.append(el('div',null,{class:cls}));surface.append(layer);signature=''}
  const next=[enabled,animated,ctx.overview,ctx.underground,s.phase,s.season,s.condition,Boolean(w)].join('|');
  if(signature===next)return;signature=next;
  layer.className='atlas-atmosphere'+(!enabled||ctx.overview?' hidden':'')+(!animated?' still':'');
  layer.dataset.phase=ctx.underground?'underground':s.phase;
  layer.dataset.season=ctx.underground||!w?'none':s.season;
  layer.dataset.weather=ctx.underground||!w?'none':s.condition;
 }
 async function refresh(){
  if(busy||!map.isConnected)return;busy=true;
  try{const [cal,rows]=await Promise.all([query(client.from('rpn_calendar').select('*').eq('id',1).single()),query(client.from('rpn_weather').select('*'))]);if(!cal||!Array.isArray(rows))throw Error('Климат недоступен');calendar=cal;overrides=rows;setGameCalendar(cal);loaded=true;failed=false}catch{failed=true}finally{busy=false;paint()}
 }
 const timer=setInterval(()=>{if(!map.isConnected){clearInterval(timer);clearInterval(climateTimer);return}paint()},1000);
 const climateTimer=setInterval(refresh,30000);
 return {bar,paint,refresh,setEnabled(v){enabled=v;paint()},setAnimated(v){animated=v;paint()}};
}

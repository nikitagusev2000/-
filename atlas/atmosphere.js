import {cityLights} from './city-lights.js?v=6107';
import {terrainLights} from './terrain-lights.js?v=6107';
import {gameDate,locationWeather,setGameCalendar} from '../weather.js?v=6074';

const clock=new Intl.DateTimeFormat('ru-RU',{timeZone:'Europe/Moscow',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
const dateFmt=new Intl.DateTimeFormat('ru-RU',{timeZone:'UTC',day:'numeric',month:'long',year:'numeric'});
const phases=[['night','Ночь'],['dawn','Рассвет'],['day','День'],['dusk','Сумерки'],['evening','Вечер']];
const seasonClass={'Зима':'winter','Весна':'spring','Лето':'summer','Осень':'autumn'};
const weatherClass={'Ясно':'clear','Переменная облачность':'partly','Пасмурно':'cloudy','Дождь':'rain','Туман':'fog','Сильный ветер':'wind','Гроза':'storm','Снег':'snow','Шторм':'sea-storm'};
export function atmosphereState(now,calendar,room,channels,overrides=[],underground=false){
 const h=(now.getUTCHours()+3)%24,phase=phases[h<5||h>=22?0:h<7?1:h<19?2:h<20?3:4],date=gameDate(calendar,now);
 const local=calendar&&date&&room?locationWeather(room,channels,now,{calendar,overrides}):null;
 return {clock:clock.format(now),date:date?dateFmt.format(date):null,phase:phase[0],phaseName:phase[1],weather:local,season:local?seasonClass[local.season]||'none':'none',condition:local?weatherClass[local.name]||'clear':'none',underground};
}
const overviewLights={world:[[285,300,1],[810,340,1]],paradis:[[500,300,1],[500,500,1],[500,440,1],[665,300,1],[270,300,1],[500,160,1],[582,300,1],[418,300,1],[500,232,1],[335,300,1],[440,385,1]],marley:[[320,385,1],[240,490,1],[720,434,1],[680,175,1]]};
export function lightLevel(now){
 const t=(now.getUTCHours()+3)%24+now.getUTCMinutes()/60+now.getUTCSeconds()/3600;
 if(t>=19||t<5)return 1;
 if(t<7)return Math.max(0,1-(t-5)/2);
 return 0;
}
export function lightsFor(scene){return cityLights[scene]||terrainLights[scene]||overviewLights[scene]||[]}
function buildLighting(host,scene){
 const ns='http://www.w3.org/2000/svg',node=(tag,attrs)=>{const n=document.createElementNS(ns,tag);for(const [k,v] of Object.entries(attrs))n.setAttribute(k,String(v));return n};
 const svg=node('svg',{viewBox:'0 0 1000 700',preserveAspectRatio:'none',width:'100%',height:'100%','aria-hidden':'true',class:'atlas-light-svg'});
 const defs=node('defs',{}),grad=node('radialGradient',{id:'atlas-lantern-glow'});
 for(const [offset,color,opacity] of [['0%','#fff1bd',.95],['30%','#ffc26c',.45],['70%','#eaa34d',.12],['100%','#d58b3c',0]])grad.append(node('stop',{offset,'stop-color':color,'stop-opacity':opacity}));
 defs.append(grad);svg.append(defs);
 for(const [x,y,kind] of lightsFor(scene)){
 const radius=kind===2?29:kind===1?17:5.5;
 svg.append(node('circle',{cx:x,cy:y,r:radius,fill:'url(#atlas-lantern-glow)',opacity:kind===0?.62:1}));
 if(kind===0)svg.append(node('rect',{x:x-1.1,y:y-.7,width:2.2,height:1.4,rx:.3,fill:'#fff0b0',opacity:.95}));
 else svg.append(node('circle',{cx:x,cy:y,r:kind===2?3.3:2.2,fill:kind===2?'#ffe0a0':'#fff3c9'}));
 }
 host.replaceChildren(svg);
}
export function atmosphereController({client,query,el,map,surface,getContext}){
 const bar=el('div',null,{class:'atlas-atmosphere-bar'}),clockText=el('span'),weatherText=el('span'),stateText=el('small');
 bar.append(clockText,weatherText,stateText);
 let calendar=null,overrides=[],loaded=false,failed=false,enabled=true,animated=true,layer=null,lightHost=null,lightScene=null,requestedScene=null,signature='',busy=false;
 function paint(){
  if(!map.isConnected)return;
  const now=new Date(),ctx=getContext(),s=atmosphereState(now,calendar,ctx.room,ctx.channels,overrides,ctx.underground);
  clockText.textContent=s.clock+' МСК · '+(s.date||'Дата недоступна')+' · '+s.phaseName;
  const w=s.weather;
  weatherText.textContent=w?w.icon+' '+w.name+' · '+(w.temp>0?'+':'')+w.temp+' °C · '+w.season+(ctx.underground?' (на поверхности)':''):'Выберите локацию для местной погоды';
  stateText.textContent=failed?(loaded?'Последние полученные данные погоды':'Погода недоступна'):!loaded?'Загрузка игрового климата':ctx.overview?'Обзор территории: освещение по времени, без местных осадков':ctx.underground?'Подземная карта: постоянное освещение':ctx.room?'Погода: '+ctx.room.name+(w?.region&&w.region!==ctx.room.name?' / '+w.region:''):'Нет игрового канала для определения погоды';
  if(!layer){layer=el('div',null,{class:'atlas-atmosphere','aria-hidden':'true'});for(const cls of ['atlas-season-tint','atlas-light-tint','atlas-weather-tint','atlas-night-lights','atlas-precipitation','atlas-mist']){const n=el('div',null,{class:cls});layer.append(n);if(cls==='atlas-night-lights')lightHost=n}signature='';lightScene=null}if(layer.parentNode!==surface)surface.append(layer);
  const scene=ctx.scene||'';const level=ctx.underground||!enabled?0:lightLevel(now);if(requestedScene!==scene){lightHost.replaceChildren();lightScene=null;requestedScene=scene}if(level>0&&lightScene!==scene){buildLighting(lightHost,scene);lightScene=scene}const opacity=String(level);if(lightHost.style.opacity!==opacity)lightHost.style.opacity=opacity;const next=[enabled,animated,ctx.overview,ctx.underground,s.phase,s.season,s.condition,Boolean(w),scene].join('|');
  if(signature===next)return;signature=next;
  layer.className='atlas-atmosphere'+(!enabled?' hidden':'')+(!animated?' still':'');
  layer.dataset.phase=ctx.underground?'underground':s.phase;
  layer.dataset.season=ctx.underground||ctx.overview||!w?'none':s.season;
  layer.dataset.weather=ctx.underground||ctx.overview||!w?'none':s.condition;
 }
 async function refresh(){
  if(busy||!map.isConnected)return;busy=true;
  try{const [cal,rows]=await Promise.all([query(client.from('rpn_calendar').select('*').eq('id',1).single()),query(client.from('rpn_weather').select('*'))]);if(!cal||!Array.isArray(rows))throw Error('Климат недоступен');calendar=cal;overrides=rows;setGameCalendar(cal);loaded=true;failed=false}catch{failed=true}finally{busy=false;paint()}
 }
 const timer=setInterval(()=>{if(!map.isConnected){clearInterval(timer);clearInterval(climateTimer);return}paint()},1000);
 const climateTimer=setInterval(refresh,30000);
 return {bar,paint,refresh,setEnabled(v){enabled=v;paint()},setAnimated(v){animated=v;paint()}};
}

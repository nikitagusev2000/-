import {districtAnchors} from './district-anchors.js?v=61061';
// Artwork has its own coordinate space (1000 × 700). Game IDs and saved coordinates remain in Supabase.
export const atlasScenes=Object.freeze({
  world:'world.svg',
  paradis:'paradis.svg',
  'marley-city':'marley-city.svg',
  shiganshina:'shiganshina.svg',
  trost:'trost.svg',
  mitras:'mitras.svg',
  stohess:'stohess.svg',
  orvud:'orvud.svg',
  karanes:'karanes.svg',
  krolva:'krolva.svg',
  utopia:'utopia.svg',
  yarkel:'yarkel.svg',
  quinta:'quinta.svg',
  'underground':'underground.svg',
  'giant-forest':'giant-forest.svg',
  'paradis-coast':'paradis-coast.svg',
  'outside-walls':'outside-walls.svg',
  'rural-lands':'rural-lands.svg',
  'ragako':'ragako.svg',
  'utgard':'utgard.svg',
  'wall-maria':'wall-maria.svg',
  'wall-rose':'wall-rose.svg',
  'wall-sina':'wall-sina.svg',
  'training-ground':'training-ground.svg',
  'barracks':'barracks.svg',
  'cadet-camp':'cadet-camp.svg',
  marley:'marley.svg',
  'marley-mainland':'marley-mainland.svg',
  'marley-port':'marley-port.svg',
  'marley-base':'marley-base.svg'
});
export function sceneId(faction,district){
  if(faction==='Мир'&&!district)return 'world';
  if(faction==='Парадиз'&&!district)return 'paradis';
  if(faction==='Марли')return district?({'Город Марли':'marley-city','Материк Марли':'marley-mainland','Порт Марли':'marley-port','Военная база':'marley-base'})[district]||null:'marley';
  if(faction==='Парадиз'&&district)return ({'Шиганшина':'shiganshina','Трост':'trost','Митрас':'mitras','Стохесс':'stohess','Орвуд':'orvud','Каранес':'karanes','Крольва':'krolva','Кролва':'krolva','Утопия':'utopia','Яркель':'yarkel','Квинта':'quinta','Подземный город':'underground','Лес гигантских деревьев':'giant-forest','Побережье Парадиза':'paradis-coast','За стенами':'outside-walls','Сельские земли':'rural-lands','Рагако':'ragako','Утгард':'utgard','Стена Мария':'wall-maria','Стена Роза':'wall-rose','Стена Сина':'wall-sina','Тренировочная площадка':'training-ground','Казармы':'barracks','Кадетский лагерь':'cadet-camp'})[district]||null;
  return null;
}
export function drawScene(svg,target,faction,district){
  const id=sceneId(faction,district),file=atlasScenes[id];
  if(!file)return false;
  const image=svg('image',{href:new URL('./maps/'+file+'?v=61061',import.meta.url).href,x:0,y:0,width:1000,height:700,preserveAspectRatio:'none'});
  target.append(image);
  return true;
}
export function marleyAnchor(name,fullPath,index=0){
  const n=name.toLowerCase(),lib=/либер/i.test(fullPath);
  if(lib){
    if(/пропуск|ворот/.test(n))return [34.5,71.5];
    if(/рынок|торгов/.test(n))return [23,71];
    if(/таверн/.test(n))return [16,65];
    if(/казарм/.test(n))return [28,60];
    if(/жил|дом/.test(n))return [26,82];
    if(/улиц/.test(n))return [20,76];
    return [[19,63],[29,76],[15,83],[30,85]][index%4];
  }
  if(/администр|правитель/.test(n))return [48,18];
  if(/госпитал|больниц/.test(n))return [67,19];
  if(/железнодор|вокзал/.test(n))return [88,27];
  if(/промышлен|фабрик/.test(n))return [87,18];
  if(/площад/.test(n))return [65.2,40.7];
  if(/торгов|рынок/.test(n))return [65,86];
  if(/жил|дом/.test(n))return [46,41];
  return [[28,18],[47,64],[84,64],[90,86]][index%4];
}

// Positions follow the artwork; database overrides still take precedence.
export function cityAnchor(district,name,fullPath,index=0){
 const n=name.toLowerCase(),p=fullPath.toLowerCase();
 const id=sceneId('Парадиз',district);
 const zones=districtAnchors[id];
 if(zones){
   const type=/ворот|пропуск/.test(n)?'gate':/площад/.test(n)?'square':/собор|церк|храм/.test(n)?'church':/казарм|гарнизон|штаб|плац|трениров/.test(n)?'military':/склад/.test(n)?'warehouse':/рынок|торгов/.test(n)?'market':/сад|парк/.test(n)?'garden':/поле|ферм|угод/.test(n)?'field':/особняк|дворян/.test(n)?'manor':'homes';
   const choices=zones[type]||zones.homes||zones.square;
   return type==='gate'&&zones.gate?zones.gate[/внутрен/.test(n)?0:1]:choices[index%choices.length];
 }
 if(!['shiganshina','trost','mitras'].includes(id))return null;
 const fallback=id==='mitras'?[[33,34],[66,36],[34,66],[67,65],[22,51],[78,51]]:[[24,32],[40,32],[60,32],[76,42],[29,69],[42,72],[58,72],[74,69]];
 const match=(re)=>re.test(n)||re.test(p.split(' / ').slice(1).join(' / '));
 if(id==='mitras'){
  if(match(/дворец|королевск/))return [50,49];
  if(match(/сад|парк/))return [50,60];
  if(match(/собор|церк|храм/))return [31,54];
  if(match(/рынок|торгов/))return [75,64];
  if(match(/ворот/))return [50,/север/.test(p)?9:91.7];
  if(match(/площад/))return [50,60];
  if(match(/особняк|богат|аристократ/))return [66,33];
 }else if(id==='shiganshina'){
  if(match(/мост/))return [50,39.3];
  if(match(/рынок|торгов|площад/))return [38.7,48];
  if(match(/казарм|гарнизон|штаб|плац/))return [76,30];
  if(match(/сад|парк/))return [61,69];
  if(match(/ворот/))return [50,/внутрен|север/.test(p)?20:91];
  if(match(/склад/))return [76,48];
  if(match(/таверн/))return [23,48];
 }else{
  if(match(/площад/))return [50,50];
  if(match(/рынок|торгов/))return [23,31];
  if(match(/казарм|гарнизон|штаб/))return [76,30];
  if(match(/плац|трениров/))return [75,68];
  if(match(/ворот/))return [50,/внутрен|север/.test(p)?20:91];
  if(match(/сад|парк/))return [40,82];
  if(match(/склад/))return [75,48];
  if(match(/таверн/))return [40,48];
 }
 return fallback[index%fallback.length];
}

// Coordinates correspond to the individual terrain illustrations.
export function specialAnchor(faction,district,name,index=0){
 const id=sceneId(faction,district),n=name.toLowerCase();
 const tables={
  'marley-mainland':[[/поселен|деревн|материк/,[50,50]],[/железн|вокзал/,[59,82]],[/гор/,[53,21]],[/пол|ферм|сельск/,[17,70]]],
  'marley-port':[[/берег/,[51,87]],[/причал|порт/,[42,42]],[/склад/,[68.5,34]],[/вокзал|железн/,[81.5,83]],[/улиц|жил/,[89.5,43]]],
  'marley-base':[[/сбор|плац|база/,[50,53.5]],[/окрест/,[12,55]],[/казарм/,[35.5,29]],[/штаб/,[64,29]],[/склад/,[71.6,52]],[/ворот|въезд/,[50,84]],[/учеб|трениров/,[28,53]]],
  'cadet-camp':[[/ворот/,[50,80]],[/казарм|спаль/,[30.5,31]],[/столов/,[49.2,27]],[/штаб|инструктор/,[68.8,27]],[/препят/,[29.8,55]],[/упм/,[69.7,55]],[/лазарет|мед/,[30.9,74]],[/арсенал|склад/,[69.1,74]],[/лес/,[89.5,49]],[/плац|трениров/,[50.5,55]]],
  underground:[[/таверн/,[81,24.3]],[/переул/,[21,78.6]],[/жил|дом/,[21,28.6]],[/нижн|тоннел/,[79,76.6]],[/галере|площад|подзем/,[51,46.3]]],
  'giant-forest':[[/лагер|стоянк/,[77,76]],[/троп|пут/,[27,60]],[/поля|лес/,[50,50]]],
  'paradis-coast':[[/берег|пляж|побереж/,[40.4,50]],[/троп|дорог/,[60,66.4]]],
  'outside-walls':[[/лагер|стоянк|сбор/,[42,55.7]],[/гор/,[75,24.3]],[/лес/,[16,32.9]],[/дорог|троп/,[30,52]]],
  'rural-lands':[[/сбор|деревн|поселен|сельские/,[50,50]],[/окрест|пол|угод|ферм/,[21,28.3]]],
  ragako:[[/сбор|рагако|центр/,[50,50]],[/окрест|пол|ферм/,[80,81.4]]],
  utgard:[[/сбор/,[50,77.7]],[/окрест/,[25,54]],[/двор/,[50,60]],[/замок|утгард/,[50,46]]],
  'training-ground':[[/казарм/,[38,33]],[/препят/,[50,72]],[/плац|трениров/,[50,55.7]]],
  barracks:[[/жил|спаль/,[34,33]],[/служеб|склад/,[64,65]],[/двор|казарм/,[50,50]]]
 };
 if(id?.startsWith('wall-')){
  if(/ворот|пропуск/.test(n))return [50,49.3];
  if(/башн/.test(n))return [35.2,48];
  if(/внутрен/.test(n))return [50,76];
  if(/наруж|внеш/.test(n))return [50,23];
  return [[25.3,47.4],[50,49.3],[74.8,51.1]][index%3];
 }
 const list=tables[id];if(!list)return null;
 return list.find(([re])=>re.test(n))?.[1]||list[index%list.length][1];
}

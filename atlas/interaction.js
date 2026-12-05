// Interactive zones are independent of artwork and never grant access to a room.
const R=(name,x,y,w,h,match)=>({name,d:'M'+x+' '+y+'h'+w+'v'+h+'h-'+w+'Z',match});
const E=(name,x,y,rx,ry,match)=>({name,d:'M'+(x-rx)+' '+y+'a'+rx+' '+ry+' 0 1 0 '+(rx*2)+' 0a'+rx+' '+ry+' 0 1 0 -'+(rx*2)+' 0Z',match});
const zones={
 'marley-city':[
 {name:'Либерио',d:'M145 372L315 370 367 428 344 621 112 631 98 514Z',match:/либер/i},
 R('Промышленный район',790,60,175,140,/промышлен|фабрик|вокзал|железнодор/i),
 {name:'Центральная площадь',d:'M579 230L728 230 740 315 686 348 579 327Z',match:/площад/i},
 R('Административный район',420,60,165,130,/администр|правитель/i),
 R('Торговый район',562,544,160,120,/торгов|рынок/i)],
 shiganshina:[
 {name:'Рынок',d:'M321 267L447 288 464 356 437 405 323 381Z',match:/рынок|торгов|площад/i},
 {name:'Гарнизон',d:'M690 160L824 160 824 257 705 255Z',match:/казарм|гарнизон|штаб/i},
 {name:'Городской сад',d:'M551 416L671 420 688 503 622 562 549 534Z',match:/сад|парк/i}],
 trost:[
 {name:'Торговые ряды',d:'M155 162L302 162 324 224 260 279 155 267Z',match:/рынок|торгов/i},
 {name:'Казармы',d:'M694 162L843 162 838 270 703 255Z',match:/казарм|гарнизон|штаб/i},
 R('Главная площадь',474,286,52,127,/площад/i),
 {name:'Военный двор',d:'M700 428L816 410 785 501 708 548 682 502Z',match:/плац|трениров/i}],
 mitras:[E('Королевский дворец',500,350,91,63,/дворец|королевск/i),E('Дворцовый сад',500,418,85,30,/сад|парк/i)],
 'cadet-camp':[
 R('Казармы',235,158,135,125,/казарм|спаль/i),R('Столовая',430,155,125,82,/столов/i),R('Штаб инструкторов',635,155,110,77,/штаб|инструктор/i),R('Плац',410,324,190,128,/^плац$/i),R('Полоса препятствий',236,325,125,126,/препят/i),R('Площадка УПМ',646,323,103,130,/упм/i),R('Лазарет',255,488,115,76,/лазарет|мед/i),R('Арсенал',635,485,115,76,/арсенал|склад/i),E('Лесной полигон',895,345,62,54,/лес/i)],
 underground:[E('Жилые пещеры',210,200,143,110,/жил|дом/i),E('Главная галерея',510,324,165,130,/галере|подзем/i),E('Таверна',810,170,118,90,/таверн/i),E('Переулки',210,550,130,100,/переул/i),E('Нижние галереи',790,536,138,106,/нижн|тоннел/i)],
 'giant-forest':[E('Поляна',500,350,96,75,/поля|^лес гигантских деревьев$/i),E('Лагерь',770,530,83,64,/лагер|стоянк/i)],
 'marley-port':[R('Причалы',310,145,245,345,/порт|причал/i),R('Склады',610,95,140,493,/склад/i)],
 'marley-base':[R('Место сбора',360,318,280,110,/сбор|плац/i),R('Казармы',240,150,285,80,/казарм/i),R('Штаб',570,150,185,80,/штаб/i)],
 utgard:[{name:'Замок',d:'M348 232L653 225 682 463 510 504 318 460Z',match:/замок|утгард|двор/i}]
};
export function roomKind(name,fullPath=''){
 const n=name.toLowerCase();
 if(/ворот|пропуск|въезд|мост/.test(n))return ['access','Входы и переходы','↔'];
 if(/казарм|гарнизон|штаб|арсенал|плац|трениров|упм|препят|полигон/.test(n))return ['military','Военные и учебные','⚑'];
 if(/рынок|торгов|склад|фабрик|промышлен/.test(n))return ['trade','Торговля и производство','¤'];
 if(/таверн|столов|трактир/.test(n))return ['rest','Отдых и питание','☕'];
 if(/лазарет|госпитал|больниц|медпункт/.test(n))return ['medical','Медицина','+'];
 if(/лес|поля|сад|парк|берег|окрест|троп|сельск/.test(n))return ['nature','Природа и окрестности','♣'];
 if(/жил|дом|особняк|спаль/.test(n))return ['homes','Жилые районы','⌂'];
 return ['other','Другие локации','◇'];
}
export function zoneList(scene,rooms,positions,path){
 const taken=new Set(),result=[];
 for(const z of zones[scene]||[]){
  const matches=rooms.filter(c=>!taken.has(c.id)&&(z.match.test(c.name)||(z.name==='Либерио'&&z.match.test(path(c)))));
  if(!matches.length)continue;
  matches.forEach(c=>taken.add(c.id));
  result.push({name:z.name,d:z.d,ids:matches.map(c=>c.id),approximate:false});
 }
 // Other maps use small location-centered zones, not invented official district boundaries.
 const clusters=new Map();
 for(const c of rooms){if(taken.has(c.id))continue;const p=positions.get(c.id);if(!p)continue;const key=p.x.toFixed(1)+':'+p.y.toFixed(1);if(!clusters.has(key))clusters.set(key,{p,rooms:[]});clusters.get(key).rooms.push(c)}
 for(const {p,rooms:rs} of clusters.values()){
  const z=E(rs.length===1?rs[0].name:roomKind(rs[0].name)[1],p.x*10,p.y*7,21,17);
  result.push({name:z.name,d:z.d,ids:rs.map(c=>c.id),approximate:true});
 }
 return result;
}
export function rankRooms(rooms,q,path,occupants){
 const words=q.trim().toLowerCase().split(/\s+/).filter(Boolean);
 return rooms.map(c=>{const n=c.name.toLowerCase(),p=path(c).toLowerCase(),people=occupants(c.id).map(x=>x.name.toLowerCase()).join(' ');if(!words.every(w=>(p+' '+people).includes(w)))return null;return {c,score:words.reduce((s,w)=>s+(n===w?9:n.includes(w)?5:people.includes(w)?3:1),0)}}).filter(Boolean).sort((a,b)=>b.score-a.score||a.c.name.localeCompare(b.c.name,'ru')).map(x=>x.c);
}

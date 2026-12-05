// Pure atlas utilities; no database writes.
export function coordinate(value,fallback=50){
 if(value===null||value===undefined||value==='')return fallback;
 const n=Number(value);return Number.isFinite(n)?Math.max(0,Math.min(100,n)):fallback;
}
export function snapshot(rows,keys){
 return JSON.stringify(rows.map(row=>keys.map(k=>row[k]??null)).sort((a,b)=>JSON.stringify(a).localeCompare(JSON.stringify(b))));
}
export function atlasIndexes(channels,people,locations){
 const byChannel=new Map(channels.map(c=>[c.id,c])),byPerson=new Map(people.map(c=>[c.id,c])),occupants=new Map(),paths=new Map();
 for(const l of locations){const p=byPerson.get(l.character_id);if(l.destination_id||!p)continue;if(!occupants.has(l.channel_id))occupants.set(l.channel_id,[]);occupants.get(l.channel_id).push(p)}
 function path(c){if(paths.has(c.id))return paths.get(c.id);let p=c;const names=[],seen=new Set();while(p&&!seen.has(p.id)){seen.add(p.id);names.unshift(p.name);p=byChannel.get(p.parent_id)}const result=names.join(' / ');paths.set(c.id,result);return result}
 return {byChannel,byPerson,path,occupants:id=>occupants.get(id)||[]};
}
export function readAtlasPrefs(storage,key){
 const defaults={routes:true,labels:false,zones:true,atmosphere:true,animation:true,occupied:false};
 try{const raw=JSON.parse(storage.getItem(key)||'{}');for(const k of Object.keys(defaults))if(typeof raw?.[k]==='boolean')defaults[k]=raw[k]}catch{}
 return defaults;
}
export function saveAtlasPrefs(storage,key,prefs){try{storage.setItem(key,JSON.stringify(prefs))}catch{}}

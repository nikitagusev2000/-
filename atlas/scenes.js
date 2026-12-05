// Artwork has its own coordinate space (1000 × 700). Game IDs and saved coordinates remain in Supabase.
export const atlasScenes=Object.freeze({
  world:'world.svg',
  paradis:'paradis.svg',
  'marley-city':'marley-city.svg'
});
export function sceneId(faction,district){
  if(faction==='Мир'&&!district)return 'world';
  if(faction==='Парадиз'&&!district)return 'paradis';
  if(faction==='Марли'&&district==='Город Марли')return 'marley-city';
  return null;
}
export function drawScene(svg,target,faction,district){
  const id=sceneId(faction,district),file=atlasScenes[id];
  if(!file)return false;
  const image=svg('image',{href:new URL('./maps/'+file+'?v=61001',import.meta.url).href,x:0,y:0,width:1000,height:700,preserveAspectRatio:'none'});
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

export async function campaignHub({client,user,role,root,el,button,field,choice,query,heading,stats,notice}){
heading('Игровой центр');if(!client||!user){root.append(el('p','Войдите в аккаунт'));return}
const staff=['admin','master'].includes(role),admin=role==='admin',legacy='00000000-0000-4000-8000-000000000001';
const res=await client.from('rpn_campaigns').select('*');if(res.error){root.append(el('p','Для игрового центра установите SQL v04. Старые анкеты доступны как прежде.'));return}
const campaigns=res.data, top=el('section'),area=el('section');root.append(top,area);const campaign=choice(top,'Кампания','campaign',campaigns[0]?.id,campaigns.map(c=>c.id));for(const o of campaign.options){const c=campaigns.find(x=>x.id===o.value);if(c)o.textContent=c.name+' · '+c.world}
if(admin){const n=field(top,'Новая кампания','newname'),w=field(top,'Вселенная','newworld');top.append(button('Создать кампанию',async()=>{if(!n.value.trim()||!w.value.trim())throw Error('Заполните название и вселенную');await query(client.from('rpn_campaigns').insert({name:n.value.trim(),world:w.value.trim()}));await campaignHub({client,user,role,root,el,button,field,choice,query,heading,stats,notice})}))}
const definitions={
titan:['Анкета титана',['Рост, м','Регенерация','Выносливость','Трансформации','Способности','Слабости','Год наследования','Изображение URL',...stats]],
skill:['Навыки',['Уровень 1–10','Описание']],
race_rule:['Расовые правила',['Раса','Условие','Бонусы','Описание']],
injury:['Ранения и лечение',['Часть тела','Тип травмы','Тяжесть','Лечение','Штрафы','Состояние']],
equipment:['Инвентарь',['Количество','Прочность','Вес','Экипирован','Описание']],
unit:['Подразделения',['Фракция','Командир','Подчинённые','Описание']],
rank:['Звания и повышения',['Звание','Подразделение','Дата','Основание']],
quest:['Задания',['Цель','Награда XP','Статус','Исполнитель']],
economy:['Экономика',['Сумма','Валюта','Основание']],
relationship:['Отношения',['Персонаж','Тип связи','Описание']],
reputation:['Репутация',['Фракция','Значение','Описание']],
achievement:['Достижения',['Дата','Описание']],
diary:['Личный дневник',['Игровая дата','Запись']],
gallery:['Галерея',['URL изображения','Подпись']],
calendar:['Календарь',['Игровая дата','Событие']],
map:['Карта мира',['Регион','Координаты','URL карты','Описание']],
npc:['NPC',['Роль','Фракция','Описание','Состояние']]
};
const kind=choice(top,'Раздел','kind','titan',Object.keys(definitions));for(const o of kind.options)if(definitions[o.value])o.textContent=definitions[o.value][0];
async function render(){area.replaceChildren();const cid=campaign.value,k=kind.value;if(!cid||!definitions[k])return;const [label,fields]=definitions[k];const all=await query(client.from('characters').select('*'));const chars=all.filter(c=>(c.campaign_id||legacy)===cid);const own=chars.filter(c=>c.owner_id===user.id);const records=await query(client.from('rpn_records').select('*').eq('campaign_id',cid).eq('kind',k).order('created_at',{ascending:false}));area.append(el('h3',label));const global=['race_rule','unit','quest','calendar','map','npc'].includes(k);
function edit(record={}){const form=el('article');const name=field(form,'Название','title',record.title||'');const who=choice(form,'Персонаж','character',record.character_id||'',(staff?chars:own).map(c=>c.id));for(const o of who.options){const c=chars.find(x=>x.id===o.value);if(c)o.textContent=c.name}who.required=!global;const inputs=fields.map(key=>[key,field(form,key,key,record.body?.[key]||'','textarea')]);form.append(button('Сохранить',async()=>{if(!name.value.trim()||(!global&&!who.value))throw Error('Заполните название и персонажа');const row={campaign_id:cid,kind:k,character_id:who.value||null,title:name.value.trim(),body:Object.fromEntries(inputs.map(([key,i])=>[key,i.value]))};await query(record.id?client.from('rpn_records').update(row).eq('id',record.id):client.from('rpn_records').insert(row));await render()}));area.prepend(form)}
if(staff||['diary','gallery','relationship'].includes(k))area.append(button('Добавить запись',()=>edit()));
for(const record of records){const a=el('article');a.append(el('h3',record.title),el('small',chars.find(c=>c.id===record.character_id)?.name||'Кампания'));for(const [key,value] of Object.entries(record.body||{})){a.append(el('p',key+': '+value));if(key.includes('URL')&&/^https:\/\//i.test(value)){const link=el('a','Открыть изображение',{href:value,target:'_blank',rel:'noopener noreferrer'});a.append(link)}}if(staff||record.owner_id===user.id&&['diary','gallery','relationship'].includes(k)){a.append(button('Редактировать',()=>edit(record)),button('Удалить',async()=>{if(confirm('Удалить запись?')){await query(client.from('rpn_records').delete().eq('id',record.id));await render()}}))}area.append(a)}
const progress=el('article');progress.append(el('h3','Уровни и опыт'));for(const c of chars){const xp=Math.max(0,Number(c.details?.xp)||0);progress.append(el('p',c.name+' · Уровень '+(1+Math.floor(xp/200))+' · '+xp+' XP · до следующего '+(200-xp%200)))}area.append(progress);
if(admin){area.append(button('Экспорт доступных данных кампании',async()=>{const rows=await query(client.from('rpn_records').select('*').eq('campaign_id',cid));const blob=new Blob([JSON.stringify({campaign:campaigns.find(c=>c.id===cid),characters:chars,records:rows},null,2)],{type:'application/json'});const url=URL.createObjectURL(blob),a=el('a',null,{href:url,download:'rpn-campaign-'+cid+'.json'});a.click();URL.revokeObjectURL(url)}))}
}campaign.onchange=()=>render().catch(e=>notice.textContent=e.message);kind.onchange=campaign.onchange;await render();
}
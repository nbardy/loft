// One offline page for the mounted work and the camera tests between
// sheets. Use completed receipts, never a count from a proposed plan.
import {readFileSync,writeFileSync,readdirSync,existsSync,statSync,renameSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {mkdirSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {cutting} from './cutting.mjs'
import {book} from './book.mjs'
import {packets} from './packets.mjs'
import {spray} from './spray.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const at=p=>resolve(root,p)
const read=p=>JSON.parse(readFileSync(at(p),'utf8'))
const text=name=>readFileSync(new URL(name,import.meta.url),'utf8')
const movies=[
 ['overbank','Over the ridge','Two courses, cut together. Catch the red fold in the first rise and look for the sail climbing away from the last turn.','dailies0/dailies0020.webp'],
 ['descent','The dive','The head enters the far bank. The last rings are still pulling through the first one.','aftersail0/aftersail0006.webp'],
 ['draught','Feeding at the bank','Follow the opening between the two low tips. Sand starts moving before the lip reaches the slope.','firstcut0/firstcut0022.webp'],
 ['performance','First performance','The original timing of the breach, turn and contraction.','action3/action3006.webp'],
 ['feed','Early feeding study','A closer view of the moving bank.','mouthful/mouthful004.webp'],
 ['orbit','Clay turn','Watch the three ends pass one another without colour or dust.','clay/c01.webp']
]
function tags({number,group,set,title,caption}){
 const a=[['','Form','Movement','Materials','Light & colour'][group]]
 const words=[set,title,caption].join(' ')
 if(/sand|dune|wake|dust|avalanche|throw|launch|grain|debris|bank|eruption|shower|deposit|clump|grit|flight|plume|spill|plough|cohesion|spray|\bfan\b|\bbed\b|curtain|displac|ballistic|\bflow\b|intake|eject|silt|landslide|ricochet|slip|trench|skirt|mud|fines|reservoir|coarse|siphon|vent\b|sheet of|pour|\bstream/i.test(words))a.push('Sand')
 if(/dent|teeth|gum\b|enamel|platelet|tooth|\bcrown\b|replacement|socket|\branks?\b|molar|\bcusp/i.test(words))a.push('Teeth')
 if(/camera|iris|lens|focus|shutter|sail|traveller|skiff|glass|aperture|framing|focal|film|exposure|f\/|tripod|shot\b|wide view/.test(words.toLowerCase())||[457,458,459,483,484].includes(+number))a.push('Camera')
 return a
}
function journal(){
 const raw=text('../../../scenes/salt_maw/RESEARCH.md')
 return [...raw.matchAll(/^## (\d+) · (.+)$/gm)].map((m,i,a)=>[m[1],m[2],raw.slice(m.index+m[0].length,a[i+1]?.index).trim()])
}
const first=new Map(Object.entries({clay:1,combed:14,turnedge:13,hazebank:3,terra:8,aftersail0:6,beforegust0:17,oldorb:14,occluded:14,schism:8,presshead:37,lowfall:17,firstcut0:22,firstcut1:22,firstcut2:11,uneven:8,brighttooth0:24,brighttooth1:7,rush0:24,rush1:19,rush2:28,heatspot:20,knuckle:22,redvault:19}))
for(const [set,index] of Object.entries({updraft:20,midflight:15,vaultfall:14,lamina0:18,lamina1:4}))first.set(set,index)
for(const [set,index] of Object.entries({landshot0:18,landshot1:19,landshot2:22,clasp:11,bellylift:18,ripplefold:15,headarc:17}))first.set(set,index)
for(const [set,index] of Object.entries({intaglio:1,redcut:9,silverpoint:11,underprint:7,breachcut0:25,breachcut1:11,dailies0:20,dailies1:21,dailies2:26}))first.set(set,index)
for(const [set,index] of Object.entries({edgebook:3,longitudinal:12,suture:1,cutwall:2,platecore:3,parasol:7,bankdust:7,sandcoat:28,lowcard:17,bankrim:10,topcoat:17,windshear:11}))first.set(set,index)
for(const [set,index] of Object.entries({shoulderturn:14,halfswing:19,swayline:34}))first.set(set,index)
for(const [set,index] of Object.entries({forecut:24,hindcut:15}))first.set(set,index)
for(const [set,index] of Object.entries({turnpad:12,saddlecrease:27}))first.set(set,index)
for(const [set,index] of Object.entries({uppercut:25,bookfront:2}))first.set(set,index)
for(const [set,index] of Object.entries({pinholes:17,shingle:17}))first.set(set,index)
for(const [set,index] of Object.entries({archivolt:14,intrados:17,lipshade:36,swayhood:20}))first.set(set,index)
for(const [set,index] of Object.entries({rimarc:21,halfarc:26,westward:18,turnhood:20}))first.set(set,index)
for(const [set,index] of Object.entries({upturn:11,hookface:16}))first.set(set,index)
for(const [set,index] of Object.entries({innerivory:17,succession:9}))first.set(set,index)
for(const [set,index] of Object.entries({highdust:13,slantarc:17,scarp:18}))first.set(set,index)
for(const [set,index] of Object.entries({palm:28,skewtip:31,roundfan:28,bentfan:32,lowpad:12,edgewidth:7}))first.set(set,index)
first.set('bookfall',4)
// Use a separate small exposure for the entire wall. Opening 700
// original images at once can exhaust a phone before the first tap.
function wall(entries,proofs,link){
 const covers={}
 mkdirSync(at('vignettes'),{recursive:true})
 for(const {set,rows,proof} of [...entries,...proofs]){
   const i=proof?0:first.get(set)??Math.floor((rows.length-1)/2)
   assert(i>=0&&i<rows.length,set)
   const file=at(set+'/'+rows[i][0])
   const target='vignettes/'+set+'.'+i+'.webp'
   const out=at(target)
   if(!existsSync(out)||statSync(out).mtimeMs<statSync(file).mtimeMs){
      const temp=out+'.'+process.pid+'.webp'
      execFileSync('magick',['-limit','thread','1',file,'-thumbnail','254x222>','-quality','95',temp])
      renameSync(temp,out)
   }
   covers[set]=[i,link(target)]
 }
 return covers
}
export function logbook(assets){
 const registered=readFileSync(at('catalog.js'),'utf8')
 const {entries}=JSON.parse(registered.slice('window.catalog='.length,-2))
 const mounted=new Set(entries.map(b=>b.set))
 const proofs=[]
 const dates={}
 const link=(file)=>{
   assert(!file.includes('..')&&existsSync(at(file)),'Missing '+file)
   assets.add(file)
   return file
 }
 const time=file=>Math.round(statSync(at(file)).mtimeMs)
 for(const b of entries){
    dates[b.set]=[time(b.set+'/'+b.rows.at(-1)[0]),tags(b)]
 }
 for(const set of readdirSync(root)){
    if(mounted.has(set)||!existsSync(at(set+'/manifest.json')))continue
    const list=read(set+'/manifest.json')
    if(!list.length||list[0].args?.frame!=null)continue
    const rows=list.map(({args:{out,size,t},label})=>{
       assert(/^[\w.-]+\.(png|webp)$/.test(out))
       link(set+'/'+out)
       return [out,label||out,size,t]
    })
    const stamp=time(set+'/'+rows.at(-1)[0])
    const proof=link(set+'/manifest.json')
    proofs.push({set,rows,stamp,proof})
 }
 proofs.sort((a,b)=>b.stamp-a.stamp)
 const films=[]
 for(const [key,name,caption,poster] of movies){
    if(!existsSync(at(key+'/stream.json'))||!existsSync(at(key+'-strip.webp'))||!existsSync(at(key+'/continuity.json')))continue
    const sound=existsSync(at('sound/'+key+'/mux.json'))
    const src=link(key+(sound?'-mix':'')+'.mp4'),strip=link(key+'-strip.webp')
    const {width,height,duration,nb_read_frames}=read(key+'/stream.json').streams[0]
    films.push({key,name,src,sound,strip,poster:link(poster),width,height,seconds:+duration,frames:+nb_read_frames,caption})
 }
 const sound=[]
 for(const [key,name] of [['overbank','Over the ridge'],['descent','Diving'],['draught','Feeding'],['draught-folds','First voice of the lips'],['longbreath','First breath'],['farspring','Far bank'],['longbreath-rough','First breath · draft'],['farspring-rough','Far bank · draft']]){
    const base='sound/'+key+'/'
    if(!existsSync(at(base+'breakdown.json')))continue
    const clips=['master_3d','folds','inlet','pressure','mouth','front','curtain','bank','wind','mono','dry','driven','transfer'].filter(k=>existsSync(at(base+k+'.wav')))
    sound.push({name,clips:clips.map(k=>[k,link(base+k+'.wav')])})
 }
 if(existsSync(at('sound/draught-creases/comparison.json'))){
    const clips=['point','short','wide','point-mix','short-mix','wide-mix']
    sound.push({name:'How a fold travels',clips:clips.map(k=>[k,link('sound/draught-creases/'+k+'.wav')])})
 }
 const prints=['portrait','hook','valves','claybank','oxide','indigo','sundial','spindrift','overhang','height','veil'].map(k=>link(k+'.webp'))
 for(const path of text('reports.txt').trim().split(/\s+/))link(path)
 const extra=['grades/paint.html','sculpt/viewer.html'].filter(p=>existsSync(at(p))).map(link)
 if(existsSync(at('softbite0/surface.js'))&&mounted.has('bookfall')){
    link('softbite0/surface.js')
    link('softbite0/report.json')
    writeFileSync(at('bite.html'),text('bite.html'))
    writeFileSync(at('bite.js'),text('bite.js'))
    link('bite.js')
    extra.push(link('bite.html'))
 }
 if(existsSync(at('anatomy/sections.js'))&&mounted.has('forecut')&&mounted.has('hindcut')){
    link('anatomy/sections.js')
    link('anatomy/profile.webp')
    writeFileSync(at('anatomy.html'),text('anatomy.html'))
    writeFileSync(at('anatomy/knife.js'),text('knife.js'))
    link('anatomy/knife.js')
    extra.push(link('anatomy.html'))
 }
 if(existsSync(at('motion/movement.html'))&&['draught','descent'].every(key=>films.some(f=>f.key===key&&f.sound))){
    extra.unshift(link('motion/movement.html'))
    for(const file of ['readings.js','movement.js','movement_gl.js','movement_stream.js','draught.json','draught.js','descent.json','descent.js'])
      link('motion/'+file)
 }
 const papers=journal()
 if(['overbank-cuts.json','overbank.json','dailies2/bounds.json'].every(f=>existsSync(at(f)))){
    cutting(assets,films,extra)
    extra.push('cutting.html')
 }
 const reader=book(assets)
 if(reader)extra.push(reader)
 if(existsSync(at('cinemaproof/packets.json'))&&films.some(f=>f.key==='draught')){
    packets(films)
    extra.push(link('flow.html'))
 }
 if(existsSync(at('sprayproof/field.js'))&&films.some(f=>f.key==='descent')){
    spray(films)
    link('sprayproof/field.js')
    extra.push(link('spray.html'))
 }
 const tour=text('progress.html')
 const stops=[...tour.matchAll(/^ \['(\w+)','/gm)].map(m=>m[1])
 assert.equal(new Set(stops).size,30)
 for(const set of stops)assert(mounted.has(set),'Missing picture in the tour '+set)
 writeFileSync(at('progress.html'),tour)
 extra.push(link('progress.html'))
 for(const key of ['draught','descent','overbank','stills']){
    const name='work-'+key+'.js'
    if(!existsSync(at(name)))writeFileSync(at(name),'// No finished footage yet.\n')
    assets.add(name)
 }
 const covers=wall(entries,proofs,link)
 // A crop in source pixels only transfers between matching cameras.
 const matched=tour.split('const portraits=[')[1].split('\n]')[0]
 const lenses=[...matched.matchAll(/^  \['(\w+)','/gm)].map(m=>m[1])
 assert(lenses.length>=29&&new Set(lenses).size===lenses.length)
 let lens
 for(const set of lenses){
    const b=entries.find(e=>e.set===set)
    assert(b,'Missing portrait '+set)
    const [, ,size,t,p]=b.rows[covers[set][0]],settings={...b.common,...p}
    assert.equal(size,'967x995',set)
    assert.equal(t,3.924,set)
    const frame=['yaw','elevation','camera_roll','focal_mm','eye_m','tripod_m','pan','rise','height','mount','action','closeup'].map(k=>settings[k])
    assert(frame.every(Number.isFinite),set)
    lens??=frame
    assert.deepEqual(frame,lens,'Different portrait framing in '+set)
 }
 const model={dates,proofs,films,sound,prints,extra,papers,covers}
 for(const name of ['logbook.js','logbook.css']){
   writeFileSync(at(name),text(name));assets.add(name)
 }
 link('catalog.js')
 const revision=createHash('sha256').update(registered).update(JSON.stringify(model)).update(tour)
 for(const p of ['trail.html','logbook.js','logbook.css','trail.mjs','portable.html','portable.mjs','cutting.html','cutting.mjs'])revision.update(text(p))
 if(extra.includes('anatomy.html'))for(const p of ['anatomy.html','anatomy/knife.js','anatomy/sections.js'])revision.update(readFileSync(at(p)))
 if(reader)revision.update(readFileSync(at(reader)))
 if(extra.includes('flow.html'))revision.update(readFileSync(at('flow.html')))
 if(extra.includes('bite.html'))for(const p of ['bite.html','bite.js','softbite0/surface.js'])revision.update(readFileSync(at(p)))
 if(extra.includes('spray.html'))revision.update(readFileSync(at('spray.html'))).update(readFileSync(at('sprayproof/field.js')))
 const version=revision.digest('hex').slice(0,16)
 const stamp='logbook-version.js'
 const prefix='window.logbookEdition='
 const last=existsSync(at(stamp))?JSON.parse(readFileSync(at(stamp),'utf8').slice(prefix.length,-2)):null
 const updated=last?.version===version?last.updated:new Date().toISOString()
 const edition={version,updated,plates:entries.length,films:films.length,notes:papers.length}
 const file='logbook-data.js'
 writeFileSync(at(file+'.next'),'window.trailData='+JSON.stringify({...model,...edition,films,sound,papers})+';\n')
 renameSync(at(file+'.next'),at(file))
 writeFileSync(at(stamp+'.next'),prefix+JSON.stringify(edition)+';\n')
 renameSync(at(stamp+'.next'),at(stamp))
 assets.add(file);assets.add(stamp)
 console.log({plates:entries.length,tests:proofs.length,studyFrames:proofs.reduce((v,k)=>v+k.rows.length,0),films:films.length,notes:papers.length})
}

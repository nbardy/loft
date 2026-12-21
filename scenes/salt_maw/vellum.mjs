// Rake the shoulder. Keep the pose of 471 and the shot height fixed.
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {isDeepStrictEqual} from 'node:util'
import {settings} from './stages.mjs'
const dir=resolve(process.env.OUT||'out/sandworm_atlas')
export function jobs(set){return JSON.parse(readFileSync(resolve(dir,set+'.json')))}
const defaults=settings('story.loft')
export function save(set,rows,size='967x995'){
 const plan=rows.map(({label,live,t,ext,dump,...other},i)=>{
   assert(label&&Number.isFinite(t))
   for(const [k,v] of Object.entries(live))assert(Object.hasOwn(defaults,k)&&Number.isFinite(v),k)
   return {id:set+String(i).padStart(3,'0'),label,live,t,size,ext,dump,storage:dump?'zstd':undefined,...other}
 })
 const bytes=JSON.stringify(plan,null,2)
 if(existsSync(resolve(dir,set,'manifest.json')))assert(isDeepStrictEqual(JSON.parse(bytes),jobs(set)),set+' is in use')
 else writeFileSync(resolve(dir,set+'.json'),bytes)
}
const {live:form,t}=jobs('clasp')[12]
const broad={...form,shoulder:1.018,haunch:.674}
const bench={...broad,dust_coat:1.436,shed_s:.45,flag_stops:.526,sand_return:1.562}
function proof(){
 const cases=[
   ['Off',{runoff:0,dust_coat:0},t,'BedFilm FilmState'],
   ['Dry',{runoff:0},t,'BedFilm'],
   ['Lifting',{},2.815,'BedFilm'],
   ['Portrait',{},t,'RunoffSurface Ends SandPatch FilmState BedFilm'],
   ['Late',{},6.578,'BedFilm'],
   ['Ground',{bed_field:0},t,'BedFilm SandHistory RunoffSurface Ends'],
   ['Short',{shed_s:.13},t,'BedFilm'],
   ['Eye',{yaw:.812,elevation:.3},t,'BedFilm FilmState'],
   ['Again',{},t,'BedFilm FilmState'],
   ['Dive',{action:3},5.563,'BedFilm SandPatch RunoffSurface Ends'],
   ['Settle',{},7,'BedFilm'],
   ['Later',{},7.311,'BedFilm']
 ]
 save('fullcoat',cases.flatMap(([label,p,t,tables])=>tables.split(' ').map(dump=>({
    label,live:{...bench,...p,channel:70},t,dump,ext:'.png'
 }))), '334x328')
}
function portrait(){
 const waves=[
    ['Light mantle',form],['Shoulder',broad],
    ['Higher shoulder',{...broad,shoulder:1.08,haunch:.346}],
    ['Full lower bend',{...broad,shoulder:1.08,haunch:.942}]
 ]
 save('parasol',waves.flatMap(([label,body])=>[
    ['Rest',{}],['Negative fill',{flag_stops:.526}],
    ['From the bank',{sand_return:1.562}],
    ['Fine dust',{dust_coat:1.436,shed_s:.45}],
    ['Bank in shade',{flag_stops:.526,sand_return:1.562}],
    ['All',{flag_stops:.526,sand_return:1.562,dust_coat:1.436,shed_s:.45}]
 ].map(([key,p])=>({label:label+'   /   '+key,live:{...body,...p},t}))))
 save('bankdust',[2.063,2.762,3.125,3.924,4.386,5.296,6.375].flatMap(t=>[
   [70,'Residue'],[71,'Coverage'],[87,'Bank light'],[0,'Appearance']
 ].map(([channel,view])=>({label:t+' s   /   '+view,live:{...bench,channel},t}))), '834x858')
 save('sandcoat',[.192,.337,.45,.624,.908,1.367].flatMap(shed_s=>[.619,1.064,1.436,1.924,2.537].map(dust_coat=>({
     label:shed_s+' s   /   '+dust_coat,live:{...bench,shed_s,dust_coat},t
 }))))
 save('lowcard',[0,.279,.526,.793,1.062,1.368].flatMap(flag_stops=>[0,.61,1.192,2.073,3.25].map(sand_return=>({
     label:flag_stops+' stops   /   '+sand_return,live:{...broad,flag_stops,sand_return},t
 }))))
}
function opposite(){
 const rest={...broad,flag_stops:.842,sand_return:.132}
 const samples=[2.063,2.762,3.125,3.924,4.386,5.296,6.375]
 save('dustedge',samples.flatMap(t=>[
   [70,'Extended film',0],[88,'Low sky',1],[0,'Clean',0],[0,'Film',1]
 ].map(([channel,view,on])=>({label:t+' s   /   '+view,live:{...rest,dust_coat:1.92*on,shed_s:.91,bank_gain:1.077,channel},t}))), '834x858')
 save('bankrim',[2.5,4.8,6.5,8.25,11.6,19.3].flatMap(bank_height_m=>[.179,.486,.946,1.73,3.167,5.042].map(bank_gain=>({
    label:bank_height_m+' m   /   '+bank_gain,live:{...rest,bank_gain,bank_height_m},t
 }))))
 save('topcoat',[.19,.337,.45,.674,.913,1.227].flatMap(shed_s=>[.497,1.216,1.776,2.25,2.71].map(dust_coat=>({
    label:shed_s+' s   /   '+dust_coat,live:{...rest,bank_gain:.946,bank_height_m:6.5,dust_coat,shed_s},t
 }))))
 // The negative control in dustedge reads zero in its first column.
 // Record the surviving layer itself in the mounted edition.
 const moments=[2.297,2.822,3.24,3.924,4.87,5.66,6.311]
 save('windshear',moments.flatMap(t=>[
   [70,'Film through the bank',1],[88,'Lit face',1],[0,'Clean',0],[0,'Carried dust',1]
 ].map(([channel,view,on])=>({label:t+' s   /   '+view,t,
    live:{...rest,dust_coat:1.732*on,shed_s:.769,bank_gain:1.73,bank_height_m:4.8,channel}
 }))), '862x887')
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
   proof()
   portrait()
   opposite()
}

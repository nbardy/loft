// Rake the shoulder. Keep the pose of 471 and the shot height fixed.
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {resolve} from 'node:path'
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
   ['Portrait',{},t,'RunoffSurface SandPatch FilmState BedFilm'],
   ['Late',{},6.578,'BedFilm'],
   ['Ground',{bed_field:0},t,'BedFilm SandHistory RunoffSurface'],
   ['Short',{shed_s:.13},t,'BedFilm'],
   ['Eye',{yaw:.812,elevation:.3},t,'BedFilm FilmState'],
   ['Again',{},t,'BedFilm FilmState'],
   ['Dive',{action:3},5.563,'BedFilm SandPatch RunoffSurface'],
   ['Settle',{},7,'BedFilm'],
   ['Later',{},7.311,'BedFilm']
 ]
 save('powderproof',cases.flatMap(([label,p,t,tables])=>tables.split(' ').map(dump=>({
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
proof()
portrait()

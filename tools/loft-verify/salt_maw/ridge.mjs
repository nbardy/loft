// Over the ridge. Hold action and light across each camera cut. Choose
// the flight setting on the wide sheets before planning the final takes.
import {writeFileSync,readFileSync,existsSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {isDeepStrictEqual} from 'node:util'
import {cutFrame,sequence,strip,rushes,weather} from './edit.mjs'
import {enamel,roots,shore,change} from './inserts.mjs'
import {opening,closing,last} from './farewell.mjs'
import {feeding,plunge} from './dawn.mjs'
import {expose,checkPath,locate} from './shutter.mjs'
import {settings} from './stages.mjs'
const out=resolve(process.env.OUT||'out/sandworm_atlas')
const read=f=>JSON.parse(readFileSync(resolve(out,f+'.json')))
const save=(key,list)=>{
   const file=resolve(out,key+'.json')
   if(existsSync(resolve(out,key,'manifest.json'))||existsSync(resolve(out,key,'part-0.mp4'))){
      // A full assertion diff on two unrelated takes can exhaust the
      // host before the duplicate name is even reported.
      assert(isDeepStrictEqual(read(key),JSON.parse(JSON.stringify(list))),'Use a fresh name after changing the negative of '+key)
   }else writeFileSync(file,JSON.stringify(list))
}
// Sample count, shutter angle in degrees, pupil in mm and optional
// sensor coordinates. Keep the original pattern on the arch and jaw.
// The pupil closes at the lining, where the near plate is a few metres away.
const fitted=[[.32857597,.10085143],[-.18605298,-.36477174],[-.30269195,.33285672]]
export const lens=[
 [7,120,11,fitted],[5,145,14],[7,162,14],[5,158,19],[5,148,18],[7,133,7],
 [7,144,17,fitted],[5,140,14],[7,120,12,fitted],[5,147,6],[5,142,11],[5,146,17],
 [5,156,19],[5,162,22],[7,151,22],[7,146,14],[5,158,15],[5,166,18]
]
export const skyTest={
 ...weather,reef:.592,pleat_slope:-.208,branches:.286,pleat_m:.488,slack_m:1.08,
 dust:.616,dust_path_m:144,dust_height_m:1.284,phase_g:.6,
 throw_m:15.25,spread:1.443,winnow:.091,settle_mps:9.813,tear:.319,fines:.17,
 sheet_lead:.48,sheet_lift:.473,sheet_push_s:.506,sheet_bounce:.352,cling:.168,carry:.061,glide:1
}
// The low-sharing ejection raises the first wave, but leaves the lit
// side of the jaw free well before the cut to the fold.
export const atmosphere={...skyTest,throw_m:25.46,sheet_lift:.177}
export function framing(plate,glass){
 const changes=[
   opening(.03,1.06,.031,.32),
   null,
   null,
   null,
   (t,u,p)=>({...p,rise:p.rise+.158*u,height:p.height+.67*u}),
   enamel(plate,glass),
   (t,u,p)=>({...p,height:p.height+3.17,mark_y:p.mark_y-.55*u}),
   (t,u,p)=>({...p,mark_y:p.mark_y+2.925*u*u,pan:-.049}),
   null,
   null,
   null,
   (t,u,p)=>({...p,height:p.height+3.22*u,mark_y:p.mark_y+1.16*u}),
   (t,u,p)=>({...p,pan:p.pan-.089*u,mark_y:p.mark_y+.972*(1-u)}),
   null,
   (t,u,p)=>({...p,pan:-.13}),
   null,
   (t,u,p)=>({...p,mark_y:p.mark_y-5.14}),
   closing(last[1])
 ]
 assert.equal(changes.length,sequence.length)
 return sequence.map(([label,n,a,b,prior],j)=>{
    const camera=changes[j]
    return [label,n,a,b,camera?(t,u)=>camera(t,u,prior(t,u)):prior]
 })
}
export const pilot=framing(80,0)
export const schedule=change(pilot,shore(-1.657,6.9))
schedule[5]=[...pilot[5].slice(0,4),roots(20,4,[1.276,.136,-.106,.08])]
function clock(name,sky){
 const tests=[
    ['Draw',feeding,'Flights Knock Channels Sources Passage Pressure'],
    ['Spring',plunge,'Flights Knock Pressure']
 ]
 let i=0
 const negative=tests.flatMap(([label,action,tables])=>tables.split(' ').map(dump=>({
     label,live:{...sky,...action},t:8.924,size:'288x162',dump,storage:'zstd',ext:'.png',
     id:name+String(i++).padStart(3,'0')
 })))
 save(name,negative)
}
export function program(name,clock,list,sky,glass=lens){
 const defaults=settings('story.loft')
 let i=0,samples=0
 assert.equal(list.length,glass.length)
 const cuts=[]
 const negative=list.flatMap(([title,n,a,b],j)=>{
    if(j!==0&&j!==12)assert.equal(a,cuts.at(-1).b)
    if(j===12)assert.equal(i,572)
    const action=j<12?'Draw':'Spring'
    const [count,angle,pupil,points]=glass[j]
    cuts.push({name:title,action,n,a,b,count,angle,pupil,points})
    return Array.from({length:n},(_,k)=>{
       const frame=expose(j,k,list,sky,count,angle,pupil)
       if(points)locate(frame,points)
       if(frame.path)checkPath(frame,defaults)
       const orig=cutFrame(j,k,list,sky)
       for(const [key,value] of Object.entries(frame.live)){
          assert(Object.hasOwn(defaults,key)&&Number.isFinite(value),key+' on '+title)
          if(key in orig.live&&key!=='shutter')assert.equal(value,orig.live[key],key)
       }
       const id='f'+String(i++).padStart(4,'0')
       samples+=count
       return {...frame,id,ext:'.png',size:'1920x1080',bounds:'screen'}
    })
 })
 assert.equal(i,912)
 assert.equal(negative.filter(q=>q.t===0).length,1)
 save(name,negative)
 save(name+'-cuts',{clock,anatomy:{Draw:'draught',Spring:'descent'},width:.61,cuts})
 console.log(name,i+' frames',samples+' samples',cuts.length+' lenses',i/24+' s')
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const target=process.argv[2]
 switch(target){
   case 'pilot':
      rushes('rush',strip(pilot,skyTest));break
   case 'dailies':
      rushes('dailies',strip(schedule,atmosphere));break
   case 'clock':
      clock('cinemaproof',atmosphere);break
   case 'film':
      program('overbank','cinemaproof',schedule,atmosphere);break
   default:throw Error('Expected pilot, dailies, clock or film')
 }
}

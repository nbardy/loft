// At 24 fps every interval is half open. The next shot owns the instant
// of a cut. A camera can change the exposure without changing the weather.
import {writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {feeding,plunge,portrait,rise,bank,arch} from './dawn.mjs'
import {smooth,daylight,witness,draw,spring} from './camera_runs.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const lens=['height','closeup','focal_mm','yaw','elevation','pan','rise','mark_x','mark_y','mark_z',
    'eye_m','tripod_m','mount','camera_roll','exposure','focus_scale','aperture_mm']
const from=frame=>Object.fromEntries(lens.filter(k=>k in frame).map(k=>[k,frame[k]]))
export const weather={...daylight,aureole:1,sun_mrad:39,throw_m:12.512,sheet_lift:.93,sheet_push_s:.506,
    sheet_bounce:.352,cling:.168,carry:.061,glide:1}
function hull(t){
 const m=witness.skiff_mps*(t-4)
 return {mount:4,mark_x:witness.skiff_x+Math.cos(witness.skiff_heading)*m,
   mark_z:witness.skiff_z+Math.sin(witness.skiff_heading)*m}
}
function traveller(t,u){
 const p=hull(t)
 return {...p,yaw:.389+.073*u,mark_x:p.mark_x+.685,mark_z:p.mark_z-.073,
    mark_y:5.256+.942*t,height:3.08-.39*u,focal_mm:51.7,pan:-.103,rise:0,elevation:.056,eye_m:-1,tripod_m:-1}
}
function lookout(t,u){
 const p=hull(t)
 return {...p,yaw:.332-.035*u,mark_y:7.264+.667*(t-1.55),height:7.69+.41*u,
    eye_m:7.517,tripod_m:1.56,pan:.086,rise:0,elevation:.195,focal_mm:48.127}
}
function shoulder(t,u){
 const p=rise(t)
 return {...p,mark_x:p.mark_x-6.41+2.013*u,mark_y:p.mark_y+.82,
    height:p.height+5.66-3.664*u,yaw:-.081+.058*u}
}
function lift(t,u){
 const end=smooth(3.412,4.042,t)
 return {...portrait,pan:-.076+.043*u,yaw:-.041-.038*u,height:69.685-4.21*end,
    rise:.152-.013*end,eye_m:8.98,tripod_m:-1}
}
function flame(t,u){
 return {mount:0,closeup:1,height:18.572-2.128*u,focal_mm:53.716,eye_m:-1,tripod_m:-1,
    yaw:-.249-.123*u,elevation:.168-.078*u,pan:-.177+.081*u,rise:.456-.068*u}
}
function teeth(t,u){
 return {mount:1,mark_x:151.8,mark_y:452.7,height:8.87-.75*u,focal_mm:31,eye_m:-1,tripod_m:-1,
    yaw:.091-.113*u,elevation:.064+.117*u,pan:0,rise:0,exposure:.22}
}
function swoop(t){
 const p=from(draw(t))
 return {...p,height:p.height-5.51,mark_y:p.mark_y+1.31}
}
function reach(t,u){
 const drop=smooth(6.485,7.434,t)
 return {...bank,yaw:-1.676-.04*u,height:38.664-6.626*drop,eye_m:3.51,mark_y:15.362-7.046*drop}
}
function cutbank(t,u){
 return {...bank,yaw:-1.762+.109*u,height:22.76-5.827*u,mark_y:4.958-1.367*u,eye_m:3.51+.76*u}
}
function tract(t,u){
 return {mount:5,mark_x:0,mark_y:-9.7-2.74*u,mark_z:0,height:12.45,focal_mm:13.6,
     eye_m:-1,tripod_m:-1,pan:0,rise:0,yaw:0,elevation:0,camera_roll:.149+.163*u,exposure:.621}
}
function drain(t,u){
 return {...bank,yaw:-1.641-.208*u,height:24.77+11.389*u,mark_y:4.835+8.78*smooth(10.12,11.17,t),eye_m:3.51}
}
function back(t,u){
 const p=from(draw(t))
 return {...p,height:p.height-3.71*u}
}
function sunset(t,u){
 return {mount:4,mark_x:0,mark_y:22.31+1.53*u,mark_z:1.1,height:58.733+4.66*u,
    yaw:-.94+.061*u,pan:-.132+.069*u,rise:.06,eye_m:5.91,tripod_m:3.6,elevation:-.069,focal_mm:39}
}
function swing(t,u){
 return {...arch,mark_x:-4.13-12.63*u,mark_y:25.13-3.64*u,height:63.983-6.318*u,yaw:-.636+.181*u}
}
function bend(t,u){
 return {...arch,mark_x:-17.24-.79*u,mark_y:17.41-3.584*u,height:48.66-3.63*u}
}
function crash(t,u){
 return {mount:4,mark_x:-33.678,mark_y:6.21,mark_z:1.15,height:23.166+2.22*u,
    yaw:-.92,pan:0,rise:0,eye_m:-1,tripod_m:6.97,elevation:-.1155,focal_mm:47}
}
function pass(t,u){
 return {...arch,mark_x:-7-3.65*u,mark_y:21.33-6.679*u,height:63.1-7.63*u,yaw:-.314+.054*u,focal_mm:42.06}
}
function gone(t,u){
 const p=from(spring(t))
 return {...p,mark_y:p.mark_y+1.772*u}
}
export const sequence=[
  ['The traveller',52,0,1.365,traveller],
  ['The wake',28,1.365,1.974,lookout],
  ['The break',54,1.974,2.851,shoulder],
  ['Three tongues',78,2.851,4.041,lift],
  ['The red fold',38,4.041,4.382,flame],
  ['The lining',29,4.382,4.762,teeth],
  ['The turn',55,4.762,6.192,swoop],
  ['The reach',35,6.192,7.156,reach],
  ['At the bank',46,7.156,8.302,cutbank],
  ['Through the jaw',45,8.302,9.603,tract],
  ['The weight',46,9.603,11.025,drain],
  ['The breath',66,11.025,13,back],
  ['The other bank',63,3.894,5.017,sunset],
  ['The cast',49,5.017,6.102,swing],
  ['The arch',47,6.102,7.434,bend],
  ['At the ground',34,7.434,8.195,crash],
  ['The tunnel',49,8.195,9.816,pass],
  ['The last dune',98,9.816,13,gone]
]
export function cutFrame(j,k,schedule=sequence,sky=weather){
 const [label,n,a,b,frame]=schedule[j]
 // The lens continues for half a frame around each end of a cut.
 assert(Number.isFinite(k)&&k>=-.5&&k<n&&b>a)
 const u=k/n,t=a+(b-a)*u,rate=24*(b-a)/n
 const position=frame(t,u)
 assert(Object.keys(position).every(key=>lens.includes(key)))
 const live={...sky,...(j<12?feeding:plunge),...position,shutter:rate*.017}
 return {label:label+' / '+t.toFixed(3)+' s',live,t}
}
export function rushes(name,jobs,cols=6,rows=6,size='816x459'){
 assert.equal(jobs.length%(cols*rows),0)
 for(let i=0;i*cols*rows<jobs.length;i++){
   const key=name+i
   const group=jobs.slice(i*cols*rows,(i+1)*cols*rows)
   const list=group.map((q,k)=>({...q,id:key+String(k).padStart(3,'0'),size,bounds:'screen'}))
   writeFileSync(resolve(root,key+'.json'),JSON.stringify(list,null,2))
 }
}
export function strip(schedule=sequence,sky=weather,cols=6){
 return schedule.flatMap(([,n],j)=>Array.from({length:cols},(_,i)=>
    cutFrame(j,Math.round((n-1)*i/(cols-1)),schedule,sky)))
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 for(const [i,row] of sequence.entries()){
    if(i!==0&&i!==12)assert(row[2]===sequence[i-1][3])
 }
 assert.equal(sequence.reduce((s,[,n])=>s+n,0),912)
 rushes('firstcut',strip())
}

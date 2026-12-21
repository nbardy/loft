// Search on the moving rig and the middle rank of enamel. Hold the sun,
// glass response and action shared by the rest of the picture.
import {sequence,cutFrame,rushes,weather} from './edit.mjs'
import {witness} from './camera_runs.mjs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'
import {readFileSync} from 'node:fs'
export function tooth(mark_z,wide){
    return (t,u)=>({
      mount:2,mark_x:4.26,mark_y:4.34,mark_z,pan:0,rise:0,eye_m:-1,tripod_m:-1,
      camera_roll:wide?-.226:.078,
      height:wide?4.426-.304*u:3.114-.258*u,focal_mm:wide?31:42.68,
      yaw:wide?-.36+.24*u:-.147+.198*u,elevation:wide?.327-.093*u:.128-.104*u,
      exposure:wide?.84:.49
    })
}
export function overCanvas(yaw,elevation,form){
 return (t,u)=>{
    const {skiff_x,skiff_z,skiff_heading,skiff_mps}=witness
    const d=skiff_mps*(t-4)
    const p=form(t,u)
    const side=.224*p.height
    const below=.115*p.height
    const offset=side*Math.cos(yaw)+below*Math.sin(yaw)*Math.sin(elevation)
    const across=side*Math.sin(yaw)-below*Math.cos(yaw)*Math.sin(elevation)
    return {mount:4,mark_x:skiff_x+Math.cos(skiff_heading)*d+p.x-offset,
      mark_y:p.y+below*Math.cos(elevation),mark_z:skiff_z+Math.sin(skiff_heading)*d+p.z+across,
      yaw,elevation,pan:0,rise:0,eye_m:-1,tripod_m:-1,height:p.height,focal_mm:51.7}
 }
}
function stripOf(index,label,lens,cols){
 const list=sequence.map((q,i)=>i===index?[label,...q.slice(1,4),lens]:q)
 return Array.from({length:cols},(_,i)=>cutFrame(index,Math.round((list[index][1]-1)*i/(cols-1)),list,weather))
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const marks=Array.from({length:12},(_,i)=>48+4*i+2)
  const jobs=[false,true].flatMap(wide=>marks.flatMap(n=>stripOf(5,'Plate '+(n-47),tooth(n,wide),3)))
  rushes('enamelcut',jobs,6,6)
  if(process.argv[2]==='rig'){
    const root=resolve(process.env.OUT||'out/sandworm_atlas')
    const {target,candidates}=JSON.parse(readFileSync(resolve(root,'checks/reefs.json')))
    const [[a,p],[b,q]]=target
    const form=(t,u)=>{
       const [x,y,z]=p.map((v,i)=>v+(q[i]-v)*(t-a)/(b-a))
       return {x,y,z,height:2.48-.37*u}
    }
    const tests=[.438,.49,.534,.592,.632,.718].map(r=>candidates.find(c=>c.reef===r&&c.pitch>=-.09))
    const takes=tests.flatMap(({yaw,pitch,reef})=>stripOf(0,Math.round(57.296*yaw)+'° at '+reef,overCanvas(yaw,pitch,form),6)
      .map(x=>({...x,live:{...x.live,reef}})))
    rushes('sight',takes,6,6)
  }
}
const cues=[[.11,.19,3.07,29,.266],[-.54,.421,2.268,37,-.184],[.623,-.225,2.652,31,.333]]
export const enamel=(id,i)=>{
   const [yaw,elevation,height,focal_mm,camera_roll]=cues[i]
   return (t,u)=>({mount:2,mark_x:4.26,mark_y:4.34,mark_z:id,pan:0,rise:.046,
    height:height*(1.038-.132*u),focal_mm,camera_roll,eye_m:-1,tripod_m:-1,
    yaw:yaw-.092+.137*u,elevation:elevation+.062-.087*u,exposure:[1.77,2.18,2.455][i]})
}
export function roots(plate,exposure,[scale,dYaw,dPitch,rise]){
   const lens=enamel(plate,2)
   return (t,u)=>{
       const p=lens(t,u)
       return {...p,height:scale*p.height,rise:p.rise+rise,yaw:p.yaw+dYaw,elevation:p.elevation+dPitch,exposure}
   }
}
export function shore(yaw,eye_m,height=22.83,focal_mm=38.63){
 return (t,u)=>({
    mount:4,mark_x:-31.11+1.39*u,mark_y:7.6-3.54*u,mark_z:1.021+2.24*u,
    height:height+2.24*u,yaw:yaw+.065*u,pan:0,rise:0,eye_m,tripod_m:2.98,elevation:0,focal_mm
 })
}
export function change(list,lens,lead=6.407,hold=15){
  const [,n,a]=list[14],[,m,,b]=list[15]
  // The short view of the entire arch retains the original camera rate.
  const capture=list[14][4],travel=(lead-a)/(list[14][3]-a)
  return [...list.slice(0,14),
   [list[14][0],hold,a,lead,(t,u)=>capture(t,u*travel)],
   [list[15][0],n+m-hold,lead,b,lens],
   ...list.slice(16)]
}

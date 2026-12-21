// The lip centre reaches datum near 7.09 s. Aim across the bank before
// the leading edge hits, then hold until the rear jet bends back.
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {atmosphere,schedule} from './ridge.mjs'
import {cutFrame,rushes} from './edit.mjs'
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
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1])){
 const rows=[6.9,17.1,28.3].flatMap(eye=>[-.282,-.924,-1.336,-1.657,-2.167,.394].flatMap(yaw=>{
    const list=change(schedule,shore(yaw,eye))
    list[15][0]='Eye '+eye+' · '+yaw
    const n=list[15][1]
    return Array.from({length:6},(_,i)=>cutFrame(15,Math.round(i*(n-1)/5),list,atmosphere))
 }))
 rushes('landshot',rows)
}

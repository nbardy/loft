// Keep an eye on the traveller as the opening fills in. The first
// instant already has two moving subjects on different depth planes.
import {cutFrame,sequence,weather,rushes} from './edit.mjs'
import {overCanvas} from './inserts.mjs'
import {smooth} from './camera_runs.mjs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'
export const last=[
  [-.171,37.812,57.18,-11.627,7.91,10.63,7.58],
  [-.422,39.138,57.18,-14.311,6.46,7.42,6.32],
  [-.034,41.152,58.47,-14.802,4.54,11.77,6.97],
  [-.514,41.125,53.67,-13.102,6.74,10.92,6.83],
  [-.321,35.118,64.82,-20.716,4.16,12.67,8.06],
  [.053,43.611,62.48,-19.698,10.684,12.376,11.52]
]
export function closing([a,h,f,x,z,y,eye]){
 return (t,u)=>{
   const away=smooth(.025,.985,u)
   return {mount:4,yaw:a-.054*away,mark_x:x-3.942*away,mark_y:y-3.127*away,mark_z:z+.334*away,
      height:h-2.137*away,focal_mm:f,eye_m:eye+1.583*away,tripod_m:-1,elevation:0,pan:0,rise:0}
 }
}
export function opening(offset=0,scale=1,lift=0,angle=.36){
 return overCanvas(angle,-.08+lift,(t,u)=>{
    const d=(t-.84)/.783
    return {x:1.28447-.12787*d+offset,y:5.45864+.70231*d,z:-.63204-.03701*d,height:(2.48-.37*u)*scale}
 })
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const sky={...weather,reef:.592,dust:.616,dust_path_m:144,dust_height_m:1.284,phase_g:.6}
  const variants=[[0,1,0,.36],[-.081,1.13,.043,.39],[.03,1.06,.031,.32],[-.072,1.28,.096,.37],
   [.023,1.171,.116,.44],[-.046,1.752,.12,.389]]
  for(const [name,j,choices] of [['aftersail',17,last.map(closing)],['beforegust',0,variants.map(v=>opening(...v))]]){
    const jobs=choices.flatMap((lens,i)=>{
       const list=sequence.map((a,k)=>k===j?['Camera '+(i+1),...a.slice(1,4),lens]:a)
       return Array.from({length:6},(_,k)=>cutFrame(j,Math.round((list[j][1]-1)*k/5),list,sky))
    })
    rushes(name,jobs)
  }
}

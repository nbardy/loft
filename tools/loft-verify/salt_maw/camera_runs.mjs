// The same line of sight must hold the two quite different exits.
// Measure first, then draw the curves in ground coordinates.
import {morning,feeding,plunge} from './dawn.mjs'
export const smooth=(a,b,t)=>{
 const u=Math.max(0,Math.min(1,(t-a)/(b-a)))
 return u*u*(3-2*u)
}
export const grade={stratus_tau:.128,stratus_m:273,stratus_width:291,grain:.493,altitude:.249,diffusion:.537}
export const witness={skiffs:1,skiff_x:-15.238,skiff_z:49.913,skiff_heading:3.058,skiff_mps:1.538,skiff_wake:1.23,reef:.947}
export const daylight={...morning,...grade,...witness}
export const tripod={mount:4,yaw:-.086,pan:0,rise:0,mark_x:-5.81,mark_y:26.654,mark_z:4.82,
 height:70.541,elevation:0,eye_m:8.98,tripod_m:-1,focal_mm:47.42}
export function follow(t,dive){
 const raise=smooth(1.106,3.36,t),turn=smooth(4.592,7.521,t)
 const low=smooth(6.075,8.281,t),recover=smooth(9.123,12.342,t)
 const sweep=low-recover
 const close=smooth(8.15,11.78,t)
 const x=5.387+1.526*raise-(dive?22.98:24.91)*turn
 const h=dive?48+21*raise-22.5*turn-8.1*close:48+21*raise-15.72*turn-10.8*sweep
 const y=dive?14.383+13.224*raise-13.611*turn-8.73*close:14.383+13.224*raise-10.618*turn-3.12*sweep
 return {...tripod,mark_x:x,mark_y:y,mark_z:4.22-3.21*turn,height:h,
   eye_m:dive?8.98-2.288*turn+1.78*close:8.98+7.117*turn+1.978*sweep,
   yaw:-.111-(dive?.311:.248)*turn,focal_mm:47.42}
}
export function cameraSets(dive){
 const scene={...daylight,...(dive?plunge:feeding)}
 return [
   ['Still',()=>({...scene,...tripod})],
   ['Moving',t=>({...scene,...follow(t,dive)})],
   ['Far bank',t=>{const cam=follow(t,dive);return {...scene,...cam,yaw:.221-.71*cam.yaw,
     focal_mm:54.63,mark_z:cam.mark_z+2.3,eye_m:cam.eye_m+1.38,skiffs:0}}]
 ]
}

const near=cameraSets(false)[1][1]
const far=cameraSets(true)[2][1]

// Roll back as the rising shoulder overtakes the lips. The camera
// anticipates the rebound by a little over a quarter of a second.
export function draw(t){
 const pivot=near(t)
 const crest=smooth(1.32,3.08,t)-smooth(4.65,6.122,t)
 const shoulder=smooth(5.978,7.59,t)
 const raise=smooth(6.221,7.405,t)-smooth(8.427,9.649,t)
 const settle=smooth(8.332,10.298,t)
 const returnUp=smooth(9.781,11.653,t)
 const pan=smooth(9.722,12.813,t)
 return {...pivot,height:pivot.height+1.4*crest+7.61*shoulder-6.09*settle,
    mark_y:pivot.mark_y+.58*crest+1.45*raise+4.024*returnUp,
    mark_x:pivot.mark_x+13.128*pan}
}

export function spring(t){
 const pivot=far(t)
 const approach=smooth(4.87,7.47,t)
 return {...pivot,height:pivot.height-3.7*approach,
    mark_y:pivot.mark_y-1.033*approach}
}

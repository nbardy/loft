// Construct the hung pose and predict how paired segment rotations
// change its silhouette. Units are metres and seconds, in double precision.
import {jobs} from './vellum.mjs'
import {smooth} from './bank.mjs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
const {sin,cos,hypot,PI,exp,abs,max,min,round}=Math
export const add=(a,b)=>a.map((x,i)=>x+b[i])
export const sub=(a,b)=>a.map((x,i)=>x-b[i])
export const scale=(a,k)=>a.map(x=>x*k)
export const norm=a=>hypot(...a)
export const unit=a=>scale(a,1/norm(a))
export const dot=(a,b)=>a.reduce((s,x,j)=>s+x*b[j],0)
export const cross=([a,b,c],[x,y,z])=>[b*z-c*y,c*x-a*z,a*y-b*x]
const rotate=(a,r,c)=>add(add(scale(a,cos(c)),scale(cross(r,a),sin(c))),scale(r,(1-cos(c))*dot(r,a)))
export function apex({live:l,t}){
 const check=smooth((t-3.42)/1.28),thrust=exp(-4*(t-3.35)**2)
 const length=l.travel+2.8*thrust-1.2*check
 const lower=l.lean,crown=l.crown-.14*thrust+.16*check,pitch=l.pitch+.1*check
 const lift=[0,cos(pitch),sin(pitch)],right=[1,0,0]
 let axis=add(scale(right,sin(lower)),scale(lift,cos(lower)))
 let across=add(scale(right,cos(lower)),scale(lift,-sin(lower)))
 let p=[0,0,0]
 const frame=[{axis,across,p}]
 function bend(q){
   const u=min(1,q/length),phase=1.64*t-2.38*u
   return [(crown-lower)*u+4*u*(1-u)*(l.bow+.088*l.sway*sin(phase)),sin(PI/2*u)*(l.bank+.238*l.sway*cos(phase-.81))]
 }
 for(let i=1;i<=320;i++){
    const d=sub(bend(i/4),bend((i-1)/4)),angle=norm(d)
    if(angle>1e-10){
       const dir=unit(add(scale(across,d[0]),scale(cross(across,axis),d[1])))
       const r=unit(cross(axis,dir))
       p=add(p,scale(rotate(axis,r,angle/2),.5*sin(angle/2)/angle))
       axis=rotate(axis,r,angle)
       across=rotate(across,r,angle)
    }else p=add(p,scale(axis,.25))
    frame.push({axis,across,p})
 }
 return {frame,length}
}
export function swing(frame,length,t,p){
 const a=round(4*p.swing_start_m),b=round(4*p.swing_end_m)
 const onset=smooth((t-2.28)/1.28)*(1-smooth((t-4.56)/1.1))
 const power=p.swing_rad*onset*smooth((length-b*.25-1)/3)
 const phase=(t-3.924)*2*PI*p.swing_hz
 const edge=frame.slice(1).map(({p},i)=>sub(p,frame[i].p))
 const delta=edge.map(()=>[0,0,0])
 // Turn each whole segment in the pair about their sum. The shader
 // instead turns their half-difference and adds equal opposite changes.
 for(let i=a;i<Math.floor((b+a)/2);i++){
   const j=b-1-(i-a)
   const sum=add(edge[i],edge[j]),r=norm(sum)
   if(r<1e-8)continue
   const axis=unit(sum),h=sin(PI*(i-a+.5)/(b-a))**2
   const angle=power*h*cos(phase+1.41*(h-.5))*smooth((r-.035)/.19)
   for(const s of [i,j])delta[s]=sub(rotate(edge[s],axis,angle),edge[s])
 }
 let travel=[0,0,0]
 return frame.map(({axis,across,p},i)=>{
    if(i===0)return frame[0]
    travel=add(travel,delta[i-1])
    if(i<=a||i>=b)return {axis,across,p}
    const t=unit(add(axis,scale(add(delta[i-1],delta[i]),2)))
    const r=cross(axis,t)
    const x=norm(r)>1e-10?rotate(across,unit(r),Math.atan2(norm(r),dot(axis,t))):across
    return {axis:t,across:x,p:add(p,travel)}
 })
}
export const reference=jobs('topcoat')[17]
export const motion={swing_start_m:1,swing_end_m:40,swing_rad:.55,swing_hz:.426}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const {frame,length}=apex(reference)
 for(const p of [-.93,-.77,-.55,-.38,.38,.55,.77,.93]){
    const target=swing(frame,length,reference.t,{...motion,swing_rad:p})
    const motionAt=target.map((r,i)=>sub(r.p,frame[i].p))
    const bend=target.slice(1).map((r,j)=>4*norm(sub(r.axis,target[j].axis)))
    const thick=bend.slice(4,160)
    const at=motionAt.map(norm).indexOf(max(...motionAt.map(norm)))
    const v=motionAt[at]
    console.log(p,'radius', (1/max(...thick)).toFixed(2),'station',at/4,'peak',norm(v).toFixed(4),v.map(n=>n.toFixed(4)))
 }
}

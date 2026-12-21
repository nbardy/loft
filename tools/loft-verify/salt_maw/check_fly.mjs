import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,report}=tables('flyproof')
const {abs,max,min,hypot}=Math
const mean=(a,b)=>a.map((x,j)=>(x+b[j])*.5)
const minus=(a,b)=>a.map((x,j)=>x-b[j])
const norm=(a,b)=>hypot(...minus(a,b))
const dot=(a,b)=>a.reduce((s,v,j)=>s+v*b[j],0)
const tangent=(a,b)=>{const d=minus(a,b);return d.map(x=>x/hypot(...d))}
let shortest=2,gap=2,highest=0,rigidity=0,worst=0,peak=0,seam=0,breeze=0
const heading=[]
for(const label of [.77,1.456,2.078,2.71,3.862,5.729,7.338,8.61,11.124].map(t=>'Look '+t).concat('Still')){
 const frame=read(label,'Rigs'),v=read(label,'Shell')
 for(let boat=0;boat<3;boat++){
   const s=boat*32
   const part=(j,u,w)=>{
       const a=(209162+3888*boat+81*j+9*w+u)*8
       return Array.from(v.subarray(a,a+3))
   }
   const flag=Array.from({length:17},(_,i)=>part(i<=8?27:28,i<=8?i:i-8,4))
   let length=0
   for(let k=1;k<flag.length;k++)length+=norm(flag[k-1],flag[k])
   shortest=min(shortest,norm(flag[0],flag.at(-1)))
   worst=max(worst,abs(length-1.782))
   const axis=frame.slice(s+4,s+7),up=frame.slice(s+8,s+11)
   const p=mean(part(14,0,0),part(14,4,0)),q=mean(part(14,0,8),part(14,4,8))
   seam=max(seam,norm(p,part(15,0,0)),norm(q,part(16,8,0)))
   const direction=tangent(q,p)
   const dx=dot(axis,direction),dy=dot(up,direction)
   for(let u=0;u<8;u++)for(let w=0;w<=8;w++){
       const d=minus(part(34,u,w),p)
       gap=min(gap,dy*dot(d,axis)/dx-dot(d,up)-.043)
   }
   const h=mean(part(34,1,0),part(34,1,8))
   const g=mean(part(36,1,0),part(36,1,8))
   rigidity=max(rigidity,abs(norm(g,h)-hypot(.106,.029,.016)))
   const speed=frame[s+31]
   peak=max(peak,speed)
   if(label==='Still')breeze=max(breeze,speed)
   const yaw=frame[s+19],pitch=frame[s+23]
   highest=max(highest,pitch)
   if(!boat)heading.push({label,yaw,pitch,speed,length})
 }
}
report({shortest,worst,gap,highest,rigidity,peak,breeze,seam,heading})
assert(worst<.0001&&rigidity<.0001&&seam<.0001)
assert(peak>2.46&&breeze<.001&&highest>.29&&gap>.16)

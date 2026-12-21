// The origin is the registered point. A focus change cannot take the
// ride into the lumen wall, even with a long lens and a swivelling head.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
const {read,same,shot,report}=tables('axialproof')
const add=(a,b,scale=1)=>a.map((x,i)=>x+scale*b[i])
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const mul=(a,k)=>a.map(x=>x*k)
const norm=a=>mul(a,1/Math.hypot(...a))
const dist=(a,b)=>Math.hypot(...add(a,b,-1))
const at=(f,i)=>[f[i],f[i+1],f[i+2]]
const cross=([a,b,c],[u,v,w])=>[b*w-c*v,c*u-a*w,a*v-b*u]
same('Wide','Again','ViewFrame')
same('Wide','Again','BurrowSpine')
function frame(a,s){
 const q=Math.min(320,Math.max(0,(a[321*314*12]+s)*4))
 const j=Math.min(319,Math.floor(q)),u=q-j
 const p=at(a,j*12),b=at(a,j*12+12)
 const y=at(a,j*12+4),z=at(a,j*12+16)
 const x=at(a,j*12+8),r=at(a,j*12+20)
 const axis=norm(add(mul(y,1-u),z,u))
 const h=add(mul(x,1-u),r,u)
 const side=norm(add(h,axis,-dot(h,axis)))
 const w=u*u*(3-2*u)
 const base=add(add(mul(p,1-w),b,w),add(mul(y,1-u),z,-u),.25*u*(1-u))
 return {base,side,axis,front:cross(side,axis)}
}
const rows=['Wide','Long','Out','Side','Close','Outside','Rewind'].map(label=>{
 const {live}=shot(label,'ViewFrame')
 const a=read(label==='Rewind'?label:'Wide','BurrowSpine')
 const q=frame(a,live.mark_y),view=read(label,'ViewFrame')
 const b=frame(a,Math.max(0,live.mark_y+.25))
 const eye=add(at(view,0),at(view,12),view[3]*view[7])
 const ref=add(add(q.base,q.side,live.mark_x),q.front,live.mark_z)
 const back=norm(add(q.base,b.base,-1)),right=norm(cross(q.front,back))
 const up=cross(back,right)
 const {cos,sin}=Math
 const x=add(mul(right,cos(live.yaw)),back,-sin(live.yaw))
 const n=add(mul(back,cos(live.yaw)),right,sin(live.yaw))
 const z=add(mul(n,cos(live.elevation)),up,sin(live.elevation))
 const y=cross(z,x)
 const r=add(mul(x,cos(live.camera_roll)),y,sin(live.camera_roll))
 const drift=Math.max(dist(z,at(view,12)),dist(r,at(view,4)),dist(cross(z,r),at(view,8)))
 assert.equal(view[19],0)
 return {label,eye,position:dist(eye,ref),drift}
})
const lens=dist(rows[0].eye,rows[1].eye)
const turn=dist(rows[2].eye,rows[3].eye)
report({rows,lens,turn})
for(const p of rows)assert(p.position<.0001&&p.drift<.00014)
assert(lens<.0001&&turn<.0001)

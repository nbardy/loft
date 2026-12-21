// Resolve directions with the antiderivative at clipped angles in JS.
// The light in Loft uses only algebra on the two endpoint projections.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {cos,sin,hypot,abs,max,min,atan2,asin,PI}=Math
const {read,same,shot,report}=tables('flareproof')
const plus=(a,b,t)=>a.map((x,i)=>x+t*b[i])
const minus=(a,b)=>plus(a,b,-1)
const mul=(a,s)=>a.map(x=>x*s)
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
const cross=([a,b,c],[x,y,z])=>[b*z-c*y,c*x-a*z,a*y-b*x]
const unit=a=>mul(a,1/hypot(...a))
function basis({live:{sun:s,altitude:f,arc_turn:u,arc_half:h,arc_rays:rays}}){
   const sun=[cos(s)*cos(f),sin(f),-sin(s)*cos(f)],side=[sin(s),0,cos(s)]
   const c=plus(mul(sun,cos(u)),side,sin(u))
   const d=plus(mul(side,cos(u)),sun,-sin(u))
   const N=1024
   const x=Array.from({length:N},(_,i)=>cos(h*((i+.5)*2/N-1)))
   const y=Array.from({length:N},(_,i)=>sin(h*((i+.5)*2/N-1)))
   return n=>{
      const a=dot(n,c),b=dot(n,d),phi=atan2(b,a),amp=hypot(a,b)
      const low=max(-h,phi-PI/2),high=min(h,phi+PI/2)
      const start=sin(low-phi),span=sin(high-phi)-start
      const area=low>=high?0:amp*span/(2*h)
      function sample(i){
         const u=phi+asin(start+span*(i+.5)/rays)
         assert(u>=-h-.000001&&u<=h+.000001)
         return plus(mul(c,cos(u)),d,sin(u))
      }
      function midpoint(){
         let sum=0
         for(let i=0;i<N;i++)sum+=max(0,a*x[i]+b*y[i])
         return sum/N
      }
      return {area,sample,midpoint}
   }
}
// Independent occlusion instrument. Stop at any admissible hit.
// Intersect with the triangle plane, then test three oriented edges.
function solids(){
   const u=read('Sun','QuadBvh',Uint32Array),f=new Float32Array(u.buffer,u.byteOffset,u.length)
   const pos=i=>[f[i],f[i+1],f[i+2]]
   return (p,d)=>{
      function visit(row){
         const i=4*row
         let t=0,stop=900
         for(let k=0;k<3;k++){
             const a=(f[i+k]-p[k])/d[k],b=(f[i+4+k]-p[k])/d[k]
             t=max(t,min(a,b));stop=min(stop,max(a,b))
             if(stop<t)return false
         }
         const j=u[i+3],count=u[i+7]
         if(j<0x80000000)return visit(j)||visit(count)
         if(j>=0xc0000000)return false
         const offset=4*(j-0x80000000)
         for(let m=offset;m<offset+count*12;m+=12){
            const a=pos(m),b=pos(m+4),c=pos(m+8)
            const ab=minus(b,a),n=cross(ab,minus(c,a))
            const dist=dot(n,minus(a,p))/dot(n,d)
            if(!(dist>.001&&dist<900))continue
            const q=plus(p,d,dist)
            if(dot(n,cross(ab,minus(q,a)))>=0&&dot(n,cross(minus(c,b),minus(q,b)))>=0&&
               dot(n,cross(minus(a,c),minus(q,c)))>=0)return true
         }
         return false
      }
      return visit(u[0])
   }
}
const dark=read('Off','ArcExposure')
assert.equal(dark.length,96400*4)
assert(dark.every(x=>x===0))
for(const label of ['Lens','Again'])same('Sun',label,'ArcExposure')
const occluded=solids()
const records=[]
let rays=0,changed=0,crossings=0
for(const label of ['Sun','Narrow','Opposite','One ray','Many rays','Turn','Dive']){
   const job=shot(label,'ArcExposure')
   const {arc_rays:count}=job.live
   const params=basis(job)
   const key=['Turn','Dive'].includes(label)?label:'Sun'
   const shell=read(key,'Shell'),lamp=read(key,'VertexLamps'),q=read(label,'ArcExposure')
   const pos=i=>[shell[8*i],shell[8*i+1],shell[8*i+2]]
   assert(q.every(Number.isFinite))
   let broad=0,local=0,discrete=0,midpoint=0,lit=0,partial=0,energy=0,probes=0
   for(let i=0;i<96400;i++){
      if(!lamp[16*i+7])continue
      const n=[lamp[16*i+4],lamp[16*i+5],lamp[16*i+6]]
      const p=pos(i),ring=unit(minus(p,pos(i-i%241+(i%241+120)%240)))
      const a=params(n),b=params(ring)
      const k=i*4
      local=max(local,abs(q[k]-a.area))
      broad=max(broad,abs(q[k+2]-b.area))
      assert(q[k+1]>=0&&q[k+1]<=q[k]+.000001&&q[k+3]>=0)
      if(i%71===13){
         probes++
         midpoint=max(midpoint,abs(q[k]-a.midpoint()),abs(q[k+2]-b.midpoint()))
      }
      if(q[k]<=0)continue
      const v=q[k+1]*count/q[k]
      discrete=max(discrete,abs(v-Math.round(v)))
      if(v>.5&&v<count-.5)partial++
      if(q[k+3]>0){lit++;energy+=q[k+3]}
      if(label==='Sun'&&q[k+2]>.025&&shell[8*i+5]<-.1&&a.area>.0001&&i%17===0){
         const start=plus(p,n,.004)
         let seen=0
         for(let j=0;j<count;j++){
            if(!occluded(start,a.sample(j)))seen++
            rays++
         }
         if(seen>0&&seen<count)crossings++
         changed+=abs(Math.round(v)-seen)
      }
   }
   records.push({label,local,broad,midpoint,probes,discrete,lit,partial,energy})
}
report({records,rays,changed,crossings})
for(const r of records)assert(max(r.local,r.broad,r.midpoint,r.discrete)<.00001)
assert(rays>2000&&crossings>4&&changed/rays<.003)

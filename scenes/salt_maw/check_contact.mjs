// Does the coat attach to the material, and does local splay actually
// reduce burial in the rendered ground? Read the GPU results for both.
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {measure} from './geometry.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas','contactproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const get=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
const h=get(0)
assert.equal(h.length,150721*16)
assert(h.equals(get(1))&&h.equals(get(3)),'The impression changed when seeking or rebuilding')
assert(!h.equals(get(2)),'Changing valve geometry did not invalidate history')
const stations=Array.from({length:16},(_,j)=>({t:7+.25*j,covered:0,amount:0,peak:0,crown:0}))
let seam=0
for(let i=0;i<150721;i++){
 const row=Math.floor(i/241)
 for(let j=0;j<16;j++){
   const v=h[16*i+j],s=stations[j]
   if(row<282)assert.equal(v,0,'Stain spread to the shoulder')
   if(row<577&&i%241===0)seam=Math.max(seam,Math.abs(v-h[16*(i+240)+j]))
   if(j>0)assert(v+.96>=.9*h[16*i+j-1],'Dirt disappeared before it could decay')
   if(v>0)s.covered++
   if(v>0&&row===408)s.crown++
   s.amount+=v/255
   s.peak=Math.max(s.peak,v)
 }
}
const max=stations.reduce((a,b)=>a.amount>b.amount?a:b)
const last=stations.at(-1)
assert(max.crown>0&&max.peak===255&&max.t<last.t,'No contact on the roll')
assert(last.amount<max.amount&&last.amount>0,'Lift should leave a fading stain')
assert(seam<3,'Discontinuous stain at seam')
const depositedAtEnd=last.amount*.9**9
console.table(stations)
function xyz(a,i){return [a[i*8],a[i*8+1],a[i*8+2]]}
function interval(x,mid){
 let lo=-mid,hi=mid
 while(hi-lo>1){
   const m=Math.floor((lo+hi)/2)
   if(m*(.49+.000050*m*m)>x)hi=m
   else lo=m
 }
 const grid=i=>i*(.49+.000050*i*i)
 const u=(x-grid(lo))/(grid(hi)-grid(lo))
 assert(u>=0&&u<=1,'Crown fell outside terrain')
 return [mid+lo,u]
}
function depth(a,p){
 const [i,u]=interval(p[0],128),[j,v]=interval(p[2],96)
 const y=(x,z)=>a[(150721+257*z+x)*8+1]
 const row=z=>y(i,z)*(1-u)+y(i+1,z)*u
 return row(j)*(1-v)+row(j+1)*v-p[1]
}
const contact=[]
for(let k=4;k<jobs.length;k+=2){
 const {t}=jobs[k].args
 const [a,b]=[k,k+1].map(i=>{const raw=get(i);const buf=raw.buffer.slice(raw.byteOffset,raw.byteOffset+raw.length)
   const metric=measure(buf,jobs[i].args)
   return {f:new Float32Array(buf),seam:metric.seam}
 })
 let low0=-Infinity,low1=-Infinity,lift=0,spread=0
 for(let j=408*241;j<409*241;j++){
   const p=xyz(a.f,j),q=xyz(b.f,j)
   low0=Math.max(low0,depth(a.f,p))
   low1=Math.max(low1,depth(b.f,q))
   lift=Math.max(lift,q[1]-p[1])
   spread=Math.max(spread,Math.hypot(q[0]-p[0],q[2]-p[2]))
 }
 contact.push({t,low0,low1,lift,spread,seam:Math.max(a.seam,b.seam)})
}
console.table(contact)
assert(contact.some(s=>s.low0>1&&s.low1<.4*s.low0&&s.spread>.4),'Planted edge stayed buried')
assert(contact.every(s=>s.low1<=s.low0+.05),'Splay made intrusion worse')
const report={seam,stations,depositedAtEnd,contact}
writeFileSync(resolve(root,'contact.json'),JSON.stringify(report,null,2))

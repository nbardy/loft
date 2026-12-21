import {tables} from './tables.mjs'
import {plus,minus,unit,basis,solids} from './arc_samples.mjs'
import assert from 'node:assert/strict'
const {max,abs}=Math
const {read,same,shot,report}=tables('flareproof')
const dark=read('Off','ArcExposure')
assert.equal(dark.length,96400*4)
assert(dark.every(x=>x===0))
for(const label of ['Lens','Again'])same('Sun',label,'ArcExposure')
const occluded=solids(read,'Sun')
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

import {tables} from './tables.mjs'
import {plus,basis,solids} from './arc_samples.mjs'
import {smooth} from './shell_faces.mjs'
import assert from 'node:assert/strict'
const {abs,hypot,max}=Math
const {read,same,shot,report}=tables('pallproof')
same('Clear','Below','ArcExposure')
same('High','Behind','ArcExposure')
same('High','Again','ArcExposure')
const set=label=>read(label,'ArcExposure')
const [clear,lower,high,higher,blank]=['Clear','Lower','High','Higher','Blank'].map(set)
const shell=read('High','Shell'),lamp=read('High','VertexLamps')
const blocked=solids(read,'High')
let reached=0,part=0
for(let i=0;i<96400;i++){
   const j=4*i
   for(const t of [lower,high,higher,blank]){
      assert.equal(clear[j],t[j])
      assert.equal(clear[j+2],t[j+2])
   }
   for(const k of [j+1,j+3]){
      assert(clear[k]>=lower[k]&&lower[k]>=high[k]&&high[k]>=higher[k]&&higher[k]>=blank[k])
      assert.equal(blank[k],0)
   }
   if(high[j+3]>0){
      reached++
      if(high[j+3]<clear[j+3])part++
   }
}
function probe(label){
   const job=shot(label,'ArcExposure'),values=set(label)
   const {arc_rays:count,arc_soft_m:w,arc_height_m:h,arc_range_m:distance}=job.live
   const directions=basis(job)
   let queries=0,lit=0,filtered=0,delta=0,large=0,worst=0
   for(let i=13;i<96400;i+=17){
      const v=i*4,u=i*16
      if(!(values[v]>.0001&&values[v+2]>.025&&shell[8*i+5]<-.1&&lamp[u+7]))continue
      const p=Array.from(shell.subarray(8*i,8*i+3))
      const n=Array.from(lamp.subarray(u+4,u+7))
      const plan=directions(n)
      let sum=0
      for(let j=0;j<count;j++){
         const d=plan.sample(j)
         const angle=Math.atan2(d[1],hypot(d[0],d[2]))
         const close=p[1]+distance*Math.tan(angle)
         const T=smooth(h-w,h+w,close)
         if(T>0&&T<1)filtered++
         if(T>0&&!blocked(plus(p,n,lamp[u+7]),d)){sum+=T;lit++}
         queries++
      }
      const diff=abs(values[v+1]-plan.area*sum/count)
      if(diff>.0001)large++
      delta+=diff;worst=max(worst,diff)
   }
   return {label,queries,lit,filtered,delta,large,worst}
}
const measures=['High','Sharp','Wide','Steep','Low sun'].map(probe)
report({reached,part,measures})
assert(reached>0&&part>0)
assert(measures.every(m=>m.queries>0&&m.large*1000<m.queries&&m.delta*1000<m.queries))
assert(measures.map(m=>m.filtered).reduce((a,b)=>a+b)>500)

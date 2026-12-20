import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('volumeproof')
for(const f of ['Shell','Meal','Girth','Swept','Correction'])same('Crest','Again',f)
for(const f of ['AirGrains','Passage','SandPatch'])same('Crest','Crest empty',f)
same('Dive','Dive empty','Shell')
assert(read('Dive','Meal').every(x=>x===0))
const debit=read('Bank','Sources')
const unit=780/49152
function random(x){
 let h=x^(x>>>16);h=Math.imul(h,0x7feb352d);h^=h>>>15;h=Math.imul(h,0x846ca68b)
 return ((h^(h>>>16))>>>8)/16777216
}
// Integrate oriented tetrahedra about the origin. Sum both end caps.
// This does not evaluate any of the moving-face polynomials in the solve.
function solid(a,girth){
 const face=(i,j,k)=>{
    const x=a[j+1]*a[k+2]-a[j+2]*a[k+1]
    const y=a[j+2]*a[k]-a[j]*a[k+2]
    const z=a[j]*a[k+1]-a[j+1]*a[k]
    return a[i]*x+a[i+1]*y+a[i+2]*z
 }
 let total=0
 for(let row=0;row<257;row++){
   for(let x=0;x<240;x++){
     const i=8*(241*row+x),j=i+8,k=i+241*8,l=k+8
     total+=face(i,k,j)+face(l,j,k)
   }
 }
 let top=0
 for(let x=0;x<240;x++){
   const i=x*8,j=i+8
   const [a0,a1,a2]=girth
   total+=a0*(a[i+1]*a[j+2]-a[i+2]*a[j+1])+a1*(a[i+2]*a[j]-a[i]*a[j+2])+a2*(a[i]*a[j+1]-a[i+1]*a[j])
   const k=i+257*241*8
   top+=face(257*241*8,k+8,k)
 }
 return (total+top)/6
}
function run(label){
 const {live,t:seconds}=shot(label,'Shell')
 const t=Math.fround(seconds)
 const raw=read(label+' empty','Shell'),loaded=read(label,'Shell')
 const g=read(label,'Girth'),m=read(label,'Meal'),c=read(label,'Correction')
 const sweep=read(label,'Swept')
 for(const data of [raw,loaded,g,m,c,sweep])assert(data.every(Number.isFinite))
 assert.deepEqual(raw.subarray(257*241*8),loaded.subarray(257*241*8))
 let parcels=0,integral=0,smoothed=0,delta=0,carried=0,constriction=0,scale=0,target=0
 const depth=new Float64Array(512)
 const f=Math.fround
 for(let j=0;j<49152;j++){
   if(random(j+98304+188479)>=live.siphon)continue
   const age=f(t-debit[4*j+2])
   const delay=f(debit[4*j+3]+f(16/f(live.throat_mps)))
   if(age<=delay)continue
   parcels++
   const q=4*live.gut_mps*(age-delay),i=Math.floor(q)
   depth[i]+=1-(q-i);depth[i+1]+=q-i
 }
 let prefix=0,drift=0
 for(let i=0;i<512;i++){
   integral+=m[4*i]/256
   prefix+=m[4*i]/256-depth[i]
   drift=Math.max(drift,Math.abs(prefix))
   smoothed+=m[4*i+1]
   delta+=m[4*i+3]
   constriction=Math.min(constriction,m[4*i+3])
   const end=Math.max(0,Math.min(1,g[5]*4-i))
   carried+=end*m[4*i+3]
 }
 for(let j=0;j<257;j++){
   assert(g[j*8+4]<g[j*8+5]&&g[j*8+6]>15)
   scale=Math.max(scale,Math.abs(g[j*8+3]*c[0]))
   target+=g[j*8+7]
 }
 const before=solid(raw,g),after=solid(loaded,g)
 return {label,parcels,integral,drift,volume:unit*parcels,smoothed,delta,constriction,carried,fill:live.fill,target,
     first:c[3],multiplier:c[0],scale,residual:c[1],before,after,signed:after-before,miss:Math.abs(carried-(after-before))}
}
const records=['First','Crest','Late','Fast','Narrow','Split'].map(run)
report({records})
for(const r of records){
  assert.equal(r.parcels,r.integral)
  assert(r.drift<.3)
  assert(Math.abs(r.smoothed-r.volume)<.003)
  assert(Math.abs(r.delta-r.volume*r.fill)<.003)
  assert(Math.abs(r.target-r.carried)<.003)
  assert(r.miss<.01&&Math.abs(r.residual)<.003)
}
assert(records.some(r=>Math.abs(r.first-r.carried)>.2))
assert(records[3].carried<records[3].volume*.75)

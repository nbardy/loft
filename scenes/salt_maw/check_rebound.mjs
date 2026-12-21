// Verify the trajectory itself, distinct from the two triangle-ray
// classifications in check_through. This includes the first substep.
import {tables} from './tables.mjs'
import {trail} from './intersection.mjs'
import {bed} from './bank.mjs'
import assert from 'node:assert/strict'
const {abs,exp,max,min,hypot,floor}=Math
const course=tables('deflectproof'),control=tables('throughproof')
const {read,same,shot,report}=tables('reboundproof')
const f=course.read('Ledger','Flights'),q=course.read('Ledger','Detour')
const bank=course.read('Ledger','Scour'),old=control.read('Ledger','Flights')
const impulse=course.read('Ledger','Impulse')
const grid=course.read('Ledger','LandingGrid',Uint32Array)
const toUse=new Uint32Array(bank.buffer,bank.byteOffset,bank.length)
const {wind_x,wind_z}=shot('Track','AirGrains').live
same('Track','Again','AirGrains');same('Track','Again','Impulse')
assert(read('Dry','Impulse').every(x=>x===0))
assert.deepEqual(impulse,read('Track','Impulse'))
assert(q.every(Number.isFinite)&&f.every(Number.isFinite))
assert(old.subarray(0,98304*12).every((x,i)=>x===f[i]))
for(const label of ['Fast','Slow'])assert(read(label,'Flights').subarray(0,98304*12).every((x,i)=>x===old[i]))
function pos(i,a){
 const j=12*i
 const w=a-1.6*(1-exp(-a/1.6))
 const [x,y,z]=trail(q,i-98304,f[j+3],a)
 return [f[j]+a*f[j+4]+w*wind_x+x,f[j+1]+a*(f[j+5]-4.905*a)+y,f[j+2]+a*f[j+6]+w*wind_z+z]
}
function impulses(a){
 const costs=[],hits=[]
 let peak=0,missing=0,large=0,n=0
 for(let i=0;i<a.length;i+=4){
    if(a[i+3]<0)missing++
    peak=max(peak,a[i+3])
    large=max(large,a[i+2])
    n+=a[i]
    if(a[i]){costs.push(a[i+1]);hits.push(a[i+2])}
 }
 costs.sort((a,b)=>a-b);hits.sort((a,b)=>a-b)
 return {count:costs.length,n,missing,peak,large,median:costs[floor(costs.length/2)],high:hits[floor(hits.length*.95)]}
}
let highest=0,worst=0,out=0,withdrawn=0,quick=0
const lift=[]
for(let i=98304;i<147456;i++){
 const j=12*i
 assert.equal(f[j+10],8)
 const age=f[j+7],t=f[j+3]+age
 let last=0
 for(let r=i-98304;r<q.length/4;r+=49152){
    assert(q[r*4+1]>=last)
    last=q[r*4+1]
 }
 lift.push(last)
 if(age<.1)quick++
 assert(age>0&&age<5.32&&t<13)
 const [x,y,z]=pos(i,age)
 const tick=floor(t*24),w=t*24-tick
 const value=bed(bank,tick,x,z)*(1-w)+bed(bank,tick+1,x,z)*w
 highest=max(highest,t)
 worst=max(worst,abs(value-y),abs(f[j+11]))
}
for(let i=0;i<961536;i++)withdrawn+=toUse[2*i+1]
for(let i=961536;i<grid.length;i++)out+=grid[i]
assert.equal(withdrawn,50331648)
assert.equal(grid.reduce((x,y)=>x+y,0),150994944)
const frames=['Track','Next'].map(label=>{
 const {t,live}=shot(label,'AirGrains')
 const d=read(label,'AirGrains')
 let maxPosition=0,maxBlur=0,n=0
 for(let i=98304;i<147456;i++){
    const k=i*8
    if(!d[k+3])continue
    const age=t-f[12*i+3],p=pos(i,age),a=pos(i,max(0,age-live.shutter))
    n++
    maxPosition=max(maxPosition,hypot(...p.map((x,j)=>x-d[k+j])))
    maxBlur=max(maxBlur,hypot(...a.map((x,j)=>x-d[k+j]+d[k+j+4])))
 }
 return {label,n,maxPosition,maxBlur}
})
const population=[impulse,read('Fast','Impulse'),read('Slow','Impulse')].map(impulses)
lift.sort((a,b)=>a-b)
const head={count:lift.filter(x=>x>0).length,median:lift[24576],max:lift.at(-1),p95:lift[floor(.95*lift.length)],Jkg:9.81*lift.reduce((s,x)=>s+x)/49152}
report({highest,worst,quick,out:out*1360/100663296,population,frames,head})
assert(population.every(x=>x.missing===0&&x.peak<=18.00001&&x.count>0))
assert(frames.every(x=>x.n>10000&&x.maxPosition<.001&&x.maxBlur<.001))
assert(worst<.001&&quick<492&&head.median<.5)

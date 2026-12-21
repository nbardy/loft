import {decodePath} from './wall_path.mjs'
import {tables} from './tables.mjs'
import {split,offset} from './ballistic.mjs'
import {strict as assert} from 'node:assert'
const {floor,hypot,max,min,abs}=Math
const {read,report,shot}=tables('hingeproof')
const f=read('Ledger','Flights'),b=read('Ledger','Knock')
const {sample,turn,n}=decodePath(read('Ledger','Backwash',Int16Array))
const p=shot('Ledger','Flights').live
let tested=0,peak=0,mean=0,mean2=0,max2=0,clock=0,code=0,recovered=0
let threeCm=0,tenCm=0,over=0,slow=0
const large=[]
for(let i=0;i<49152;i++){
 const t=f[i*12+3],at=b[i*4]
 if(at<=0)continue
 if(i===16854||i===46835)recovered++
 const delta=b[i*4+1]*(1+b[i*4+2])
 const first=floor(t*24)
 // If the date rounded to the tick, the impulse can be assigned to
 // either adjacent segment. Use the first actual stored event for it.
 let j=max(0,floor(at*24)-first-1)
 let r
 for(;j<144;j++){
    r=turn(n*(i+49152*j))
    if(hypot(...r.slice(0,3))>0)break
 }
 assert(j<144)
 const start=max(t,(first+j)/24),dt=(first+j+1)/24-start
 const age=at-t
 const a=[0,1,2].map(d=>sample(i,age,t,d))
 const raw=[0,1,2].map(d=>sample(i,age,t,d,true))
 const e=hypot(...a),lead=hypot(...raw)
 mean+=e;mean2+=lead;tested++
 peak=max(peak,e);max2=max(max2,lead)
 if(lead>.03)threeCm++
 if(lead>.1)tenCm++
 if(e>.001){
    over++
    if(large.length<4)large.push({i,e,lead,at})
 }
 const shift=abs(at-start-dt*r[3])
 const speedError=abs(hypot(...r.slice(0,3))-dt*delta)
 clock=max(clock,shift)
 code=max(code,speedError)
 if(delta>27)slow++
}
const samples=[]
for(const label of ['Before','Touch','After']){
 const air=read(label,'AirGrains'),s=shot(label,'AirGrains')
 const i=794,k=i*12,t=f[k+3],age=s.t-t
 const [a,tau]=f[k+10]===5?split(i,f[k+5],p):[Infinity,0]
 const free=[0,1,2].map(d=>f[k+d]+offset(age,a,tau,f[k+4+d],[p.wind_x,0,p.wind_z][d],d))
 const distance=arr=>hypot(...arr.map((x,d)=>x-free[d]))
 const observed=[0,1,2].map(d=>air[i*8+d])
 const old=distance(free.map((x,d)=>x+sample(i,age,t,d,true)))
 const residual=hypot(...observed.map((x,d)=>x-free[d]-sample(i,age,t,d)))
 samples.push({label,t:s.t,old,current:distance(observed),residual})
 assert(air[i*8+3]>0&&residual<.0002)
}
report({tested,peak,mean:mean/tested,max2,mean2:mean2/tested,threeCm,tenCm,slow,
   over,largest:large,clock,code,recovered,samples})
assert(tested>24850&&max2>.55&&mean<tested*.00025)
assert(clock<.000006&&code<.0002&&over<30)
assert(samples[1].current<.001&&abs(samples[1].old-.562095)<.001)

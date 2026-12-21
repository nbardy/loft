// Integrate the continuous tangent in the old chord frame. This does
// not use the Gauss nodes or the circular-link step used by the GPU.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {smooth} from './bank.mjs'
const {abs,sin,cos,tan,PI,atan2,hypot,min,max,floor}=Math
const {read,shot,same,report}=tables('balanceproof')
const paths=['Still','Forward','Back','Near','Far','Arrive','Depart','Flat','Steep']
const start=read('Still','BurrowSpine'),control=read('Still','Flights')
same('Arrive','Rewind','BurrowSpine')
same('Arrive','Rewind','Flights')
same('Feed','FeedAgain','BurrowSpine')
function geometry(a,bias,wave,roll,t){
 const r=15.75/cos(a),turn=-PI-2*a,initial=-turn*r
 const limit=min(.391,(.089*initial+turn)/4)
 const b=limit*max(-1,min(1,bias+wave*(2*smooth((t-6.82)/3.54)-1)))
 const incline=.051+roll
 const count=1024
 let x=0,y=0
 for(let n=0;n<count;n++){
    const u=(n+.5)/count,theta=turn*u+4*b*u*(1-u)
    x+=sin(theta);y+=cos(theta)
 }
 const span=31.5*count/hypot(x,y),first=-.5*PI-atan2(x,y)
 // The chord's midpoint need not be the maximum of this curve.
 let u=.5
 for(let i=0;i<6;i++)u-=(first+turn*u+4*b*u*(1-u)+.5*PI)/(turn+4*b*(1-2*u))
 let cx=0,h=0
 for(let i=0;i<count;i++){
    const q=u*(i+.5)/count,theta=first+turn*q+4*b*q*(1-q)
    cx+=sin(theta)*span*u/count
    h+=cos(theta)*span*u/count
 }
 return {span,first,b,incline,turn,cx,h}
}
function point(data,id,q){
 const z=min(319,floor(4*q)),s=q*4-z
 const k=12*(id*321+z),m=k+12,h=s*s*(3-2*s)
 return [0,1,2].map(j=>(1-h)*data[k+j]+h*data[m+j]+s*(1-s)*.25*((1-s)*data[k+4+j]-s*data[m+4+j]))
}
function examine(tag){
 const x=read(tag,'BurrowSpine'),flight=read(tag,'Flights')
 const {arch,arch_bias,arch_wave,arch_roll}=shot(tag,'BurrowSpine').live
 let departure=0,spanError=0,hole=0,step=0,kmax=0,match=0,plane=0,crestError=0
 let first=20,final=0,active=0,missing=0
 const crests=[]
 for(let t=0;t<313;t++){
   const sec=t/24,offset=12*(t+1)*321
   if(sec<=4.56){
     for(let j=offset;j<offset+12*321;j++)match=max(match,abs(start[j]-x[j]))
     continue
   }
   if(sec<6.56)continue
   const ref=geometry(arch,arch_bias,arch_wave,arch_roll,sec)
   const d=12*(100794+t+1)
   const v=x[d+10]||ref.span
   const end=point(x,t+1,ref.span)
   const depth=-(14.4+15.75/cos(arch)*(1+sin(arch))*cos(.051))*smooth((sec-8.02)/4.51)
   hole=max(hole,hypot(x[offset],x[offset+1]-depth,x[offset+2]-1.1),hypot(end[0]+31.5,end[1]-depth,end[2]-1.1))
   spanError=max(spanError,abs(v-ref.span))
   departure=max(departure,abs(x[d+1]-ref.first))
   let highest=-Infinity,at=0
   for(let k=offset+12;k<offset+12*321;k+=12){
     step=max(step,abs(.25-hypot(x[k]-x[k-12],x[k+1]-x[k-11],x[k+2]-x[k-10])))
     kmax=max(kmax,hypot(x[k+7],x[k+11]))
     plane=max(plane,abs(x[k+2]-1.1-(x[k+1]-depth)*tan(ref.incline)))
     if(x[k+1]>highest){highest=x[k+1];at=k}
   }
   const s=.5*(x[at-11]-x[at+13])/(x[at-11]+x[at+13]-2*highest)
   const [px,py,pz]=point(x,t+1,((at-offset)/12+s)*.25)
   crestError=max(crestError,hypot(px-ref.cx,py-depth-ref.h*cos(ref.incline),pz-1.1-ref.h*sin(ref.incline)))
   crests.push({t:sec,x:px,y:py,z:pz,span:v,bias:ref.b})
 }
 for(let j=98304*12;j<flight.length;j+=12){
   if(flight[j+10]!==8)continue
   active++
   first=min(first,flight[j+3]);final=max(final,flight[j+3]+flight[j+7])
 }
 const impulse=read(tag,'Impulse')
 for(let k=3;k<impulse.length;k+=4)if(impulse[k]<0)missing++
 const sameFirst=flight.subarray(0,98304*12).every((a,j)=>a===control[j])
 return {tag,match,spanError,departure,hole,step,kmax,plane,crestError,first,final,active,missing,sameFirst,begin:crests[0],end:crests.at(-1),crests}
}
const metrics=paths.map(examine)
report(metrics.map(({crests,...s})=>s))
for(const s of metrics){
 assert(s.hole<.002&&s.crestError<.002&&s.spanError<.0002&&s.departure<.00004&&s.plane<.001,s.tag)
 assert(s.match<.00001&&s.kmax<.091&&s.step<.00004,s.tag)
 assert(s.active===49152&&s.missing===0&&s.sameFirst&&s.final<13,s.tag)
}
assert(abs(metrics[1].begin.x+18.564871)<.002&&abs(metrics[2].begin.x+12.935129)<.002)
assert(metrics[3].begin.z-metrics[0].begin.z>6)
assert(metrics[5].begin.x-metrics[5].end.x>5.6)

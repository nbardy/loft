// Replay the ballistic trajectory and the compressed contacts at
// two arbitrary shutter dates, including every landing and export.
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {forecast} from './bank.mjs'
import {split,offset} from './ballistic.mjs'
const {read,report,same,shot}=tables(process.argv[2]||'wallproof')
const {floor,min,max,hypot,abs,ceil,fround}=Math
const F=49152
const f=read('Ledger','Flights'),old=read('Free','Flights'),blow=read('Ledger','Blow')
const path=read('Ledger','Backwash',Int16Array),planes=read('Ledger','Enclosure')
const bed=read('Ledger','SandHistory'),p=shot('Ledger','Flights').live
const wind=[p.wind_x,0,p.wind_z],ticks=new Uint32Array(313)
same('Ledger','Sun','Flights');same('Ledger','Sun','AirGrains')
same('Ledger','Late','Flights');same('Ledger','Late','LandingGrid')
const grids=['Ledger','Loose'].map(label=>read(label,'LandingGrid',Uint32Array))
const cameras=['Ledger','Late'].map(label=>({air:read(label,'AirGrains'),time:shot(label,'AirGrains').t,n:0}))
function displacement(i,age,t,d){
 if(age<=0||i>=F)return 0
 const b=floor(t*24)
 const u=min(168-b,24*(age+t)-b)
 const j=max(1,ceil(u))-1,w=j?u-j:min(1,age/((b+1)/24-t))
 const k=4*(i+F*j)+d
 const v=n=>path[n]*path[n-d+3]/32767
 return v(k)*w+(j?v(k-4*F)*(1-w):0)
}
let touched=0,shift=0,hit=0,peak=0,largest=0,steps=0,landing=0,flight=0,motion=0,miss=0,late=0,peakHeight=0
let radius=0,unit=0
for(let k=0;k<planes.length;k+=4){
 unit=max(unit,abs(hypot(planes[k],planes[k+1],planes[k+2])-1))
 assert(Number.isFinite(planes[k+3]))
}
for(let i=0;i<2*F;i++){
 const j=i*12,t=f[j+3],seconds=f[j+7],date=t+seconds
 assert(seconds>0&&date<13)
 ticks[ceil(fround(24*fround(date)))]+=256*f[j+9]
 if(i>=F){
   for(let d=0;d<12;d++)assert.equal(f[j+d],old[j+d])
   continue
 }
 for(const d of [3,4,5,6,8,9,10])assert.equal(f[j+d],old[j+d])
 if(date>7)late++
 if(blow[i*4]+blow[i*4+1]>0)touched++
 if(blow[i*4]>0)shift++
 if(blow[i*4+1]>0)hit++
 peak=max(peak,blow[i*4+3])
 largest=max(largest,blow[i*4])
 steps+=blow[i*4+1]
 const [a,tau]=f[j+10]===5?split(i,f[j+5],p):[Infinity,0]
 const place=(s,d)=>f[j+d]+offset(s,a,tau,f[j+d+4],wind[d],d)+displacement(i,s,t,d)
 const [x,y,z]=[0,1,2].map(d=>place(seconds,d))
 const error=y-forecast(bed,date,x,z)
 landing=max(landing,abs(error))
 miss=max(miss,abs(error-f[j+11]))
 for(const cam of cameras){
   const k=8*i,age=cam.time-t
   if(cam.air[k+3]===0)continue
   assert(age>=0&&age<=seconds)
   cam.n++
   peakHeight=max(peakHeight,cam.air[k+1])
   for(let d=0;d<3;d++){
      const stop=place(age,d),start=place(max(0,age-p.shutter),d)
      flight=max(flight,abs(stop-cam.air[k+d]))
      motion=max(motion,abs(stop-start-cam.air[k+4+d]))
   }
 }
}
for(let k=0;k<path.length;k+=4)radius=max(radius,path[k+3])
for(let i=0;i<313;i++){
 const total=grids[0].subarray(i*3072,i*3072+3072).reduce((a,x)=>a+x,grids[0][961536+i])
 assert.equal(total,ticks[i],'Tick '+i)
}
const volumes=grids.map(g=>g.reduce((a,x)=>a+x))
const exports=grids.map(g=>g.subarray(961536).reduce((a,x)=>a+x)*1360/100663296)
report({touched,shift,hit,peak,largest,steps,late,unit,radius,landing,miss,peakHeight,flight,motion,
  cameras:cameras.map(c=>[c.time,c.n]),volumes,exports})
assert(volumes.every(x=>x===100663296))
assert(touched>F*.5&&unit<1e-5&&peak<27.0001&&radius<120)
assert(landing<.002&&miss<.0005&&flight<.001&&motion<.001)

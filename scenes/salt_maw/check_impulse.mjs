// Measure energy and launch direction, integrate each new arrival to
// the forecast and compare the grid debit with the returned parcels.
import {tables} from './tables.mjs'
import {offset,split} from './ballistic.mjs'
import {dune} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,same,shot,report}=tables('impulseproof')
const {min,max,abs,sqrt,floor,ceil,sin,cos,hypot,atan2,PI,fround}=Math
const F=49152,history=read('Base','SandHistory'),contacts=read('Base','FirstRise')
const old=read('Base','Flights'),rise=read('Rise','Flights'),turn=read('Slide','Flights')
const still=read('Plain','Flights'),air=read('Both','AirGrains')
for(const key of ['Flights','LandingGrid'])same('Both','Return',key)
for(const key of ['Both','Plain'])same('Base',key,'FirstRise')
function top(t,x,z){
 function rot(k,r){
   const u=max(0,min(127,2*r-.5)),v=min(312,24*t)
   const i=min(126,floor(u)),j=min(311,floor(v))
   const base=2*(128*(k*313+j)+i)
   const y=n=>history[n]+(u-i)*(history[n+2]-history[n])
   return y(base)+(v-j)*(y(base+256)-y(base))
 }
 return dune(x,z)+rot(0,hypot(x,z))+rot(1,hypot(x+31.5,z-1.1))
}
function check(name,base){
 const f=read(name,'Flights'),grid=read(name,'LandingGrid',Uint32Array)
 const {live:p,t}=shot(name,'Flights')
 const wind=[p.wind_x,0,p.wind_z],ticks=new Uint32Array(313)
 let err=0,energy=0,peak=0,share=0,from=0,tot=0,tangent=0,apex=0,flight=0,contact=0,checked=0,miss=0
 let pairs=0,untouched=0,pinned=0
 for(let i=0;i<2*F;i++){
    const j=i*12,t0=f[j+3],age=f[j+7],type=f[j+10],at=t0+age
    assert(at<13&&age>0)
    ticks[ceil(fround(24*fround(at)))]+=f[j+9]*256
    const [a,tau]=type===5?split(i,f[j+5],p):[Infinity,0]
    const place=(d,seconds)=>f[j+d]+offset(seconds,a,tau,f[j+d+4],wind[d],d)
    const pos=[0,1,2].map(d=>place(d,age))
    const residual=pos[1]-top(at,pos[0],pos[2])
    contact=max(contact,abs(residual))
    miss=max(miss,abs(f[j+11]-residual))
    if(name==='Both'&&air[i*8+3]!==0){
       // The same slot carries a riding grain before detachment.
       // Backwards ballistic integration has no meaning in this interval.
       if(t<t0){
          assert(type===6&&i>=F&&t>=f[j+8])
          pinned++
       }else{
          for(let d=0;d<3;d++)flight=max(flight,abs(place(d,t-t0)-air[8*i+d]))
          checked++
       }
    }
    if(i>=F||type<4){
       for(let d=0;d<12;d++)assert(f[j+d]===base[j+d])
       untouched++
       continue
    }
    const u=i%384,op=(u+192)%384,k=12*(i-u+op)
    const a0=2*PI*(u+.5)/384,x=cos(a0),z=sin(a0)
    const pressure=(q,s)=>16+max(0,.48*contacts[4*q+1]+s*(x*contacts[4*q]+z*contacts[4*q+2]))**2
    const alpha=atan2(-z*contacts[4*u]+x*contacts[4*u+2],max(3,.46*contacts[4*u+1]))
    const angle=atan2(x*base[j+6]-z*base[j+4],x*base[j+4]+z*base[j+6])
    const yaw=min(1.29,max(-1.29,angle+p.sheet_turn*alpha))
    const rad=hypot(base[j+4],base[j+6])
    let target=base[j+5]**2
    if(f[k+10]>=4){
       const sum=base[j+5]**2+base[k+5]**2
       const goal=sum*pressure(u,1)/(pressure(u,1)+pressure(op,-1))
       target+=p.sheet_lift*(goal-target)
       energy=max(energy,abs(f[j+5]**2+f[k+5]**2-sum)/sum)
       pairs++
    }
    for(const d of [0,1,2,3,8,9,10])assert.equal(f[j+d],base[j+d])
    err=max(err,abs(sqrt(target)-f[j+5]),abs(f[j+4]-rad*cos(a0+yaw)),abs(f[j+6]-rad*sin(a0+yaw)))
    peak=max(peak,abs(f[j+4]**2+f[j+6]**2-rad**2)/rad**2)
    if(name==='Both'){
       for(const d of [4,6])assert.equal(f[j+d],turn[j+d])
       assert.equal(f[j+5],rise[j+5])
       assert.equal(f[j+5],still[j+5])
    }
    if(13*x+9*z>0){share+=f[j+5]**2;from+=base[j+5]**2}
    tot+=base[j+5]**2
    apex=max(apex,f[j+1]+f[j+5]**2/19.62)
    tangent+=abs(yaw-angle)
 }
 let units=0
 for(let i=0;i<313;i++){
   const sum=grid.subarray(i*3072,i*3072+3072).reduce((s,x)=>s+x,grid[i+961536])
   assert.equal(sum,ticks[i])
   units+=sum
 }
 const result={name,pairs:pairs/2,untouched,units,energy,peak,err,forward:share/tot,before:from/tot,angle:tangent/F*180/PI,
     apex,flight,contact,checked,pinned,miss}
 console.log(result)
 assert(energy<5e-6&&peak<5e-6&&err<.0002&&units===100663296)
 assert(contact<.003&&miss<.00025&&flight<.001)
 if(name==='Both'){
    assert(checked>F&&pinned>30000&&pairs===F)
    assert(abs(share/tot-.820129)<.00002&&abs(from/tot-.408995)<.00002)
    assert(abs(apex-30.44048)<.0005)
 }
 return result
}
report([check('Both',old),check('Partial',read('Mixed','Flights'))])

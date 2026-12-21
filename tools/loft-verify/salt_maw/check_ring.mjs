// Recover the equilibrium from the contact inequalities alone. A ring
// cut through a free span or an incorrectly signed load fails here even
// if the picture happens to be continuous on the camera side.
import {tables} from './tables.mjs'
import {smooth} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,same,shot,report}=tables('stringproof')
const {abs,max,min,round,PI}=Math
for(const field of ['Bearings','Tension','JawPrint','Pressure'])same('Main','Again',field)
same('Bare','Main','Levers')
same('Main','Empty','Tension')
same('Dive','Old','Shell')
for(const [id,f] of [['Dive','Bearings'],['Bare','Tension'],['Empty','Pressure']])assert(read(id,f).every(x=>x===0))
const lever=read('Main','Levers')
const free=read('Bare','JawPrint')
const roll=(l,t)=>l.roll+.24-.49*smooth((t-4.8)/3.04)+.14*smooth((t-9.1)/3.5)
const toe=(l,t,i)=>(round((i/240-roll(l,t)/(2*PI))*3)+3)%3
function measure(id){
 const b=read(id,'Bearings'),d=read(id,'Tension'),j=read(id,'JawPrint')
 const settings=shot(id,'Tension').live
 const k=settings.sag_m*(PI/120)**2
 let violation=0,drift=0,disagreement=0,loadError=0,peak=0,ticks=0,knots=0,minimum=3.7
 const timeline=[]
 for(let t=0;t<109;t++){
    const sec=(156+t)/24
    const press=[-1e6,-1e6,-1e6]
    let total=0
    for(let i=0;i<240;i++){
       const h=t*240+i,y=b[4*h+1],g=b[4*h]
       const prev=t*240+(i+239)%240,next=t*240+(i+1)%240
       const reaction=2*k+2*y-b[4*prev+1]-b[4*next+1]
       const weight=smooth((sec-6.82)/.54)-smooth((sec-9.94)/.64)
       const v=p=>b[4*(h+240*p)+1]
       const target=weight?weight*(v(-2)+4*v(-1)+6*v(0)+4*v(1)+v(2))/16:0
       let lower=-3.7
       for(let r=0;r<12;r++){
          const z=t*2880+r*240+i
          lower=max(lower,(free[4*z+3]-.86)/max(.25,lever[z]))
          const moved=d[h]*lever[z],m=toe(settings,sec,i)
          press[m]=max(press[m],j[4*z+3])
          drift=max(drift,abs(free[4*z+3]-moved-j[4*z+3]),abs(free[4*z+1]+moved-j[4*z+1]))
       }
       disagreement=max(disagreement,abs(g-min(3.7,lower)),abs(reaction-b[4*h+2]),abs(target-d[h]))
       violation=max(violation,g-y,-reaction,min(abs(y-g),abs(reaction)))
       minimum=min(minimum,d[h])
       total+=reaction
       if(t>=24&&t<=72&&reaction>1e-5)knots++
    }
    loadError=max(loadError,abs(total-480*k))
    if(t>=24&&t<=72){
       ticks+=Number(press.every(x=>x>.5))
       peak=max(peak,...press)
       if(t%4===0)timeline.push([sec,...press])
    }
 }
 return {id,sag:settings.sag_m,violation,drift,disagreement,loadError,peak,ticks,knots:knots/49,minimum,timeline}
}
function after(id){
 const {live:l,t}=shot(id,'Shell'),f=read(id,'Shell')
 assert(f.every(Number.isFinite))
 const height=(x,z)=>{
   const at=(u,v)=>8*(150721+u+257*v)
   let i=0,j=0
   for(let s=128;s>=1;s>>=1){
     if(i+s<256&&f[at(i+s,0)]<x)i+=s
     if(j+s<192&&f[at(0,j+s)+2]<z)j+=s
   }
   const a=at(i,j),b=at(i+1,j),c=at(i,j+1),d=at(i+1,j+1)
   const u=(x-f[a])/(f[d]-f[a]),v=(z-f[a+2])/(f[d+2]-f[a+2])
   assert(u>=0&&u<=1&&v>=0&&v<=1)
   return u+v<=1?f[a+1]*(1-u-v)+u*f[b+1]+v*f[c+1]:f[d+1]*(u+v-1)+(1-u)*f[c+1]+(1-v)*f[b+1]
 }
 const gap=[1e5,1e5,1e5],count=[0,0,0]
 let seam=0
 for(let v=360;v<=426;v++){
    const a=v*241*8,b=a+240*8
    seam=max(seam,Math.hypot(f[a]-f[b],f[a+1]-f[b+1],f[a+2]-f[b+2]))
    for(let i=0;i<240;i++){
       const u=8*(241*v+i),lobe=toe(l,t,i)
       const dist=f[u+1]-height(f[u],f[u+2])
       gap[lobe]=min(gap[lobe],dist)
       if(dist<=.06)count[lobe]++
    }
 }
 return {id,t,gap,count,seam}
}
const pressures=read('Main','Pressure',Uint32Array)
assert(pressures.some(x=>x>0))
const shifts=read('Main','ForcedGrid',Int32Array)
for(let i=0;i<313;i++){
 let integral=0
 for(let j=0;j<3072;j++)integral+=shifts[2*(3072*i+j)+1]
 assert.equal(integral,0)
}
const loads=['Fine','Half','Mid','Main','Loose'].map(measure)
const surface=['Bare','First','Main','Last'].map(after)
report({loads,surface})
for(const e of loads)assert(max(e.violation,e.drift,e.disagreement)<.00001&&e.loadError<.0001)
assert(loads[3].ticks>=44)
assert(surface.slice(1).every(x=>max(...x.gap)<.2&&x.seam<.0001))

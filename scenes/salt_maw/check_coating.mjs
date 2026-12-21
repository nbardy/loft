// Reconstruct the address from the discharge time, find the visible
// triangle in the deposited mesh and measure the full displacement.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('pinproof')
const F=49152,unit=1360/(8*F),cells=491520
const total=a=>a.reduce((x,y)=>x+y,0)
const flights=read('Main','Flights')
const hash=i=>{
 let x=Math.imul(i^(i>>>16),0x7feb352d)
 x=Math.imul(x^(x>>>15),0x846ca68b)
 return (x^(x>>>16))>>>0
}
const rand=i=>(hash(i)>>>8)/16777216
const smooth=x=>{x=Math.max(0,Math.min(1,x));return x*x*(3-2*x)}
for(const label of ['Again','Return'])for(const table of ['Flights','AirGrains'])same('Main',label,table)
same('Main','Return','LandingGrid')
const loading=[]
for(const label of ['Loose','Main','Slide','Gone','Heavy','Half']){
 const f=read(label,'Flights')
 let held=0,emergency=0,loose=0,first=13,last=0,hit=0,miss=0,changed=0
 assert.equal(f.length,3*F*12)
 for(let j=0;j<F*12;j++)assert.equal(f[j],flights[j],'Runoff changed vent')
 const ticks=new Uint32Array(313)
 for(let i=0;i<2*F;i++){
    const k=i*12
    const time=f[k+3],land=Math.fround(time+f[k+7])
    assert(land<13&&land>time&&time>=f[k+8])
    ticks[Math.ceil(Math.fround(land*24))]+=256*f[k+9]
    if(i<F)continue
    assert.equal(f[k+9],1)
    switch(f[k+10]){
       case 6: held++;break
       case 2: emergency++;continue
       case 1: case 0: loose++;continue
       default: throw Error('Unknown load')
    }
    if(f[k]!==flights[k])changed++
    first=Math.min(first,time)
    last=Math.max(last,time)
    hit=Math.max(hit,land)
    miss=Math.max(miss,Math.abs(f[k+11]))
 }
 if(['Main','Heavy','Gone'].includes(label)){
    const grid=read(label,'LandingGrid',Uint32Array)
    assert.equal(total(grid),100663296)
    for(let j=0;j<313;j++)assert.equal(ticks[j],total(grid.subarray(j*3072,(j+1)*3072))+grid[961536+j])
 }
 loading.push({label,held,emergency,loose,first,last,hit,miss,changed})
}
function chart(i,depart,t,glide){
 const j=((i*5999)%49152)%96
 const k=hash(i+91411)
 const phase=Math.max(0,Math.min(1,(depart-1)/1.28))
 const s=8.63-26.78*phase**1.68+.49*(rand(i+27791)-.5)
 const age=Math.max(0,t-Math.max(depart,1.48-.027*s))
 const slide=9.81*glide*(.682+.292*rand(j+5968))*.53*(age+.53*Math.expm1(-age/.53))
 const a=2*Math.PI*(j+.5+.824*(rand(j+348)-.5))/96
 const lane=.074*Math.sin(12*a+.57*Math.sin(5*a)+.48)+.041*Math.sin(6*a-.81)
 const angle=a+(.38+.62*smooth(slide/3.65))*lane+.036*Math.sin(4*a+.173*s-.078*slide)+.029*(rand(k)-.5)
 return [240*((angle/(2*Math.PI)+1)%1),6.25*(55+s-slide),.058+.149*rand(k+7)]
}
const anchors=[]
for(const label of ['Early','Main','Up','Down']){
 const {live:p,t}=shot(label,'Shell'),mesh=read(label,'Shell'),air=read(label,'AirGrains')
 let count=0,max=0,free=0,dead=0,mass=0,grit=0
 for(let i=0;i<2*F;i++){
   const k=i*12,w=i*8
   const debit=flights[k+8],release=flights[k+3]
   if(!air[w+3]){dead++;continue}
   const m=flights[k+9]*unit
   mass+=m
   if([4,6].includes(flights[k+10]))grit+=m*(1-p.fines)
   if(flights[k+10]!==6)continue
   assert(t>=debit)
   if(t>=release){free++;continue}
   const [x,y,r]=chart(i,debit,t,p.glide)
   assert(x>=0&&x<240&&y>0&&y<400)
   const ix=Math.floor(x),iy=Math.floor(y),u=x-ix,v=y-iy
   const a=8*(241*iy+ix)
   const d=[]
   for(let j=0;j<3;j++){
      const m=a+j
      const point=u+v<=1?mesh[m]*(1-u-v)+mesh[m+8]*u+mesh[m+8*241]*v:
        mesh[m+8*242]*(u+v-1)+mesh[m+8]*(1-v)+mesh[m+8*241]*(1-u)
      d.push(air[w+j]-point)
   }
   max=Math.max(max,Math.abs(r-Math.hypot(...d)))
   count++
 }
 if(label==='Main'){
    const integrated=total(read(label,'DustDensity',Uint32Array).subarray(0,cells))/1048576
    const resolved=total(read(label,'Pebbles',Uint32Array))/1048576
    assert(Math.abs(integrated-mass)<.1&&Math.abs(resolved-grit)<.1,'Lost or duplicated volume')
 }
 anchors.push({label,t,count,attached:count*unit,free,max,mass,grit,dead})
}
const intervals=[]
for(const [a,b] of [['Before','Main'],['Main','After']]){
 const s=read(a,'AirGrains'),f=read(b,'AirGrains'),t=shot(b,'AirGrains').t
 let n=0,crossed=0,worst=0
 for(let i=F;i<2*F;i++){
    const j=i*8,k=i*12
    if(!s[j+3]||!f[j+3]||flights[k+10]!==6)continue
    const release=flights[k+3]
    if(release<=t&&release>t-1/48)crossed++
    for(let c=0;c<3;c++)worst=Math.max(worst,Math.abs(f[j+c]-f[j+c+4]-s[j+c]))
    n++
 }
 intervals.push({a,b,n,crossed,worst})
}
report({loading,anchors,intervals})
assert(loading.every(l=>l.miss<.004))
assert(loading[0].held===0&&loading[1].held===F&&loading[2].changed>.99*F&&loading[5].held===F/2)
assert(anchors.every(a=>a.count>500&&a.max<.002))
assert(intervals.every(i=>i.n>10000&&i.worst<.0002)&&intervals[0].crossed>20)

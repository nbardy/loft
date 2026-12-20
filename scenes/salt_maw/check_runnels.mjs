// Replay runoff in double precision from sampled surface positions.
// No access to the GPU force or speed. The packed track is output only.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('runnelproof')
const F=49152,W=16*Math.PI
const X=read('Main','RunoffSurface'),tracks=read('Main','Runnels',Uint32Array)
const lock=read('Gripped','Runnels',Uint32Array),f=read('Main','Flights'),p=shot('Main','Flights').live
const m=read('Main','Shell'),air=read('Up','AirGrains')
assert.equal(X.length,145*96*64*4)
assert.equal(tracks.length,145*F)
assert.equal(read('Main','LandingGrid',Uint32Array).reduce((s,x)=>s+x),100663296)
for(const label of ['Shift','Again'])for(const field of ['Flights','AirGrains'])same('Main',label,field)
same('Main','Again','LandingGrid')
same('Main','Later','Runnels')
const hash=i=>{
 let x=Math.imul(i^(i>>>16),0x7feb352d)
 x=Math.imul(x^(x>>>15),0x846ca68b)
 return (x^(x>>>16))>>>0
}
const rand=k=>(hash(k)>>>8)/16777216
const dot=(a,b)=>a.reduce((t,x,i)=>t+x*b[i],0)
const unroll=x=>x-W*Math.round(x/W)
const step=(u,v,c,t,dt)=>[u+v*t*(-Math.expm1(-dt/t))+t*(dt+t*Math.expm1(-dt/t))*c,v+(v-t*c)*Math.expm1(-dt/t)]
const frac=x=>x-Math.floor(x)
const axes=[0,1,2]
let maximumWorkError=0,visits=0
function calculate(x,y,layer,mu){
 const u=96*frac(x/W),v=Math.max(0,Math.min(63,(y+41.4)/.8))
 const i=Math.min(95,Math.floor(u)),j=Math.min(62,Math.floor(v))
 const a=4*(layer*6144+j*96+i),b=4*(layer*6144+j*96+(i+1)%96)
 const dx=axes.map(k=>((X[b+k]-X[a+k])*(1-(v-j))+(X[b+384+k]-X[a+384+k])*(v-j))*96/W)
 const dy=axes.map(k=>((X[a+384+k]-X[a+k])*(1-(u-i))+(X[b+384+k]-X[b+k])*(u-i))/.8)
 const A=dot(dx,dx)+.024,B=dot(dx,dy),C=dot(dy,dy)+.024
 const det=A*C-B*B
 const gu=-9.81*dx[1],gv=-9.81*dy[1]
 const du=(gu*C-B*gv)/det,dv=(gv*A-B*gu)/det
 const motion=axes.map(k=>dx[k]*du+dy[k]*dv)
 const work=-9.81*motion[1]
 maximumWorkError=Math.max(maximumWorkError,Math.abs(work-dot(motion,motion)-.024*(du*du+dv*dv)))
 assert(work>=-1e-9)
 const normal=axes.map(k=>dx[(k+1)%3]*dy[(k+2)%3]-dx[(k+2)%3]*dy[(k+1)%3])
 const factor=p.glide*Math.max(0,1-mu*Math.abs(normal[1])/Math.max(1.e-6,Math.hypot(normal[0],normal[2])))*Math.min(1,9.81/Math.max(1.e-6,Math.hypot(du,dv)))
 visits++
 return [du*factor,dv*factor]
}
let registered=0,check=0
for(let j=0;j<64;j++)for(let i=0;i<96;i+=2){
 const a=4*(36*6144+96*j+i),b=8*(241*(85+j*5)+5*i/2)
 registered=Math.max(registered,...axes.map(k=>Math.abs(X[a+k]-m[b+k])))
 check++
}
const uOf=c=>W*(c&65535)/65535,vOf=c=>50.4*(c>>>16)/65535-41.4
const error=[],lateral=[]
let bound=0,first=0,receipts=0
for(let q=0;q<F;q++){
 const i=q+F,k=i*12
 assert(f[k+10]===6&&f[k+9]===1)
 const when=Math.round(24*f[k+3])-24
 assert(when>0&&when<=144)
 const path=tracks[F*54+q]
 if(air[i*8+3]>0&&when>54)lateral.push(Math.abs(unroll(uOf(path)-uOf(tracks[q]))))
 if(q%37!==3)continue
 const depart=f[k+8],seed=hash(i+91411)
 const s=8.63-26.78*((depart-1)/1.28)**1.68+.49*(rand(i+27791)-.5)
 const start=Math.max(depart,1.48-.027*s),mu=p.repose*(.44+.39*rand(seed+3)),tau=.461+.162*rand(seed+5)
 const a=W*((i*5999)%F%96+.5)/768
 let x=8*(a+.211*Math.sin(5*a+.19*s)+.134*Math.sin(7*a-.37*s)+.112*(rand(seed)-.5)),y=s,dx=0,dy=0
 first=Math.max(first,Math.abs(unroll(x-uOf(tracks[q]))),Math.abs(y-vOf(tracks[q])))
 for(let j=0;j<when;j++){
   const dt=Math.min(1/24,Math.max(0,1+(j+1)/24-start))
   const [gx,gy]=calculate(x,y,j,mu)
   ;[x,dx]=step(x,dx,gx,tau,dt)
   ;[y,dy]=step(y,dy,gy,tau,dt)
   if(y>8.992||y< -41.4){y=Math.min(8.992,Math.max(-41.4,y));dy=0}
   const word=tracks[(j+1)*F+q]
   const miss=Math.hypot(unroll(x-uOf(word)),y-vOf(word))
   if(j+1===when)error.push(miss)
   bound=Math.max(bound,miss)
   receipts++
 }
}
for(let j=F;j<lock.length;j++)assert.equal(lock[j],lock[j%F],'Motion at zero mobility')
const changes=[]
for(const name of ['Gripped','Wider','Old','Later']){
 const variant=read(name,'Flights')
 let altered=0
 for(let k=0;k<12*F;k++)assert.equal(f[k],variant[k])
 for(let i=F;i<2*F;i++)if(f[12*i]!==variant[12*i])altered++
 changes.push([name,altered])
}
const quantiles=a=>{
 a.sort((r,s)=>r-s)
 return [a.length,...[.5,.95,.99,1].map(u=>a[Math.floor((a.length-1)*u)])]
}
const slope=lateral.filter(x=>x>.1).length/lateral.length
const summaries={check,registered,maximumWorkError,visits,first,bound,receipts,release:quantiles(error),side:quantiles(lateral),slope,changes}
report(summaries)
assert(first<.00041&&maximumWorkError<1e-7&&registered<.0002)
assert(summaries.release[1]<.002&&slope>.25&&changes.every(([n,k])=>k>1000))

// Independently integrate the relaxed velocity using double precision.
// Include streaks that begin on a fragment and end on a loose grain.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('liftproof')
const F=49152,M=1360/(8*F)
const reference=read('Unbroken','Flights')
const sum=x=>x.reduce((a,b)=>a+b,0)
function hash(i){
 let x=Math.imul(i^(i>>>16),0x7feb352d)
 x=Math.imul(x^(x>>>15),0x846ca68b)
 return (x^(x>>>16))>>>0
}
const rand=i=>(hash(i)>>>8)/16777216
function split(i,v,p){
 const key=hash(i+11723),tau=(.881+.238*rand(key))*p.settle_mps/9.81
 return [tau*(.057+.837*rand(key+1))*(.55+.45*Math.min(1,16/Math.max(.1,v))),tau]
}
function offset(age,s,tau,v,wind,j){
 const g=j===1?9.81:0,t=Math.min(age,s)
 const d=t*v-.5*g*t*t+wind*(t+1.6*Math.expm1(-t/1.6))
 if(age<=s)return d
 const dt=age-s,at=v-g*s-wind*Math.expm1(-s/1.6)
 const terminal=wind-g*tau
 return d+terminal*dt-(at-terminal)*tau*Math.expm1(-dt/tau)
}
for(const label of ['Roll','Powder','Return'])same('Mixed',label,'Flights')
for(const field of ['AirGrains','LandingGrid'])same('Mixed','Return',field)
same('Mixed','Powder','DustDensity')
assert.equal(sum(read('Powder','Pebbles',Uint32Array)),0)
const fractions=[],ledgers=[],samples=[]
for(const label of ['Mixed','Drift','Slow','Fast','Low','High','Half','Quarter']){
 const f=read(label,'Flights'),p=shot(label,'Flights').live
 const ticks=new Uint32Array(313)
 let n=0,miss=0,late=0,last=0,unchanged=0
 for(let i=0;i<2*F;i++){
    const j=12*i,age=f[j+7],at=Math.fround(f[j+3]+age)
    assert(age>0&&at>0&&at<13,'Excessive time aloft')
    ticks[Math.ceil(Math.fround(24*at))]+=256*f[j+9]
    if(i>=F)continue
    assert(f[j+10]===4||f[j+10]===5)
    assert(f[j+3]===f[j+8]&&f[j+9]===7)
    if(!['Low','High'].includes(label)){
       for(let k=0;k<7;k++)assert.equal(f[j+k],reference[j+k],'Release changed the launch')
       if(f[j+10]===4&&label!=='Drift'){
          assert.equal(age,reference[j+7])
          unchanged++
       }
    }
    if(f[j+10]!==5)continue
    n++
    last=Math.max(last,at)
    if(at>=7)late++
    miss=Math.max(miss,Math.abs(f[j+11]))
 }
 assert.equal(n,Math.round(F*p.winnow))
 fractions.push({label,n,volume:n*7*M,unchanged,miss,last,late})
 if(['Half','Quarter'].includes(label))continue
 const grid=read(label,'LandingGrid',Uint32Array)
 assert.equal(sum(grid),100663296)
 for(let i=0;i<313;i++)assert.equal(ticks[i],grid[961536+i]+sum(grid.subarray(i*3072,(i+1)*3072)))
 ledgers.push({label,exported:sum(grid.subarray(961536))*M/256})
}
for(const label of ['Mixed','Roll','Start','Drop','Drift','Slow','Fast','Low','High']){
 const {live:p,t}=shot(label,'AirGrains'),air=read(label,'AirGrains')
 const f=read(['Roll','Start','Drop'].includes(label)?'Mixed':label,'Flights')
 const distances=[],wind=[p.wind_x,0,p.wind_z]
 let n=0,partials=0,error=0,streak=0,coarse=0,total=0
 for(let i=0;i<2*F;i++){
   const j=12*i,k=8*i
   if(air[k+3]===0)continue
   total+=M*f[j+9]
   if(f[j+10]===4)coarse+=M*f[j+9]*(1-p.fines)
   if(f[j+10]!==5)continue
   const age=t-f[j+3],past=Math.max(0,age-p.shutter)
   const [s,tau]=split(i,f[j+5],p)
   if(past<s&&age>=s)partials++
   let d=0
   for(let a=0;a<3;a++){
      const at=(t,b=s)=>offset(t,b,tau,f[j+4+a],wind[a],a)
      const x=at(age)
      error=Math.max(error,Math.abs(air[k+a]-f[j+a]-x))
      streak=Math.max(streak,Math.abs(air[k+4+a]-x+at(past)))
      d+=(x-at(age,Infinity))**2
   }
   distances.push(Math.sqrt(d))
   n++
 }
 const median=distances.sort((a,b)=>a-b)[Math.floor(n*.5)]??0
 samples.push({label,t,n,median,partials,error,streak})
 if(label==='Mixed'){
    const actual=sum(read(label,'Pebbles',Uint32Array))/1048576
    const cloud=sum(read(label,'DustDensity',Uint32Array).subarray(0,491520))/1048576
    assert(Math.abs(actual-coarse)<.1&&Math.abs(cloud-total)<.1,'Optical split lost material')
    samples.at(-1).optics={actual,coarse,cloud,total}
 }
}
report({fractions,ledgers,samples})
assert(fractions.every(x=>x.miss<.003))
assert(samples.every(x=>x.error<.0001&&x.streak<.0001))
assert(samples[0].median>2&&samples.reduce((s,r)=>s+r.partials,0)>50)

// Reconstruct first arrival from material positions and the two
// axisymmetric forecasts, independently of the per-pair rank inverse.
import {tables} from './tables.mjs'
import {smooth,dune} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('leadproof')
const {abs,min,max,exp,sin,cos,tanh,floor,ceil,hypot,round,PI,fround}=Math
for(const key of ['Outcrop','FirstRise'])same('Dry','Main',key)
for(const key of ['FirstRise','Flights'])for(const name of ['Again','Eye'])same('Main',name,key)
same('Again','Main','LandingGrid')
assert(read('First','FirstRise').every(v=>v===0))
const material=read('Main','RunoffSurface'),profile=read('Main','SandHistory')
const hit=read('Main','Outcrop'),arrivals=read('Main','FirstRise')
function gap(k,t){
 const [x,y,z]=material.subarray(k,k+3)
 const mound=(j,r)=>{
    const f=max(0,min(127,r*2-.5)),i=min(126,floor(f))
    const o=2*(128*(j*313+t)+i)
    return profile[o]+(f-i)*(profile[o+2]-profile[o])
 }
 return y-dune(x,z)-mound(0,hypot(x,z))-mound(1,hypot(x+31.5,z-1.1))
}
let mark=0,clipped=0,untouched=0,position=0,velocity=0,clock=0
const contact=[]
for(let i=0;i<1152;i++){
 let a=4*(96*52+i),low=gap(a,24),made=false
 const h=8*i
 for(let t=25;t<=72;t++){
    const b=a+4*6144,high=gap(b,t)
    if(low>=0||high>=0){
       const u=low>=0?0:-low/(high-low)
       const p=[],v=[]
       const time=(t-1+u)/24
       for(let k=0;k<3;k++){
          const r=material[b+k]-material[a+k]
          p.push(material[a+k]+r*u);v.push(24*r)
          position=max(position,abs(p[k]-hit[h+k]))
          velocity=max(velocity,abs(v[k]-hit[h+4+k]))
       }
       clock=max(clock,abs(hit[h+3]-time))
       assert.equal(hit[h+7],low>=0?2:1)
       if(low>=0)clipped++
       contact.push([p,v,time]);mark++;made=true;break
    }
    a=b;low=high
 }
 if(!made){untouched++;assert.equal(hit[h+7],0)}
}
assert(mark>900&&position<.00012&&velocity<.0001&&clock<.00002)
let timeError=0,speedError=0,low=3,high=0,change=0
const twist=read('Twist','FirstRise')
for(let i=0;i<384;i++){
 const t=2*PI*(i+.5)/384,v=[0,0,0]
 let at=0,weight=0
 for(const [[x,,z],vel,time] of contact){
    const r=hypot(x,z)
    const w=exp(22*((cos(t)*x+sin(t)*z)/max(.1,r)-1))*(.13+smooth((r-2)/5))
    for(let d=0;d<3;d++)v[d]+=w*vel[d]
    at+=w*time;weight+=w
 }
 assert(weight>.00001)
 const o=i*4
 timeError=max(timeError,abs(arrivals[o+3]-at/weight))
 for(let j=0;j<3;j++)speedError=max(speedError,abs(arrivals[o+j]-v[j]/weight))
 low=min(low,arrivals[o+3]);high=max(high,arrivals[o+3])
 change=max(change,abs(twist[o+3]-arrivals[o+3]))
}
assert(timeError<.00002&&speedError<.0004&&change>.005)
const reference=read('First','Flights')
const F=49152
function evaluate(name){
 const f=read(name,'Flights'),m=read(name,'FirstRise')
 const ranks=new Uint16Array(F),dates=new Float64Array(384),debit=new Uint32Array(313)
 const grid=read(name,'LandingGrid',Uint32Array)
 const control=shot(name,'Flights').live
 const tick=t=>min(312,ceil(fround(24*fround(t))))
 let mismatch=0,skew=0,back=0,changed=0,apex=0,delta=0,bracket=0
 for(let i=0;i<2*F;i++){
    const j=12*i
    debit[tick(f[j+3]+f[j+7])]+=256*f[j+9]
    if(i>=F)continue
    assert.equal(f[j+3],f[j+8])
    const rank=floor(F*smooth((f[j+3]-1)/1.28))
    ranks[rank]++
    dates[i%384]+=f[j+3]/128
    if(i>=384)assert(f[j+3]>f[j-384*12+3])
    if(f[j+3]!==reference[j+3])changed++
    if(name==='Main')for(const d of [0,2,4,5,6,9,10])if(f[j+d]!==reference[j+d])mismatch++
    apex=max(apex,f[j+1]+f[j+5]**2/19.62)
 }
 for(const n of ranks)assert.equal(n,1)
 for(let i=0;i<192;i++){
    const ahead=m[4*(i+192)+3]-m[4*i+3]
    const A=.95*control.sheet_lead*tanh(ahead/.296)
    const gap=dates[i+192]-dates[i],expected=1.28*(9/35)*A
    delta=max(delta,abs(gap-expected));skew=max(skew,abs(gap))
    if(gap*ahead<0&&abs(gap)>.006)back++
    // The exact integer assignment may round either way at a GPU
    // half tie. Test the discrepancy bound without sharing its inverse.
    const events=Array.from({length:256},(_,j)=>{
       const k=384*floor(j/2)+i+192*(j%2)
       return [f[12*k+3],j%2===0?1:0]
    }).sort((a,b)=>a[0]-b[0])
    let a=0
    events.forEach(([,inc],r)=>{
       a+=inc
       const u=(r+1)/256
       bracket=max(bracket,abs(a-128*(u+A*u*(1-u))))
    })
 }
 let total=0,out=0
 for(let j=0;j<313;j++){
    let mass=grid[961536+j]
    out+=mass
    for(let i=0;i<3072;i++)mass+=grid[3072*j+i]
    assert.equal(mass,debit[j])
    total+=mass
 }
 assert(total===100663296&&skew>.09&&back===0&&mismatch===0&&delta<.009&&bracket<.50015)
 return {name,total,out,apex,changed,mismatch,skew,delta,bracket,back}
}
report({mark,clipped,untouched,position,velocity,clock,timeError,speedError,low,high,change,
 release:['Main','Partial'].map(evaluate)})

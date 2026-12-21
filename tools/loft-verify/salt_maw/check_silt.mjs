import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('siltproof')
for(const f of ['FilmState','Touch']){
  same('Partial','Return',f)
  assert(read('Throw',f).every(x=>x===0))
}
assert(read('Early','FilmState').every(x=>x===0))
const legacy=read('Trace','ContactLog',Uint8Array)
const scrub=read('Partial','Touch',Uint8Array)
const clean=read('Clean','FilmState')
const {abs,exp,max,min,floor}=Math
const nearest=[],arrival=[]
let error=0,edge=0,difference=0,untouched=0
function advance(w,d,rate,seconds,dry){
  // Integrate the continuous source plus the decaying homogeneous
  // solution. This form uses the integral of the two exponentials.
  const r=1/dry,a=r+rate,b=rate+r/3
  const A=exp(-a*seconds),B=exp(-b*seconds)
  const wet=w*A+rate*(-Math.expm1(-a*seconds))/a
  const flow=(B-A)/(a-b)
  const loose=d*B+r*(w*flow+rate/a*((1-B)/b-flow))
  return [wet,loose]
}
const frames=['Partial','Raised','Last','Swift','Slow','Trace'].map(label=>{
 const {t,live:{dry_s,crust}}=shot(label,'FilmState'),active=read(label,'FilmState')
 assert(active.every(Number.isFinite))
 let wet=0,dry=0,maximum=0,features=0
 for(let i=0;i<150721;i++){
   const k=i*4,j=i*16
   let a=0,b=0,v=0,load=0
   if(dry_s>0){
      for(let l=0;l<16&&l<(t-7)*4;l++){
        v=scrub[j+l]/255
        ;[a,b]=advance(a,b,v*12,min(.25,t-7-l/4),dry_s)
      }
      if(t>11){
        v=0
        ;[a,b]=advance(a,b,0,t-11,dry_s)
      }
      load=(a+b)*crust
   }else{
      const q=(t-7)*4,p=floor(q)
      load=crust*((1+p-q)*legacy[j+p]+(q-p)*legacy[j+p+1])/255
   }
   error=max(error,abs(a-active[k+1]),abs(b-active[k+2]),abs(v-active[k+3]),abs(load-active[k]))
   edge=max(edge,-active[k+1],-active[k+2],active[k+1]+active[k+2]-1)
   if(label==='Raised'){
     difference=max(difference,abs(clean[k]),abs(clean[k+1]-active[k+1]),abs(clean[k+2]-active[k+2]))
     if(!scrub.subarray(j,j+16).some(Boolean)){
       assert.equal(load,0)
       if(legacy.subarray(j,j+16).some(Boolean))untouched++
     }
     if(i<139057&&a+b>.6)arrival.push([i%241,floor(i/241),a,b])
   }
   wet+=active[k+1];dry+=active[k+2]
   maximum=max(maximum,active[k]);features+=Number(active[k]>.02)
 }
 return {label,t,wet,dry,features,maximum}
})
arrival.sort((a,b)=>b[2]-a[2])
for(const r of arrival){
 if(nearest.every(q=>Math.hypot(q[0]-r[0],q[1]-r[1])>6))nearest.push(r)
 if(nearest.length>=18)break
}
const ratio=frames[2].wet/frames[1].wet
report({error,edge,difference,untouched,ratio,frames,nearest})
assert(edge<.000003&&error<.00001&&difference<.00001)
assert(untouched>0&&frames[1].wet>0&&abs(ratio-exp(-2))<.000002)
assert(frames[2].dry>frames[2].wet&&frames[3].wet<frames[1].wet&&frames[4].wet>frames[1].wet)

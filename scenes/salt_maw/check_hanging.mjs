// Verify the moving shelf independently of the lighting and the lens.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,same,report}=tables('tiedproof')
const {min,max,sin,cos,floor,abs,hypot,sqrt,exp}=Math
const limit=x=>max(0,min(1,x))
const smooth=(a,b,x)=>{const u=limit((x-a)/(b-a));return u*u*(3-2*u)}
const minus=(a,b)=>a.map((v,k)=>v-b[k])
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const cross=([a,b,c],[x,y,z])=>[b*z-c*y,c*x-a*z,a*y-b*x]
const sample=(u,i)=>[u[i],u[i+1],u[i+2]]
function valve({action,jaw,roll},t){
   const bow=smooth(1.42,3.58,t),check=smooth(3.42,4.7,t),fill=smooth(1.32,3.66,t)
   if(action>2.5){
      const close=smooth(4.56,6.66,t)
      return [roll+.24*bow-.66*close,(1-close)*(.14+(jaw-.14)*(fill-.38*check))+.102*close]
   }
   const strike=smooth(4.8,7.84,t),end=smooth(9.1,12.6,t)
   const want=fill-.38*check+.55*smooth(5.7,7.44,t)
   const bite=smooth(7.95,9.92,t)-.42*smooth(10,12.3,t)
   return [roll+.24*bow-.49*strike+.14*end,.14+(jaw-.14)*want-.78*bite]
}
// Expand the four Hermite polynomials at the two arrival times.
function drive(spring,t,hz,x,inertia){
   if(x<=0||x>=1)return [0,0,0]
   function state(delay){
      const tick=312*limit((t-delay)*24/312)
      const i=min(311,floor(tick)),q=tick-i
      const a=1-3*q*q+2*q**3,b=q-2*q*q+q**3,c=3*q*q-2*q**3,d=q**3-q*q
      return [0,1,2].map(k=>{
         const j=8*i+k
         return a*spring[j]+b*spring[j+4]/24+c*spring[j+8]+d*spring[j+12]/24
      })
   }
   const left=state(x/(4*hz)),right=state((1-x)/(4*hz))
   return left.map((v,k)=>inertia*16*(x-x*x)**2*((1-x)*v+x*right[k]))
}
function weight(l,a,s,d,roll,open){
   const q=a-roll,top=max(.44,d+s),extent=l.reach*(1+l.bias)
   const depth=top-1.2-extent*(1-1.81*(1-cos(q)))+l.brim_m+l.brow_slope_m*sin(q)
   const low=min(1.32,.42*top),high=.56*top,r=min(.28,.08*top)
   const curved=(x,y)=>max(0,r-abs(x-y))**2/(4*r)
   const b=max(depth,low)+curved(depth,low)
   const line=d-min(b,high)+curved(b,high)
   const p=cos(q-.097),fall=smooth(.54,.83,p)*((1+p)/2)**1.49*smooth(.2,1.32,d)
   const shelf=exp(-.87*(line+.42)**2),crest=exp(-3.96*line*line)
   const attachment=1-smooth(.25,.61,Math.acos(cos(q-.097)))
   return l.brow_flex*open*limit(l.visor)*attachment*fall*(.6*shelf+.4*crest)
}
// The normal moves quadratically as a function of the weight. A
// comparison of the final triangles alone misses a folded middle.
function faces(a,b){
   let least=1,turn=1,minimum=Infinity,tried=0,where
   const point=(d,i)=>sample(d,8*i)
   const changed=i=>b[8*i]!==a[8*i]||b[8*i+1]!==a[8*i+1]||b[8*i+2]!==a[8*i+2]
   function face(i,j,k){
      if(!changed(i)&&!changed(j)&&!changed(k))return
      const x=point(a,i),y=point(b,i)
      const A=minus(point(a,j),x),B=minus(point(a,k),x)
      const C=minus(point(b,j),y),D=minus(point(b,k),y)
      const n=cross(A,B),m=cross(C,D)
      const denom=dot(n,n)
      assert(denom>0)
      const c=dot(n,cross(minus(C,A),minus(D,B)))/denom
      const l=dot(n,m)/denom-1-c
      const u=c>0?limit(-l/(2*c)):Number(l+c<0)
      const v=1+u*(l+u*c)
      if(v<least){least=v;where=[i%241,floor(i/241),u]}
      minimum=min(minimum,hypot(...m)*.5)
      turn=min(turn,dot(n,m)/(hypot(...n)*hypot(...m)))
      tried++
   }
   for(let i=416*241;i<576*241;i++){
      if(i%241===240)continue
      face(i,i+1,i+241);face(i+242,i+241,i+1)
   }
   return {least,where,minimum,turn,tried}
}
function score(still,moving,track){
   const {live:l,t}=shot(moving,'Shell')
   const a=read(still,'Shell'),b=read(moving,'Shell')
   const lag=read(track,'SpringLag')
   const [roll,gape]=valve(l,t),open=smooth(.16,.81,gape)
   assert.equal(lag.length,313*3*8)
   assert(a.every(Number.isFinite)&&b.every(Number.isFinite))
   assert(a.subarray(0,417*241*8).every((v,i)=>v===b[i]),'The bridge pulled the rim')
   let peak=0,shifted=0,inward=0,checked=0,error=0,limitError=0,hinge=1
   const point=(d,i)=>sample(d,8*i)
   for(let i=417*241;i<139057;i++){
      const s=b[8*i+5],angle=b[8*i+4],d=b[8*i+6]
      for(let j=4;j<8;j++)assert.equal(a[8*i+j],b[8*i+j])
      const delta=minus(point(b,i),point(a,i))
      const gap=hypot(...delta)
      const w=weight(l,angle,s,d,roll,open)
      limitError=max(limitError,gap-.58*w)
      peak=max(peak,gap)
      if(gap<.00002)continue
      shifted++
      const x=.5+.5*sin(angle-roll-.097)/sin(.925)
      const impulse=drive(lag,t,l.spring_hz,x,l.inertia)
      // The loaded and unloaded positions differ only along a radius.
      // At very short displacement the last bits of these two world
      // positions are a poor way of estimating a unit direction.
      if(gap>.04){
         const projection=dot(delta,impulse)/gap
         const expected=w*projection/sqrt(1+(projection/.58)**2)
         error=max(error,abs(gap-expected))
         checked++
         if(projection<0)inward++
      }
      hinge=min(hinge,x,1-x)
   }
   return {moving,t,roll,gape,peak,shifted,checked,inward,error,limitError,hinge,...faces(a,b)}
}
const measures=[
   score('Bridge','Lift','Bridge'),score('Early','Early lift','Bridge'),
   score('Late','Late lift','Bridge'),score('Diving','Diving lift','Diving')
]
const stamp=Object.fromEntries(['Bridge','Lift','Eye','Release','Reach'].map(label=>{
   const f=read(label,'FlightStamp')
   assert.equal(f.length,128)
   return [label,[f[36],...f.slice(124)]]
}))
report({measures,stamp})
same('Bridge','Lift','SpringLag')
same('Bridge','Release','Shell')
same('Lift','Eye','Shell')
same('Lift','Again','Shell')
same('Shut','Shut lift','Shell')
// Bridge reads Shell then SpringLag before recording this stamp.
// Lift reads it first. Only Lift sees that its inputs changed.
assert.deepEqual(Object.values(stamp).map(r=>r[0]),[0,1,0,1,1])
for(const [i,value] of [.680,.656,.666,.948].entries())assert(abs(value-measures[i].least)<.015)
assert(measures.reduce((n,m)=>n+m.checked,0)>100)
for(const m of measures){
   assert(m.peak<=.5801&&m.limitError<.00005&&m.error<.0002&&m.inward===0)
   assert(m.minimum>0&&m.turn>0&&m.least>0)
}
if(process.argv.includes('sweep')){
   const rows=[]
   for(let first=0;first<48;first+=12){
      const run=tables('mooringproof'+first)
      for(let i=first;i<first+12;i++){
         const base=run.read('Held '+i,'Shell')
         const load=run.read('Tied '+i,'Shell')
         const {t,live}=run.shot('Tied '+i,'Shell')
         const result=faces(base,load)
         rows.push({t,action:live.action,...result})
      }
      run.report({rows:rows.slice(-12)})
   }
   const worst=rows.toSorted((a,b)=>a.least-b.least).slice(0,5)
   report({measures,stamp,worst,rows})
   assert(rows.every(a=>a.least>0&&a.turn>0&&a.minimum>0))
}

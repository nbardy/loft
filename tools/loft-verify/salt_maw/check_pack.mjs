import {tables} from './tables.mjs'
import {crownSamples} from './geometry.mjs'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
const {read,shot,report}=tables('packproof')
const {min,max,PI,floor,sin,hypot,abs}=Math
const labels=JSON.parse(readFileSync(resolve(process.env.OUT||'out/sandworm_atlas','packproof.json'))).filter(a=>a.dump==='BurrowSpine').map(a=>a.label)
const ramp=(u,v,q)=>{const x=min(1,max(0,(q-u)/(v-u)));return x*x*(3-2*x)}
function inspect(label){
 const a=read(label,'Shell'),b=read(label+' free','Shell'),axis=read(label,'BurrowSpine')
 const {live:l,t}=shot(label,'Shell')
 const roll=l.roll+.24*ramp(1.42,3.58,t)-.49*ramp(4.8,7.84,t)
 const station=axis[100794*12],j=min(320,max(0,Math.round(4*station)))
 // A buried jaw can be curved before emergence. Compare orthogonal
 // projection on the outermost positive tangent available at its base.
 const dir=axis.slice(12*j+4,12*j+7)
 const part=(r,i)=>r.slice(i*8,i*8+3)
 const diff=(p,q)=>hypot(...p.map((x,j)=>x-q[j]))
 const dot=(p,q)=>p.reduce((u,x,j)=>u+x*q[j],0)
 function reach(d){
   const peak=[-Infinity,-Infinity,-Infinity]
   let front=-Infinity
   for(let x=0;x<240;x++){
      const i=408*241+x
      const theta=d[8*i+4]-roll
      const id=(Math.round(theta*3/(2*PI))+6)%3
      const along=dot(dir,part(d,i))
      front=max(front,along)
      peak[id]=max(peak[id],along)
   }
   return {spread:max(...peak)-min(...peak),peak,front}
 }
 assert(a.every(Number.isFinite))
 let fixed=0,seam=0,shift=0,chart=0,reachAtTip=0,behind=0
 for(let k=0;k<150721*8;k+=8){
    const e=hypot(a[k]-b[k],a[k+1]-b[k+1],a[k+2]-b[k+2])
    if(k<139057*8){
       if(a[k+5]<=-3)fixed=max(fixed,e)
       if(a[k+5]<=-9)behind=max(behind,e)
       if(k%(241*8)===0)seam=max(seam,diff(part(a,k/8),part(a,k/8+240)))
       if(floor(k/1928)===408)reachAtTip=max(reachAtTip,e)
    }
    for(let t=3;t<8;t++)chart=max(chart,abs(b[k+t]-a[k+t]))
    shift=max(shift,e)
 }
 let err=0,exposed=0,high=0
 for(const {v,ix,iy,tooth,h,margin,dist} of crownSamples(a)){
    const row=floor(tooth/48),slot=tooth%48
    const x=l.tooth_cycle+.618033989*slot+.311*sin(slot*.734)+row/3
    const age=x-floor(x)
    const growth=ramp(.041,.35,age)*(1-ramp(.71,.987,age))
    const end=ramp(0,.17,min(ix,8-ix)/8)*ramp(0,.32,iy/8)*(1-ramp(.89,1,iy/8))
    const head=(.058+.111*iy/8)*(1-.08*row)*(1+.096*sin(7.23*tooth+.41))*l.teeth
    const lift=(head+.054)*end*(1-l.renewal+l.renewal*growth)-.054
    err=max(err,abs(dist-abs(lift)))
    if(margin&&h>0)exposed++
    high=max(high,dist)
 }
 const old=reach(b),now=reach(a)
 return {label,old:old.spread,span:now.spread,change:old.front-now.front,seam,fixed,behind,chart,err,shift,reachAtTip,exposed,high}
}
function contact(){
 const bank=tables('packbankproof')
 const [base,fold]=[0,1].map(k=>bank.read('Free '+k,'Shell'))
 let fixed=0,residual=0,lateral=0,stress=0
 for(let k=0;k<139057*8;k+=8)if(base[k+5]<=-3){
    for(let i=0;i<3;i++)fixed=max(fixed,abs(base[k+i]-fold[k+i]))
 }
 for(const n of [0,1]){
    const key='Taut '+n
    const tension=bank.read(key,'Tension'),lift=bank.read(key,'Shell'),free=n===1?fold:base
    const u=Math.fround(bank.shot(key,'Shell').t)*24-156
    const tick=floor(u),y=u-tick
    // The pressure field is measured after the aerial sand lands.
    // Test its response independently of the local bulge at contact.
    for(let k=0;k<150721*8;k+=8){
       const angle=free[k+4]/(PI*2)
       const f=240*(angle-floor(angle)),i=floor(f),x=f-i
       const at=j=>(1-x)*tension[240*j+i]+x*tension[240*j+(i+1)%240]
       const a=at(tick-1),b=at(tick),c=at(tick+1),d=at(tick+2)
       const shift=b+(c-b)*ramp(0,1,y)+.5*y*(1-y)*((1-y)*(c-a)+y*(d-b))
       const expected=shift*ramp(-7,.24,free[k+5])
       residual=max(residual,abs(lift[k+1]-free[k+1]-expected))
       lateral=max(lateral,abs(lift[k]-free[k]),abs(lift[k+2]-free[k+2]))
       stress=max(stress,abs(expected))
    }
 }
 const result={fixed,residual,lateral,stress}
 bank.report(result)
 assert(fixed===0&&lateral===0&&stress>.05&&residual<.00002)
}
const results=labels.map(inspect)
report(results)
contact()
assert(results[0].old>10&&results[0].span<3)
for(const r of results){
 assert(r.behind===0&&r.chart===0&&r.seam<.001,r.label+' chart')
 if(r.label==='Feed')assert(r.fixed>0&&r.fixed<.01)
 else assert(r.fixed===0)
 assert(r.err<.01&&r.exposed===0,r.label+' crown')
}

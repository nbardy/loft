import {tables} from './tables.mjs'
import {crownSamples} from './geometry.mjs'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {read,shot,report}=tables('paddleproof')
const {abs,min,max,hypot,PI,sin,floor}=Math
const step=2*PI/240
const stride=241*8
const labels=JSON.parse(readFileSync(resolve(process.env.OUT||'out/sandworm_atlas','paddleproof.json'))).map(x=>x.label)
const neutral=read('Paddle 3','Shell')
function ramp(lo,hi,x){
 const t=min(1,max(0,(x-lo)/(hi-lo)))
 return t*t*(3-2*t)
}
function study(label){
 const a=read(label,'Shell')
 const {live:l,t}=shot(label,'Shell')
 const roll=l.roll+.24*ramp(1.42,3.58,t)-.49*ramp(4.8,7.84,t)
 const dist=(i,j)=>hypot(a[i]-a[j],a[i+1]-a[j+1],a[i+2]-a[j+2])
 let seam=0,station=Infinity,thickness=Infinity,fixed=0
 assert(a.every(Number.isFinite))
 for(let i=0;i<577;i++){
   seam=max(seam,dist(i*stride,i*stride+240*8))
   for(let j=0;j<240;j++){
      const k=i*stride+j*8
      if(i<400||i>=416&&i<576)station=min(station,(a[k+5+stride]-a[k+5])*(i<400?1:-1))
      if(i===400)thickness=min(thickness,dist(k,k+16*stride))
      if(i<300&&label.startsWith('Paddle'))fixed=max(fixed,...[0,1,2].map(n=>abs(a[k+n]-neutral[k+n])))
   }
 }
 const seat=[[],[],[]]
 for(let i=0;i<240;i++){
    const offset=408*stride+8*i
    const angle=(a[offset+4]-roll)*3/(2*PI)
    const id=(Math.round(angle)+6)%3
    seat[id].push({h:a[offset+5],u:angle-Math.round(angle)})
 }
 // Intersect the linearly interpolated contour, including incomplete
 // angular cells at each end of a high tongue.
 const widths=seat.map(points=>{
    const s=points.sort((a,b)=>a.u-b.u).map(p=>p.h)
    const level=.8*max(...s)+.2*min(...s)
    let sum=0
    for(let j=1;j<s.length;j++){
      const low=min(s[j-1],s[j]),high=max(s[j-1],s[j])
      if(low>=level)sum++
      else if(high>level)sum+=(high-level)/(high-low)
    }
    return sum*step
 })
 let lifted=0,exposed=0,limit=0
 for(const {ix,iy,tooth,h,dist,margin} of crownSamples(a)){
   const row=floor(tooth/48),slot=tooth%48
   const x=l.tooth_cycle+.618033989*slot+.311*sin(slot*.734)+row/3,age=x-floor(x)
   const grown=ramp(.041,.35,age)*(1-ramp(.71,.987,age))
   const amount=ramp(0,.17,min(ix,8-ix)/8)*ramp(0,.32,iy/8)*(1-ramp(.89,1,iy/8))
   const head=(.058+.111*iy/8)*(1-.08*row)*(1+.096*sin(7.23*tooth+.41))*l.teeth
   const ideal=(head+.054)*amount*(1-l.renewal+l.renewal*grown)-.054
   lifted=max(lifted,abs(dist-abs(ideal)))
   limit=max(limit,dist)
   if(margin&&h>0)exposed++
 }
 return {label,widths,total:widths.reduce((a,b)=>a+b,0),seam,station,thickness,fixed,lifted,limit,exposed}
}
const results=labels.map(study)
report(results)
assert(results[6].total>results[3].total*1.25)
assert(results[0].total<results[3].total*.8)
for(const [i,y] of [1.462,1.700,1.957,2.260,2.743,3.113,3.391].entries()){
  assert(abs(results[i].total-y)<.05)
  if(i)assert(results[i].widths.every((w,j)=>w>results[i-1].widths[j]))
}
for(const row of results){
  assert(row.seam<.001&&row.station>0&&row.fixed===0,row.label+' chart')
  assert(row.thickness>.296,row.label+' lip')
  assert(row.lifted<.01&&row.limit<.131&&row.exposed===0,row.label+' enamel')
}

import assert from 'node:assert/strict'
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import {measure} from './geometry.mjs'
// A dive must hit the same second hole at every height, account for
// both showers and end without leaving an open ring above the bed.
const home=resolve(process.env.OUT||'out/sandworm_atlas','diveproof')
const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const bytes=i=>readFileSync(resolve(home,jobs[i].args.out.replace('.webp','.bin')))
function read(i,type=Float32Array){
 const b=bytes(i)
 const a=new type(b.buffer.slice(b.byteOffset,b.byteOffset+b.length))
 assert(a.every(Number.isFinite))
 return a
}
const s=(a,b,t)=>{const x=Math.max(0,Math.min(1,(t-a)/(b-a)));return x*x*(3-2*x)}
const baseSpine=read(28),flight=bytes(29)
assert(bytes(2).equals(bytes(30)),'Ledger changed on camera move or rebuild')
const report=[]
for(let run=0;run<4;run++){
 const index=7*run
 const arch=jobs[index].args.live.arch
 const spine=read(index)
 const R=15.75/Math.cos(arch),Q=R*(Math.PI+2*arch),top=R*(1+Math.sin(arch))*Math.cos(.051)
 const at=(q,j)=>{
  const n=Math.floor(q*4),d=q*4-n
  const offset=(321*(1+j)+n)*12
  return [0,1,2].map(k=>spine[offset+k]*(1-d)+spine[offset+12+k]*d)
 }
 let error=0,match=0,step=0,peakCurve=0
 for(let j=0;j<=312;j++){
  const t=j/24
  for(let i=0;i<=320;i++){
   const offset=(321*(j+1)+i)*12
   if(t<4.56)for(let k=0;k<12;k++)match=Math.max(match,Math.abs(spine[offset+k]-baseSpine[offset+k]))
   if(i)step=Math.max(step,Math.abs(.25-Math.hypot(...[0,1,2].map(k=>spine[offset+k]-spine[offset+k-12]))))
   peakCurve=Math.max(peakCurve,Math.hypot(spine[offset+7],spine[offset+11]))
  }
  if(t<6.56)continue
  const level=-(top+14.4)*s(8.02,12.53,t)
  const [x,y,z]=at(Q,j),crest=at(Q/2,j)
  error=Math.max(error,Math.hypot(x+31.5,y-level,z-1.1),Math.hypot(crest[0]+15.75,crest[1]-top-level,crest[2]-1.1-top*Math.tan(.051)))
 }
 const f=read(index+1),land=read(index+2,Uint32Array),ground=read(index+3)
 assert.equal(f.length,147456*12)
 assert.equal(land.length,961849)
 assert.equal(ground.length,961536*2)
 assert(flight.subarray(0,98304*48).equals(bytes(index+1).subarray(0,98304*48)),'Changed the initial shower')
 const quantum=1360/100663296
 assert.equal(land.reduce((a,b)=>a+b),150994944)
 const leave=new Float64Array(313),inAir=new Float64Array(313)
 let impulse=0,last=0,worst=0,high=0
 for(let i=0;i<f.length;i+=12){
   const time=f[i+3],age=f[i+7],depart=f[i+8],weight=f[i+9],arrival=time+age
   assert(arrival<13&&age>0)
   leave[Math.ceil(24*depart)]+=weight*256
   inAir[Math.ceil(24*time)]+=weight*256
   inAir[Math.ceil(24*arrival)]-=weight*256
   if(i<98304*12)continue
   assert(weight===4&&f[i+10]===3&&depart>=6.72&&time<=8.08&&time===depart)
   impulse+=weight*256
   high=Math.max(high,f[i+1]+f[i+5]**2/(2*9.81))
   last=Math.max(last,arrival);worst=Math.max(worst,Math.abs(f[i+11]))
 }
 let returned=0,lost=0,massError=0,particles=0,streamError=0,total=0
 const frames=[]
 for(let j=0;j<=312;j++){
  let sum=0
  for(let i=3072*j;i<3072*(j+1);i++){
   returned+=land[i]
   sum+=ground[2*i]*2.25
  }
  const t=j/24
  lost+=land[961536+j]
  particles+=leave[j]
  total+=inAir[j]
  const expelled=1360*s(1,2.28,t)+680*s(6.72,8.08,t)
  const offset=960*(s(.05,1.4,t)-s(8.02,12.53,t))
  const measured=offset-expelled+returned*quantum
  massError=Math.max(massError,Math.abs(sum-measured))
  streamError=Math.max(streamError,Math.abs(particles*quantum-expelled))
  frames.push({t,sum,offset,expelled,air:total*quantum,lost:lost*quantum})
 }
 const shells=[4,5,6].map(k=>{
  const a=read(index+k)
  const m=measure(a.buffer,jobs[index+k].args)
  let highest=-Infinity,tail=-Infinity
  for(let i=0;i<150721;i++){highest=Math.max(highest,a[i*8+1]);if(i<241)tail=Math.max(tail,a[i*8+1])}
  return {t:m.t,low:m.low,highest,tail,seam:m.seam}
 })
 const score={arch,Q,top,error,match,step,peakCurve,high,last,worst,massError,streamError,net:frames.at(-1).sum,lost:lost*quantum,shells}
 console.log(JSON.stringify(score))
 report.push({...score,frames})
 assert(error<.002&&match<.0001&&step<.0001,'Spine missed the surveyed crossing')
 assert(total===0&&impulse===50331648&&worst<.01,'Incomplete second delivery')
 assert(massError<.002&&streamError<.015&&Math.abs(score.net+score.lost)<.002,'The surface did not close')
 assert(shells[0].low>0&&shells[1].low<0&&shells[2].highest< -2,'Unexpected breach timing or incomplete submersion')
}
writeFileSync(resolve(home,'dive.json'),JSON.stringify(report,null,2))

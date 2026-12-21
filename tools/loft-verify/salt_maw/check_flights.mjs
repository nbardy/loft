// Compare three independent instruments: the trajectory table, integer
// arrivals and the finite-volume history. All data come from the GPU.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const p=resolve(process.env.OUT||'out/sandworm_atlas','delivery')
const jobs=JSON.parse(readFileSync(resolve(p,'manifest.json')))
const read=i=>readFileSync(resolve(p,jobs[i].args.out.replace('.webp','.bin')))
const array=(i,Type=Float32Array)=>{
 const b=read(i)
 const data=new Type(b.buffer,b.byteOffset,b.length/4)
 assert(data.every(Number.isFinite))
 return data
}
const ease=(a,b,t)=>{const u=Math.max(0,Math.min(1,(t-a)/(b-a)));return u*u*(3-2*u)}
for(const [a,b] of [[0,1],[0,3],[4,13],[5,14]])assert(read(a).equals(read(b)),'Changed on seek or rebake, run '+a)
for(const i of [2,7])assert(!read(0).equals(read(i)),'Failed to invalidate launch key')
let peak=0
const spine=array(6),tick=Math.round(jobs[6].args.t*24)
assert([314*321*12,314*322*12].includes(spine.length))
for(let i=0;i<321*12;i++)peak=Math.max(peak,Math.abs(spine[i]-spine[321*12*(1+tick)+i]))
assert(peak<.001,'Timeline and active pose disagree')
const results=[]
for(const [a,b,c] of [[0,4,5],[7,8,9],[10,11,12]]){
 const all=array(a),u=array(b,Uint32Array),bed=array(c)
 const f=all.subarray(0,98304*12)
 assert(all.subarray(98304*12).every(v=>v===0),'Dive history leaked into the feeding take')
 assert.equal(f.length,98304*12);assert.equal(u.length,961849);assert.equal(bed.length,961536*2)
 const unit=1360/(49152*8),q=unit/256
 const buckets=()=>Array(313).fill(0)
 const depart=buckets(),release=buckets(),hits=buckets(),small=buckets()
 let worstHit=0,carried=0,stillBuried=0,apex=0,lastHit=0,latest=0,total=0
 for(let i=0;i<f.length;i+=12){
   const start=f[i+3],age=f[i+7],take=f[i+8],mass=f[i+9],kind=f[i+10]
   assert(mass===7||mass===1)
   assert(age>0&&start>=take&&take>=1&&take<=2.28&&start+age<=13)
   const hit=start+age
   lastHit=Math.max(hit,lastHit)
   latest=Math.max(latest,start)
   worstHit=Math.max(worstHit,Math.abs(f[i+11]))
   carried+=Number(kind===1);stillBuried+=Number(kind===2)
   apex=Math.max(apex,f[i+1]+Math.max(f[i+5],0)**2/19.62)
   const bucket=t=>Math.ceil(Math.fround(24*Math.fround(t)))
   depart[bucket(take)]+=mass;release[bucket(start)]+=mass
   hits[bucket(hit)]+=mass
   if(kind===1)small[bucket(start)]+=mass
   total+=mass*256
 }
 assert.equal(total,100663296)
 let thrown=0,lofted=0,returned=0,held=0,inside=0,escaped=0,received=0
 let worst=0,stepError=0,maxOff=0,netError=0,inFlight=0,peakHeld=0,deepest=0
 const rows=[]
 for(let j=0;j<=312;j++){
   const t=j/24
   thrown+=depart[j];lofted+=release[j];returned+=hits[j];held+=small[j]
   let measured=0,exchange=0,imbalance=0
   for(let k=3072*j;k<3072*(j+1);k++){
      measured+=2.25*bed[2*k];inside+=u[k]
      const slide=bed[2*k+1];exchange+=.5*Math.abs(slide);imbalance+=slide
      deepest=Math.min(deepest,bed[2*k])
   }
   escaped+=u[961536+j]
   const expel=1360*ease(1,2.28,t)
   const expected=960*ease(.05,1.4,t)-expel-780*ease(7.03,9.71,t)+q*inside
   worst=Math.max(worst,Math.abs(measured-expected))
   stepError=Math.max(stepError,Math.abs(thrown*unit-expel))
   netError=Math.max(netError,Math.abs(imbalance))
   maxOff=Math.max(maxOff,Math.abs(inside+escaped-256*returned))
   inFlight=Math.max(inFlight,unit*(lofted-returned))
   peakHeld=Math.max(peakHeld,unit*(thrown-lofted))
   rows.push({t,measured,expected,bound:unit*(thrown-lofted),air:unit*(lofted-returned),fromSkin:unit*held,inside:q*inside,exported:q*escaped,exchange})
 }
 const summary={label:jobs[a].label,total:inside+escaped,stepError,worst,worstHit,netError,maxOff,carried,stillBuried,apex,lastHit,latest,inFlight,peakHeld,deepest,exported:q*escaped,final:rows.at(-1).measured}
 console.log(summary)
 assert.equal(inside+escaped,100663296)
 assert(worst<.1&&netError<.01&&stepError<.02&&worstHit<.003,'Flight or conservation bound missed')
 assert(maxOff<=7*256,'Impact time bins disagree')
 assert(a===7?carried===0:carried>46000,'Wrong material source')
 results.push({summary,rows})
}
assert(results[2].summary.exported>results[0].summary.exported)
console.log({peak})
writeFileSync(resolve(p,'mass.json'),JSON.stringify({peak,results}))

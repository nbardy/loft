// Reconstruct positions independently of the particle draw. Reintegrate
// the filtered optical shares at all resolutions and the full bed ledger.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas','fanproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const data=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.png','.bin')))
const array=(i,T=Float32Array)=>{
 const src=data(i)
 return new T(src.buffer,src.byteOffset,src.length/4)
}
const summary={}
const rise=(a,b,t)=>{const x=Math.max(0,Math.min(1,(t-a)/(b-a)));return x*x*(3-2*x)}
const add=a=>a.reduce((s,x)=>s+x,0)
const F=49152
const m=1360/(8*F)
const f=array(1),old=array(0),loose=array(20),low=array(21),grid=array(2,Uint32Array),bed=array(3)
for(const i of [8,12,16,22])assert(data(1).equals(data(i)),'Unstable flight history '+i)
for(const [i,j] of [[2,23],[4,24],[5,13],[5,17]])assert(data(i).equals(data(j)),'Unstable deposit '+i)
assert.equal(f.length,12*3*F)
assert.equal(add(grid),100663296)
const rank=new Uint8Array(F)
let high=0,last=0,miss=0,changedTear=0,changedLift=0
const take=Array(313).fill(0),received=Array(313).fill(0)
const dotTime=t=>Math.ceil(Math.fround(24*Math.fround(t)))
for(let i=0;i<2*F;i++){
 const k=12*i,depart=f[k+8],units=f[k+9]
 take[dotTime(depart)]+=units
 received[dotTime(Math.fround(f[k+3]+f[k+7]))]+=256*units
 if(i>=F)continue
 assert(f[k+10]===4&&f[k+8]===f[k+3]&&f[k+9]===7)
 const n=Math.floor(F*rise(1,2.28,depart))
 rank[n]++
 miss=Math.max(miss,Math.abs(f[k+11]))
 const apex=f[k+1]+f[k+5]**2/19.62
 high=Math.max(high,apex);last=Math.max(last,depart+f[k+7])
 if(f[k+4]!==loose[k+4])changedTear++
 if(f[k+5]!==low[k+5])changedLift++
 assert(f[k+5]===loose[k+5]&&f[k+4]===low[k+4],'Crossed vertical and transverse control')
 const radial=(f[k+4]-loose[k+4])*f[k]+(f[k+6]-loose[k+6])*f[k+2]
 assert(Math.abs(radial)<.0001,"A seam changed the radial launch")
}
assert(rank.every(x=>x===1),'Quantile repeated')
assert(changedTear>.99*F&&changedLift===F)
function adjacent(group){
 const bins=Array.from({length:32},()=>[])
 for(let i=0;i<F;i++){
    const k=12*i
    bins[Math.floor(32*rise(1,2.28,group[k+8]))].push([Math.atan2(group[k+2],group[k]),k])
 }
 const speed=[]
 for(const bin of bins){
   bin.sort((a,b)=>a[0]-b[0])
   for(let i=1;i<bin.length;i++){
      const a=bin[i][1],b=bin[i-1][1]
      speed.push(Math.hypot(...[4,5,6].map(k=>group[a+k]-group[b+k])))
   }
 }
 return speed.sort((a,b)=>a-b)[Math.floor(speed.length/2)]
}
const smooth=adjacent(f),apart=adjacent(old)
summary.launch={smooth,apart,high,last,miss,changedTear,changedLift}
let inside=0,outside=0,arrivals=0,off=0,departures=0,stepError=0,change=0
for(let j=0;j<313;j++){
 const t=j/24
 inside+=add(grid.subarray(3072*j,3072*(j+1)))
 outside+=grid[961536+j]
 arrivals+=received[j]
 departures+=take[j]
 off=Math.max(off,Math.abs(inside+outside-arrivals))
 stepError=Math.max(stepError,Math.abs(departures*m-1360*rise(1,2.28,t)))
 let volume=0
 for(let k=3072*j;k<3072*(j+1);k++)volume+=2.25*bed[k*2]
 const exact=960*rise(.05,1.4,t)-1360*rise(1,2.28,t)-780*rise(7.03,9.71,t)+inside*m/256
 change=Math.max(change,Math.abs(exact-volume))
}
summary.ledger={inside,outside,off,stepError,change}
const motion=[]
for(const i of [4,9,10,11]){
 const {args:{t,live:p}}=jobs[i],air=array(i)
 let position=0,streak=0,n=0
 for(let j=0;j<F;j++){
    const a=j*8,k=j*12
    if(!air[a+3])continue
    const at=(age,x)=>f[k+x]+f[k+4+x]*age+[p.wind_x,0,p.wind_z][x]*(age-1.6*(1-Math.exp(-age/1.6)))-(x===1?4.905*age*age:0)
    const u=t-f[k+3]
    for(let h=0;h<3;h++){
       const value=at(u,h)
       position=Math.max(position,Math.abs(air[a+h]-value))
       streak=Math.max(streak,Math.abs(air[a+4+h]-value+at(Math.max(0,u-p.shutter),h)))
    }
    n++
 }
 motion.push({t,n,position,streak})
}
summary.motion=motion
const cloud=[]
const d=array(5,Uint32Array).subarray(0,491520),reference=array(15),entire=array(18,Uint32Array)
for(const i of [5,13,17]){
 const p=jobs[i].args.live
 const resolved=array(i+1,Uint32Array),screen=array(i+2),words=array(i+2,Uint32Array)
 let total=0,lit=0,raw=0,dropped=0,excess=0,filter=0,beam=0
 for(let j=0;j<d.length;j++){
   const x=j%96,y=Math.floor(j/96)%64,z=Math.floor(j/6144)
   const faces=Number(x===0||x===95)+Number(y===0||y===63)+Number(z===0||z===79)
   const delta=d[j]-resolved[j]
   excess+=Math.max(0,-delta)/1048576
   total+=d[j]/1048576;raw+=resolved[j]/1048576;dropped+=.1*faces*delta/1048576
   const code=words[j*2]&65535
   filter+=.125*code/(65535-code)/p.opacity
   beam=Math.max(beam,Math.abs(reference[j*2+1]-screen[j*2+1]))
   if(code>0)lit++
 }
 const goal=total-raw-dropped
 const split=Math.abs(raw-(1-p.fines)*add(entire)/1048576)/total
 cloud.push({fines:p.fines,total,raw,dropped,filter,error:Math.abs(filter-goal)/goal,split,beam,excess,lit})
}
summary.cloud=cloud
console.log(summary)
assert(smooth<apart*.5&&miss<.003)
assert(off===0&&stepError<.02&&change<.1)
assert(motion.every(r=>r.n>1000&&r.position<.0001&&r.streak<.0001))
assert(cloud.every(r=>r.error<.0006&&r.split<.0006&&r.beam===0&&r.excess<.0005))
writeFileSync(resolve(root,'ledger.json'),JSON.stringify(summary,null,2))

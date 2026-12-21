import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
// Reconstruct the set of live addresses from the two physical fields.
// A ring slot must keep its sample, including across an integer tick.
const home=resolve(process.env.OUT||'out/sandworm_atlas','saltproof')
const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const bytes=i=>readFileSync(resolve(home,jobs[i].args.out.replace('.webp','.bin')))
function read(i,T=Float32Array){
  const b=bytes(i)
  const a=new T(b.buffer.slice(b.byteOffset,b.byteOffset+b.length))
  assert(a.every(Number.isFinite))
  return a
}
const offset=147456*8
const p=read(0,Uint32Array),s=read(1)
assert(bytes(1).equals(bytes(2)),'Drawing the tracers changed the surface')
assert(bytes(3).equals(bytes(6)),'A change in lighting or camera moved the tracers')
assert(bytes(3).subarray(0,offset*4).equals(bytes(5).subarray(0,offset*4)),'Main shower changed')
for(const i of [5,10,17])assert(bytes(i).subarray(offset*4).every(x=>x===0),'Tracers escaped their window')
function hash(x){
  let h=x^(x>>>16)
  h=Math.imul(h,0x7feb352d)
  h^=h>>>15
  h=Math.imul(h,0x846ca68b)
  return (h^(h>>>16))>>>0
}
const rnd=i=>(hash(i)>>>8)/16777216
const dp=i=>p[i]-p[i-3072]
const step=[[4,0],[-4,0],[0,-4],[0,4],[-3,-3],[3,-3],[-3,3],[3,3]]
function measured(t,i){
  const cell=i%3072
  const n=Math.min(312,Math.floor(t*24)+1)
  const j=n-((n+24-Math.floor(i/3072))%24)
  if(j<158)return 0
  const k=3072*j+cell,seed=hash(k+98274)
  const u=(t-(j-1+rnd(seed))/24)/(.32+.6*rnd(seed+1))
  if(u<=0||u>=1)return 0
  let volume=Math.max(0,-s[2*k+1])
  const a=cell%64,b=Math.floor(cell/64)
  for(const [dx,dz] of step)if(a+dx>=0&&a+dx<64&&b+dz>=0&&b+dz<48)volume+=Math.max(0,dp(k)-dp(k+dx+64*dz))/65536
  return volume<.0002?0:.138*volume*Math.sin(Math.PI*u)
}
let error=0,pairs=0
const before=read(4)
const report=[]
for(const job of [10,11,12,13,3,14,15,16]){
  const v=read(job)
  const t=jobs[job].args.t
  let live=0,different=0,left=0,right=0,up=0,air=0,maxSpeed=0
  assert.equal(v.length,221184*8)
  for(let j=0;j<73728;j++){
    const i=offset+8*j
    const m=measured(t,j)
    air+=m
    different+=Number((v[i+3]>0)!==(m>0))
    if(!v[i+3])continue
    live++
    if(v[i+4]<0)left++
    else right++
    if(v[i+5]>0)up++
    maxSpeed=Math.max(maxSpeed,Math.hypot(v[i+4],v[i+5],v[i+6])/.018)
    if(job===3&&before[i+3]>0){
      for(let k=0;k<3;k++)error=Math.max(error,Math.abs(v[i+k]-v[i+4+k]-before[i+k]))
      pairs++
    }
  }
  report.push({t,live,different,left,right,up,maxSpeed,air})
}
console.table(report)
const sums=[7,8,9].map(i=>read(i,Uint32Array).reduce((a,b)=>a+b)/1048576)
const m=sums[1]-sums[0],linearity=Math.abs((sums[2]-sums[0])/m-2)
const residual=Math.abs(m-report[4].air)/m
console.log({sums,m,linearity,residual,error,pairs})
assert(report.every(x=>x.different<3&&x.maxSpeed<60),'Impossible speed or ring recycling')
assert(pairs>3000&&error<.001&&report[4].left>800&&report[4].right>800)
assert(linearity<.005&&residual<.001,'Discrete optical mass differs from pressure flow')
writeFileSync(resolve(home,'hops.json'),JSON.stringify({report,sums,m,linearity,residual,error,pairs},null,2))

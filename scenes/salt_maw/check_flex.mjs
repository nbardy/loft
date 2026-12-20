import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
// Compare exact tick responses in all damping regimes, then measure
// the actual mesh, the launch records and the contact history.
const home=resolve(process.env.OUT||'out/sandworm_atlas','flexproof')
const jobs=JSON.parse(readFileSync(resolve(home,'manifest.json')))
const bytes=i=>readFileSync(resolve(home,jobs[i].args.out.replace('.webp','.bin')))
function read(i){
 const b=bytes(i)
 const data=new Float32Array(b.buffer.slice(b.byteOffset,b.byteOffset+b.length))
 assert(data.every(Number.isFinite))
 return data
}
function advance(x,v,a,h,z){
 const w=2*Math.PI*h
 const t=1/24,decay=z*w,residual=x-a/(w*w)
 let c=1,s=t
 if(z<1){
  const f=w*Math.sqrt(1-z*z)
  c=Math.cos(t*f)
  s=Math.sin(t*f)/f
 }
 if(z>1){
  const f=w*Math.sqrt(z*z-1)
  c=Math.cosh(t*f)
  s=Math.sinh(t*f)/f
 }
 const e=Math.exp(-decay*t)
 return [a/(w*w)+e*(c*residual+s*(v+decay*residual)),e*(c*v-s*(decay*v+w*w*residual))]
}
const report=[]
assert(bytes(0).equals(bytes(11))&&bytes(1).equals(bytes(10)),'Seek changed the response')
assert(bytes(12).equals(bytes(15))&&bytes(12).equals(bytes(16)),'Seek, lens or ending changed the mesh')
assert(bytes(17).equals(bytes(19))&&!bytes(17).equals(bytes(18)),'Stale launch field')
assert(!bytes(20).equals(bytes(21)),'Static contact history')
for(let run=0;run<5;run++){
 const targets=read(2*run),lag=read(2*run+1)
 assert.equal(targets.length,313*3*8)
 assert.equal(lag.length,targets.length)
 let error=0,rate=0,same=0
 const osc=[]
 for(let k=0;k<3;k++){
  const start=8*313*k,hz=targets[start+3],damping=targets[start+7]
  const equilibrium=9.81/((2*Math.PI*hz)**2)
  const rows=[]
  for(let axis=0;axis<3;axis++){
   let old=0,v=0
   let x=targets[start+axis+4]/((2*Math.PI*hz)**2)
   for(let j=0;j<313;j++){
    const i=start+8*j+axis
    if(j){
      const velocity=(targets[i]-targets[i-8])*24
      const a=targets[i+4]-(velocity-old)*24
      const next=advance(x,v,a,hz,damping)
      x=next[0];v=next[1];old=velocity
    }
    error=Math.max(error,Math.abs(lag[i]-x))
    rate=Math.max(rate,Math.abs(lag[i+4]-v))
   }
  }
  for(let j=0;j<313;j++){
    const i=start+8*j
    const vector=a=>Array.from(a.slice(i,i+3))
    rows.push({t:j/24,p:vector(targets),d:vector(lag)})
  }
  const peak=Math.max(...rows.map(row=>Math.hypot(...row.d)))
  osc.push({hz,damping,equilibrium,peak,rows})
  if(run===3)for(let j=0;j<110;j++)for(let a=0;a<3;a++)same=Math.max(same,Math.abs(rows[j].d[a]-report[0].osc[k].rows[j].d[a]))
 }
 console.log({run,error,rate,same,equilibrium:osc.map(o=>o.equilibrium),peaks:osc.map(o=>o.peak)})
 report.push({error,rate,same,osc})
 assert(error<.001&&rate<.01&&same<.0001,'Incorrect integration or acausal leak')
}
const loaded=read(12),still=read(13)
let max=0,root=0,rim=0,teeth=0
for(let j=0;j<150721;j++){
 const i=8*j
 const d=Math.hypot(...[0,1,2].map(k=>loaded[i+k]-still[i+k]))
 max=Math.max(max,d)
 if(loaded[i+5]<=-2)root=Math.max(root,d)
 if(j>=139057)teeth=Math.max(teeth,d)
 if(j>=400*241&&j<417*241)rim=Math.max(rim,d)
}
console.log({max,root,teeth,rim})
writeFileSync(resolve(home,'lag.json'),JSON.stringify({report,max,root,teeth,rim},null,2))
assert(root===0&&rim>.19&&max<3.35&&teeth>.01,'Bend did not remain in the material chart')

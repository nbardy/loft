// A moving lamp must change the beam while leaving the particle field
// alone. Measure the loss at the open faces of the smoothing stencil.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas',process.argv[2]||'optics')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const get=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
const view=b=>new DataView(b.buffer,b.byteOffset,b.length)
function scalar(view,offset){
 const code=view.getUint16(offset,true)
 return .125*code/(65535-code)
}
const results=[]
for(let run=0;run<jobs.length;run+=6){
 const {t,live}=jobs[run].args
 const slice=t>=7?1:0
 const field=(index,bytes)=>{
   const a=get(index),width=491520*bytes
   if(a.length===width)return a // Original single-volume recording.
   assert.equal(a.length,2*width+8)
   assert.equal(a.readUInt32LE(2*width+4*slice),1)
   assert.equal(a.readUInt32LE(2*width+4*(1-slice)),0,'Unexpected second field')
   return a.subarray(width*slice,width*(slice+1))
 }
 const raw=field(run,4)
 assert(get(run).equals(get(run+2)),'Sunlight modified the density')
 const original=view(field(run+1,8)),opposite=view(field(run+3,8)),double=view(field(run+4,8))
 const grains=view(get(run+5))
 assert.equal(original.byteLength,491520*8)
 assert.equal(raw.length,491520*4)
 assert([147456,221184].includes(grains.byteLength/32),'Unknown particle table')
 assert(get(run+5).subarray(147456*32).every(x=>x===0),'Diving spray leaked into the feeding take')
 const pitch=t>=7?live.intake_cell??1:1
 const opacity=live.opacity*(t>7.34?live.intake_dust??1:1)/(pitch**3)
 let mass=0,filtered=0,lost=0,lighting=0,change=0,peak=0,law=0,screen=0
 for(let i=0;i<491520;i++){
   const d=raw.readUInt32LE(4*i)/1048576
   const x=i%96,y=Math.floor(i/96)%64,z=Math.floor(i/6144)
   const faces=Number(x===0||x===95)+Number(y===0||y===63)+Number(z===0||z===79)
   mass+=d;lost+=.1*faces*d
   const k=8*i
   const sigma=scalar(original,k),lit=scalar(original,k+2),beam=original.getFloat32(k+4,true)
   const other=scalar(opposite,k+2)
   assert(sigma>=0&&lit>=0&&lit<=sigma&&beam>=0&&beam<=1,'Unphysical optical cell '+i)
   assert.equal(sigma,scalar(opposite,k))
   const dark=double.getFloat32(k+4,true)
   law=Math.max(law,Math.abs(beam*beam-dark))
   filtered+=sigma/opacity
   peak=Math.max(peak,sigma)
   lighting+=lit/opacity;change+=Math.abs(lit-other)/opacity
 }
 for(let i=0;i<147456;i++)if(grains.getFloat32(i*32+12,true)>0)screen++
 const rel=Math.abs((mass-lost)-filtered)/mass
 const report={t,pitch,screen,mass,filtered,lost,rel,peak,litFraction:lighting/mass,changedBySun:change/mass,law}
 results.push(report);console.log(report)
 assert(rel<.00055&&change/mass>.018&&law<.0022&&screen>1500,'Optical conservation or response missed')
}
if(process.argv[2]==='focusproof'){
 const ref=results[0]
 for(const test of results){
   assert.equal(test.screen,ref.screen)
   assert(Math.abs(test.mass/ref.mass-1)<.004,'Excessive loss at the edge of the compact volume')
 }
}
writeFileSync(resolve(root,'light.json'),JSON.stringify(results,null,2))

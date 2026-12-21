// Keep the occluding fold, measured transmission and free-edge shape
// separate. The sky, ground and unlit enamel all contain red as well.
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const root=resolve(home,'brimproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const file=i=>resolve(root,jobs[i].args.out)
const raster=i=>execFileSync('magick',['-limit','thread','1',file(i),'-depth','8','rgb:-'],{maxBuffer:3e6})
const records=[]
// Diagnostic attachments pass through the sRGB swapchain. Decode
// both the material coordinate and the red flux before binning them.
const linear=Array.from({length:256},(_,x)=>x<=10?x/3294.6:((x/255+.055)/1.055)**2.4)
const average=(n,d)=>n/Math.max(1,d)
for(let i=0;i<48;i+=4){
 const [chart,red,marks,print]=[i,i+1,i+2,i+3].map(raster)
 const height=Array.from({length:20},()=>({n:0,flux:0,light:0,occlusion:0}))
 let mark=0
 for(let k=0;k<chart.length;k+=3){
   if(linear[chart[k]]<Math.cos(31*Math.PI/180))continue
   const j=Math.floor(linear[chart[k+1]]*20)
   if(j>=20)continue
   const stripe=height[j]
   stripe.n++
   stripe.flux+=255*linear[red[k]]
   stripe.light+=print[k]-print[k+1]
   stripe.occlusion+=linear[marks[k]]
   if(linear[marks[k+1]]>.49)mark++
 }
 const band=(a,b,key)=>{
   const sub=height.slice(a,b)
   return average(sub.reduce((s,z)=>s+z[key],0),sub.reduce((s,z)=>s+z.n,0))
 }
 const profile=height.slice(0,13).map(x=>x.n<60?0:x.flux/x.n)
 const strongest=profile.indexOf(Math.max(...profile))
 records.push({label:jobs[i].label,outer:band(1,3,'flux'),pad:band(4,9,'flux'),colour:band(4,9,'light'),mark,strongest,profile,height})
}
const stamps=jobs.slice(48).map((_,i)=>{
 const b=readFileSync(file(i+48).slice(0,-4)+'.bin')
 assert.equal(b.readFloatLE(244),Math.fround(jobs[i+48].args.live.visor))
 return b.readFloatLE(144)
})
const arch=resolve(home,'archproof')
const shells=JSON.parse(readFileSync(resolve(arch,'manifest.json')))
const shapes=shells.slice(0,5).map(({args,label})=>{
 const b=readFileSync(resolve(arch,args.out.replace('.webp','.bin')))
 const cut=Array.from({length:240},(_,x)=>b.readFloatLE(32*(241*408+x)+20))
 const count=cut.filter((s,i)=>s>9&&Math.cos(i*Math.PI/120-args.live.roll)>.41).length
 return {label,span:count*1.5,high:Math.max(...cut)}
})
console.table(records.map(({profile,height,...r})=>({...r,outer:r.outer.toFixed(2),pad:r.pad.toFixed(2),colour:r.colour.toFixed(2)})))
console.table(shapes)
writeFileSync(resolve(root,'exposure.json'),JSON.stringify({records,shapes,stamps},null,2))
// One requests a rebuild. A zero reuses the existing history.
assert.deepEqual(stamps,[1,0,1,1,0])
assert(shapes[3].span>shapes[0].span+3&&Math.abs(shapes[3].high-shapes[0].high)<.4,'Lobe length changed instead of width')
for(const index of [0,4,8]){
 const a=records[index],b=records[index+2]
 assert(b.outer<.4*a.outer&&b.mark>35,'Cowl did not separate')
 assert(b.strongest>=4&&b.strongest<9,'Lost the red pad')
}
// Score the 3.1 m cut on the actual two animations, including the
// part of the return that the ground hides from the camera.
const traces=resolve(home,'scorelines')
const plans=JSON.parse(readFileSync(resolve(traces,'manifest.json')))
const cuts=plans.map(({args,label})=>{
 const b=readFileSync(resolve(traces,args.out.replace('.webp','.bin')))
 assert.equal(b.length,313*240*4)
 const counts=[]
 let max=0,min=100,clearance=240,shoulder=240
 for(let t=0;t<=312;t++){
    const at=x=>b.readFloatLE(4*(t*240+((x+240)%240)))
    const turns=[]
    for(let x=0;x<240;x++){
      const h=at(x)
      assert(Number.isFinite(h))
      min=Math.min(min,h);max=Math.max(max,h)
      if(h>3.1&&at(x-1)<=3.1)turns.push(x)
    }
    counts.push(turns.length)
    for(let j=0;j<turns.length;j++){
      let k=turns[j]+1
      while(k<turns[j]+240&&at(k)>3.1)k++
      clearance=Math.min(clearance,k-turns[j])
      shoulder=Math.min(shoulder,(turns[(j+1)%turns.length]-k+240)%240)
    }
 }
 return {label,max,min,clearance,shoulder,worst:Math.min(...counts),most:Math.max(...counts)}
})
console.table(cuts)
writeFileSync(resolve(traces,'cut.json'),JSON.stringify(cuts,null,2))
assert(cuts.every(r=>r.worst===3&&r.most===3),'Extra or missing tip during the take')

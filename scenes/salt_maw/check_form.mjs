// Inspect the actual rendered chart for a collapsed tongue, open seam
// or inverted segment. Stay below the cut on the straight part of the UVs.
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {measure} from './geometry.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas',process.argv[2]||'formproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const report=[]
const sub=(a,b)=>a.map((x,k)=>x-b[k])
for(const {args,label} of jobs){
 const b=readFileSync(resolve(root,args.out.replace('.webp','.bin')))
 const buf=b.buffer.slice(b.byteOffset,b.byteOffset+b.length)
 const f=new Float32Array(buf)
 const {seam}=measure(buf,args)
 const crown=Array.from({length:240},(_,x)=>f[8*(408*241+x)+5])
 const total=crown.filter((e,i)=>e>3.1&&crown[(i+239)%240]<=3.1).length
 const points=(x,y)=>[0,1,2].map(k=>f[(y*241+x)*8+k])
 const centre=y=>{
   const sum=[0,0,0]
   for(let x=0;x<240;x++){
    const p=points(x,y)
    for(let i=0;i<3;i++)sum[i]+=p[i]/240
   }
   return sum
 }
 let step=Infinity,edge=Infinity,flipped=0,at=[]
 let a=centre(0)
 for(let y=1;y<=304;y++){
  const next=centre(y),d=sub(next,a)
  const h=Math.hypot(...d)
  for(let x=0;x<240;x++){
   const local=sub(points(x,y),points(x,y-1))
   edge=Math.min(edge,Math.hypot(...local))
   const axial=local.reduce((u,s,k)=>u+s*d[k],0)/h
   if(axial<0)flipped++
   if(axial<step){step=axial;at=[x,y]}
  }
  a=next
 }
 report.push({label,t:args.t,peaks:total,high:Math.max(...crown),seam,edge,flipped,step,at})
}
console.table(report.map(x=>({...x,high:x.high.toFixed(2),seam:x.seam.toFixed(6),edge:x.edge.toFixed(5),step:x.step.toFixed(5),at:x.at.join(',')})))
writeFileSync(resolve(root,'form.json'),JSON.stringify(report,null,2))
assert(report.every(r=>r.peaks===3),'Lost a valve')
assert(report.every(r=>r.edge>.0001),'Collapsed material edge')
assert(report.every(r=>r.flipped===0),'The plate undercut passed back through its neighbour')

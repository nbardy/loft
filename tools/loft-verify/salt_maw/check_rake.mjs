// The row mask gives visibility by depth alone. For each exposed tooth
// near a boundary compare its print value with the surrounding tissue.
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=p=>JSON.parse(readFileSync(resolve(root,p)))
const masks=read('openproof/manifest.json')
const views=read('arrivals/manifest.json')
const rgb=(dir,name)=>execFileSync('magick',['-limit','thread','1',resolve(root,dir,name),'-depth','8','rgb:-'],{maxBuffer:4e6})
const median=a=>a.sort((x,y)=>x-y)[Math.floor(a.length/2)]
const directions=Array.from({length:16},(_,i)=>[Math.round(4*Math.cos(i*Math.PI/8)),Math.round(4*Math.sin(i*Math.PI/8))])
const report=[]
for(const [i,{args,label}] of masks.entries()){
 const m=rgb('openproof',args.out)
 const [w,h]=args.size.split('x').map(Number)
 const mark=new Uint8Array(w*h),counts=[0,0,0]
 for(let a=0;a<mark.length;a++){
    for(let k=0;k<3;k++)if(m[3*a+k]===255&&m[3*a+(k+1)%3]===0&&m[3*a+(k+2)%3]===0){
      mark[a]=k+1
      counts[k]++
    }
 }
 const edges=[]
 for(let a=0;a<mark.length;a++){
    if(!mark[a]||a<4*w||a>=mark.length-4*w||a%w<4||a%w>=w-4)continue
    const rim=directions.map(([x,y])=>a+x+w*y).filter(k=>!mark[k])
    if(rim.length>=4)edges.push([a,mark[a]-1,rim])
 }
 const rows=views.slice(i*5,i*5+5).map(job=>{
    assert(job.label.startsWith(label))
    for(const k of ['yaw','pan','height','rise','elevation','focal_mm','reach','cusp','row_depth','tooth_tip','tooth_sweep','renewal'])assert.equal(args.live[k],job.args.live[k])
    const p=rgb('arrivals',job.args.out)
    const y=a=>.25*p[a*3]+.65*p[a*3+1]+.10*p[a*3+2]
    const seen=[0,0,0],total=[0,0,0],values=[[],[],[]]
    for(const [a,k,ring] of edges){
      const gap=y(a)-median(ring.map(y))
      total[k]++
      values[k].push(gap)
      if(Math.abs(gap)>=12)seen[k]++
    }
    const n=seen.reduce((a,b)=>a+b,0)
    return {key:job.args.out,seen,total,median:values.map(v=>v.length?median(v):null),fraction:n/Math.max(1,edges.length)}
 })
 report.push({label,counts,edges:edges.length,rows})
 console.log(label.padEnd(20),counts.join('/').padEnd(18),rows.map(v=>Math.round(v.fraction*100)).join('  '))
}
assert(report.filter(r=>Math.min(...r.counts)>0).length>=2)
writeFileSync(resolve(root,'openproof/rake.json'),JSON.stringify(report,null,2))

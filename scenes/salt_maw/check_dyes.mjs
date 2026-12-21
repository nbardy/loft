import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas','dyes')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const raw=i=>execFileSync('magick',['-limit','thread','1',resolve(root,jobs[i].args.out),'-depth','8','rgb:-'],{maxBuffer:3e6})
const labels=['sky','bed','shell','mouth','tooth']
const bins=Array.from({length:8},()=>labels.map(()=>({count:0,hist:Array(512).fill(0),samples:[0,0,0]})))
for(let i=0;i<jobs.length;i+=2){
 const a=raw(i),m=raw(i+1)
 assert.equal(a.length,m.length)
 for(let j=0;j<a.length;j+=3){
    const who=m[j+2]?4:m[j+1]?(m[j]?1:3):m[j]?2:0
    const r=a[j],g=a[j+1],b=a[j+2]
    const y=(.25*r+.65*g+.10*b)/256
    const chroma=r-2*g+b
    const d=bins[Math.floor(y*8)][who]
    d.count++
    d.hist[Math.min(511,Math.max(0,256+chroma))]++
    for(let k=0;k<3;k++)d.samples[k]+=a[j+k]
 }
}
const report=[]
for(const [i,items] of bins.entries()){
 for(const [k,{count,hist,samples}] of items.entries()){
   if(count<70)continue
   function percentile(p){
      let sum=0
      for(let j=0;j<512;j++){
         sum+=hist[j]
         if(sum>=count*p)return j-256
      }
   }
   const rgb=samples.map(x=>Math.round(x/count))
   report.push({luma:i/8,label:labels[k],count,rgb,q:[.05,.25,.5,.75,.95].map(percentile),hist})
 }
}
for(const x of report)console.log(x.luma.toFixed(3),x.label.padEnd(6),String(x.count).padStart(7),x.rgb.join(',').padEnd(13),x.q.join('/'))
assert(report.length>14)
writeFileSync(resolve(root,'dye.json'),JSON.stringify(report,null,2))

// A moving camera is registered to a real fissure, even when the
// surrounding tissue changes curvature or approaches the ground.
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const dir=resolve(root,'scarproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const rows=jobs.map(({label,args})=>{
 const bytes=execFileSync('magick',['-limit','thread','1',resolve(dir,args.out),'-depth','8','rgb:-'])
 const [w,h]=args.size.split('x').map(Number)
 const centre=((w*h-1)/2)*3+1
 const green=bytes[centre]
 return {label,green}
})
const bands=[]
for(let i=0;i<rows.length;i+=6){
 const values=rows.slice(i,i+6).map(a=>a.green)
 const min=Math.min(...values),span=Math.max(...values)-min
 bands.push({values,min,span})
}
writeFileSync(resolve(dir,'measure.json'),JSON.stringify(bands,null,2))
console.log(bands)
assert(bands.every(t=>t.min>=85&&t.min<240&&t.span<12),'The camera has left a split')

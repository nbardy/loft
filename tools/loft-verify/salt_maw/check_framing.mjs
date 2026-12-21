// A negative margin records a deliberate or accidental crop. A height
// of zero can also be meaningful after the body disappears underground.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const names=process.argv.slice(2)
for(const name of names){
 const read=path=>JSON.parse(readFileSync(resolve(root,name,path)))
 const probes=read('bounds.json'),jobs=read('manifest.json')
 assert(probes.length===jobs.length)
 for(const [i,g] of probes.entries()){
   assert(g.t===jobs[i].args.t&&g.status===0&&g.clearance>.05)
 }
 const visible=probes.filter(g=>g.above>0)
 const lowest=key=>visible.reduce((prev,g)=>prev[key]<g[key]?prev:g)
 const margins=Object.fromEntries(['left','right','top','bottom','clearance','nearest'].map(k=>{
    const g=lowest(k)
    return [k,[g[k],g.t]]
 }))
 const occupied=visible.map(g=>1-g.top-g.bottom)
 const xs=visible.filter(g=>Math.min(g.left,g.right,g.top,g.bottom)<0)
 const item={name,visible:visible.length,clipped:xs.map(g=>g.t),margins,peak:Math.max(...occupied)}
 console.log(item)
 if(process.env.UNCROPPED)assert(xs.length===0&&item.peak>.61)
 writeFileSync(resolve(root,name,'framing.json'),JSON.stringify(item,null,2))
}

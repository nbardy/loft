// The shoulder has an independent taper address. Drift in the mouth or
// the registered chart makes every historical film and tooth seat wrong.
import {tables} from './tables.mjs'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const {read,shot,report}=tables('napeproof')
const jobs=JSON.parse(readFileSync(resolve(root,'napeproof.json'))).filter(x=>x.dump==='Shell')
const a=read(jobs[0].label,'Shell')
const runs=jobs.map(({label})=>{
 const f=read(label,'Shell'),l=shot(label,'Shell').live
 const stamp=read(label,'FlightStamp')
 assert.equal(stamp[26*4],l.nape_m)
 let upper=0,rest=0,lower=0,seam=0
 for(let i=0;i<150721;i++){
   const k=i*8
   for(let r=0;r<3;r++){
      const d=Math.abs(f[k+r]-a[k+r])
      if(a[k+5]>=-6)upper=Math.max(upper,d)
      else lower=Math.max(lower,d)
      if(i<139057&&i%241===0)seam=Math.max(seam,Math.abs(f[k+r]-f[k+240*8+r]))
   }
   for(let r=3;r<8;r++)rest=Math.max(rest,Math.abs(f[k+r]-a[k+r]))
 }
 assert.equal(upper,0)
 assert.equal(rest,0)
 assert(seam<.001)
 return {label,upper,rest,lower,seam}
})
const bends=Object.fromEntries(['napemask','reachmask','leversmask'].map(name=>{
 const rows=JSON.parse(readFileSync(resolve(root,name,'bend.json')))
 const values=rows.map((v,i)=>({i,label:v.label,turn:Math.max(...v.wide.map(y=>y.turn))}))
 const act=values.filter(x=>x.turn>0&&!x.label.endsWith('    /    0%')).sort((a,b)=>a.turn-b.turn)
 return [name,{active:act.length,met:act.filter(x=>x.turn<.36).length,best:act.slice(0,6)}]
}))
report({runs,bends})
for(const [name,value] of Object.entries(bends))console.log(name,value.best)

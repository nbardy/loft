import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {ground} from './framing.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const linear=Array.from({length:256},(_,i)=>i<11?i/3294.6:((i/255+.055)/1.055)**2.4)
const {read,report}=tables('coverproof')
const stamps=JSON.parse(readFileSync(resolve(root,'coverproof.json')))
const depth=stamps.map(({label,t})=>{
  const a=read(label,'Shell')
  let gap=Infinity,free=0
  for(let j=0;j<150721;j++){
    const k=8*j
    const h=ground(a,a[k],a[k+2])
    assert(h!==null)
    const cover=h-a[k+1]
    gap=Math.min(gap,cover)
    if(cover<0)free++
  }
  return {label,t,gap,free}
})
report(depth)
for(const v of depth){
  if(['Old','Emerged','Portrait above'].includes(v.label))assert(v.free>0,v.label)
  else assert(v.free===0&&v.gap>1,v.label+' not buried')
}
for(const name of ['tunnelling','swimming']){
 const dir=resolve(root,name)
 const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
 const shots=jobs.map(({args})=>{
   const b=execFileSync('magick',['-limit','thread','1',resolve(dir,args.out),'-depth','8','rgb:-'],{maxBuffer:4600000})
   let air=0,sand=0
   // Ignore the thin gold boundary and colour bleed at the silhouette.
   for(let i=0;i<b.length;i+=3){
      const r=linear[b[i]],g=linear[b[i+1]],v=linear[b[i+2]]
      if(r>g+.04&&r>v*2.23)air++
      if(v>r+.04&&v>r*1.78)sand++
   }
   assert(air+sand>10000)
   return {t:args.t,air,sand,visible:air/(air+sand)}
 })
 const peak=Math.max(...shots.map(x=>x.visible))
 writeFileSync(resolve(dir,'section.json'),JSON.stringify(shots,null,2))
 console.log(name,shots.map(x=>+(100*x.visible).toFixed(2)))
 assert(shots[0].visible<.001&&peak>.42)
 if(name==='tunnelling')assert(shots.at(-1).visible<.001)
}

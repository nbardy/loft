// Fill only missing samples from the uncut take. Use /dump with all
// raster passes disabled. Compare overlapping full-resolution frames.
import {movement} from './movement.mjs'
import {stage,settings} from './stages.mjs'
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createInterface} from 'node:readline'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [name,begin='0',count='312',mode='fill']=process.argv.slice(2)
const scene=stage(name),path=fileURLToPath(new URL(scene,import.meta.url))
assert(['fill','check'].includes(mode)&&scene==='story.loft')
const film=JSON.parse(readFileSync(resolve(root,name+'.json')))
const base=settings(scene)
const guard=movement(name)
const left=Number(begin),end=left+Number(count)
assert(Number.isInteger(left)&&Number.isInteger(end)&&left>=0&&end>left&&end<=film.length)
const needs=[]
for(let i=left;i<end;i++){
   const {t,live,movement}=film[i],args={t,live:{...base,...live}}
   assert(movement&&args.t===i/24)
   assert(Object.keys(live).every(k=>Object.hasOwn(base,k)))
   const present=guard.open(i,args)
   if(mode==='check')assert(present,'No recorded camera at '+i)
   if(!present||mode==='check')needs.push({args,i})
}
if(!needs.length){console.log(name,'complete',left,end);process.exit(0)}
const port=Number(process.env.PORT||17792)
const server=spawn(process.env.LOFT_TOOLS||'loft-tools',['serve',path,'--port',String(port),'--size','96x54','--out-dir',root,'--idle-timeout','60'],{stdio:['ignore','pipe','inherit']})
const lines=createInterface({input:server.stdout})
const stopped=once(server,'exit')
async function post(path,args){
 const r=await fetch('http://127.0.0.1:'+port+path,{method:'POST',body:JSON.stringify(args),headers:{'content-type':'application/json'}})
 if(!r.ok)throw Error(await r.text())
 return r
}
let ready=false
try{
  const r=await Promise.race([once(lines,'line'),stopped])
  assert(String(r[0]).includes('"ready":true'),'Motion capture failed to start '+r)
  ready=true
  for(const [j,{args,i}] of needs.entries()){
     const reply=await post('/dump',{...args,table:'Shell',format:'raw',skip_render:true})
     const status=guard.store(i,args,await reply.arrayBuffer())
     if(j%24===0||j===needs.length-1)console.log(name,status,i)
  }
}finally{
  if(server.exitCode===null){
     if(ready)await post('/quit',{}).catch(()=>server.kill())
     else server.kill()
  }
  await stopped
}

import {stage,settings} from './stages.mjs'
import {checkPath} from './shutter.mjs'
import {movement} from './movement.mjs'
import {measure,frameBounds} from './geometry.mjs'
import {saveTable} from './tables.mjs'
// Run inside the GPU reservation. Each entry sets an independent pose.
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createHash} from 'node:crypto'
import {isDeepStrictEqual} from 'node:util'
import {createInterface} from 'node:readline'
import {readFileSync,mkdirSync,mkdtempSync,writeFileSync,renameSync,existsSync,unlinkSync,rmdirSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
const dir=dirname(fileURLToPath(import.meta.url))
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const streaming=process.env.STREAM_START!==undefined
const studies=process.argv.slice(2)
if(!studies.length)studies.push('clay')
if(studies[0]==='clay')studies.push('column','comb','light','interior','motion','prints','studio','scale','surface')
if(studies[0]==='poses')studies.push('micro','hdr')
for(const name of studies) {
const out=resolve(root,name)
mkdirSync(out,{recursive:true})
const views=[
  {yaw:-.955,elevation:.86},{yaw:-.26,elevation:.26},{yaw:.615,elevation:0},{yaw:-1.55,elevation:.18},
]
const study=[
  {label:'Saddle'}, {label:'Wedge',jaw:.42,notch:1.36,reach:13,bias:.1},
  {label:'Cup',jaw:.64,notch:.35,roll:-1.2,reach:7},
  {label:'Bell',jaw:1.25,notch:.66,reach:8,bias:.06},
  {label:'Keel',jaw:.78,reach:12,bias:.48,roll:-2.05,notch:1.45},
  {label:'Scallop',jaw:1,notch:.44,reach:13,roll:-1.3},
]
const clay=study.flatMap(({label,...p},row)=>views.map((cam,col)=>({id:'c'+row+col,label:label+'    /    '+['Axial','Three quarters','Profile','Reverse'][col],live:{closeup:1,height:34,pan:0,sun:-.26,altitude:.82,...p,...cam}})))
const jobs=name==='clay'?clay:JSON.parse(readFileSync(resolve(root,name+'.json')))
const origin=jobs[0].sourceSet||name
if(jobs.some(j=>stage(j.sourceSet||name)!==stage(origin)))throw Error('Use one Loft scene per plan')
const scene=resolve(dir,stage(origin))
const defaults=settings(stage(origin))
const record=jobs.some(j=>j.movement)?movement(name):null
const start=streaming?Number(process.env.STREAM_START):0
const count=streaming?Number(process.env.STREAM_N):jobs.length
if(!Number.isInteger(start)||!Number.isInteger(count)||start<0||count<1||start+count>jobs.length)throw Error('Invalid frame interval')
const port=Number(process.env.PORT||17742)
const base='http://127.0.0.1:'+port
async function post(path,args){
  const r=await fetch(base+path,{method:'POST',body:JSON.stringify(args),headers:{'content-type':'application/json'}})
  if(!r.ok) throw Error(await r.text())
  return r
}
const measurements=[]
const bounds=[]
const results=jobs.map((j,i)=>{
  const live={...defaults,...(stage(origin)==='main.loft'?{channel:1}:{}),...j.live}
  for(const key of Object.keys(live)) if(!(key in defaults)) throw Error('Unknown live control '+key)
  if(live.sheet_bounce>0&&live.sheet_push_s<=0)throw Error('A rebounding crust needs a positive sheet_push_s in '+name)
  if(live.mineral_depth>0&&live.row_depth<0)throw Error('Transmitted enamel needs seated plates. Set row_depth to a nonnegative distance in '+name)
  if((live.cusp>=0||live.renewal>0)&&live.row_depth<0)throw Error('A cut or renewing crown needs a seated plate in '+name)
  if(live.tooth_sweep&&live.cusp<0)throw Error('A swept tooth needs a nonnegative cusp in '+name)
  if(live.samples>1){
    if(!Number.isInteger(live.samples)||live.samples>256||live.subframe!==1||live.channel!==0)throw Error('Invalid multi-sample exposure')
    if(j.shutter_s!==undefined&&!(j.shutter_s>=0&&j.shutter_s<=.5))throw Error('Invalid shutter time')
  }
  if(j.path)checkPath(j,defaults)
  const target=streaming?{frame:i}:{out:j.id+(j.ext||'.webp')}
  return {args:{...target,size:j.size||'512x512',live,t:j.t||0},label:j.label,shutter_s:j.shutter_s,path:j.path}
})
// Plans can also come from camera, material and sound studies. A set
// with the same name but a different extension used to displace the
// earlier manifest even when its images survived. Compare the full
// receipt, including old defaults, before opening any output file.
const receipt=resolve(out,'manifest.json')
const serialized=JSON.stringify(results,null,2)
if(existsSync(receipt)&&!isDeepStrictEqual(JSON.parse(readFileSync(receipt)),JSON.parse(serialized)))
   throw Error('Different capture already owns '+name+'. Use a fresh set name.')
// Leave the gallery on the last complete still while a batch is running.
// A film has its own packet receipts. Masks and tables go through review
// before appearing in the separate collection of working tests.
const album=!streaming&&!existsSync(receipt)&&jobs.every(j=>(!j.dump||j.dump==='ViewFrame')&&(!j.ext||j.ext==='.webp'))
function expose(i){
  const {args,label}=results[i]
  const bytes=readFileSync(resolve(out,args.out))
  if(bytes.toString('ascii',0,4)!=='RIFF'||bytes.toString('ascii',8,12)!=='WEBP'||bytes.readUInt32LE(4)+8!==bytes.length)
     throw Error('Incomplete still '+args.out)
  const progress={at:Date.now(),set:name,title:process.env.STUDY_HEADING||jobs[0].heading||name,
    count:i+1,frames:results.length,label,still:name+'/'+args.out,first:name+'/'+results[0].args.out}
  const path=resolve(root,'work-stills.js'),temp=path+'.'+process.pid
  writeFileSync(temp,'window.lastPrint='+JSON.stringify(progress)+';\n')
  renameSync(temp,path)
}
// /dump resolves the loaded instance by scene. Even single-sample shots
// can read the previous camera's tables after a viewport change. Keep
// one instance at a time, including for comparison sheets with inserts.
const capture=streaming?mkdtempSync(resolve(tmpdir(),'maw-frame-')):out
// A request for screen bounds requires both the measured geometry and
// its exposure. An interrupted sheet may have just the image. Re-open
// only a prefix that was recorded together against this same plan.
const keepViews=!streaming&&jobs.every(j=>j.bounds&&!j.dump)
const ledger=resolve(out,'views.json')
const key=keepViews?createHash('sha256').update(JSON.stringify([jobs,results])).digest('hex'):null
if(keepViews&&process.env.RESUME==='1'&&existsSync(ledger)){
  const prior=JSON.parse(readFileSync(ledger))
  if(prior.key!==key)throw Error('View plan changed, rerender without RESUME for '+name)
  for(const record of prior.bounds){
     const {t,out:file}=results[bounds.length].args
     if(record.t!==t||!existsSync(resolve(out,file)))break
     bounds.push(record)
  }
}
try {
 for(let first=start+bounds.length,last;first<start+count;first=last){
  const size=results[first].args.size
  last=first+1
  while(last<start+count&&results[last].args.size===size)last++
  const server=spawn(process.env.LOFT_TOOLS||'loft-tools',['serve',scene,'--port',String(port),'--size',size,'--out-dir',capture,'--idle-timeout','30'],{stdio:['ignore','pipe','inherit']})
  const lines=createInterface({input:server.stdout})
  const exit=once(server,'exit')
  try {
    const ready=await Promise.race([once(lines,'line'),exit])
    if(!String(ready[0]).includes('"ready":true')) throw Error('serve failed: '+ready)
    for(let i=first;i<last;i++){
      const j=jobs[i], saved=results[i].args
      const args=streaming?{out:'frame.png',size:saved.size,live:saved.live,t:saved.t}:saved
      if(!streaming&&process.env.RESUME==='1'&&!j.dump&&!j.bounds&&!["motion","seam8"].includes(name)&&existsSync(resolve(out,args.out))) {
        const file=readFileSync(resolve(out,args.out))
        if(j.ext==='.png'?file.subarray(-8).toString('hex')==='49454e44ae426082':file.readUInt32LE(4)+8===file.length)continue
      }
      const taps=args.live.samples||1
      const frames=[]
      const sample=k=>({
        t:j.path?.[k-1].t??(args.t+((k-.5)/taps-.5)*(j.shutter_s||0)),
        live:{...args.live,...j.path?.[k-1].live,subframe:k}
      })
      // A raw readback of the camera advances the same graph without
      // saving or encoding a full image at every aperture position.
      for(let k=1;k<taps;k++){
        const values=await post('/dump',{...sample(k),table:'ViewFrame',format:'raw',omit_pass:'print_frame'})
        const camera=Buffer.from(await values.arrayBuffer())
        // A stale readback on a moving lens invalidates every sample in
        // the exposure. Keep the failed sample identifiable on a long reel.
        if(camera.length!==96||camera.readFloatLE(88)!==k){
          const seen=camera.length===96?'sample '+camera.readFloatLE(88):camera.length+' bytes'
          throw Error('Expected '+name+' '+j.id+' sample '+k+' at '+sample(k).t+' s, received '+seen)
        }
        if(j.path&&camera.readFloatLE(76)!==0)throw Error('The moving lens left its mount at '+j.id+' sample '+k)
        if(j.dump==='ViewFrame')frames.push(camera)
      }
      const data=await (await post('/render',taps>1?{...args,...sample(taps)}:args)).json()
      if(data.metrics.warnings?.length) throw Error(JSON.stringify(data.metrics.warnings))
      if(i===first||i%36===0) console.error(name,j.id,args.size,args.t)
      if(streaming){
        // The local render endpoint writes to disk. Reuse one scratch frame
        // and respect encoder back pressure instead of collecting a sequence.
        const frame=readFileSync(resolve(capture,args.out))
        if(!process.stdout.write(frame))await once(process.stdout,'drain')
      }
      if(j.dump){
        const last=Buffer.from(await (await post('/dump',{table:j.dump,format:'raw'})).arrayBuffer())
        saveTable(resolve(out,j.id+'.bin'),Buffer.concat([...frames,last]),j.storage)
      }
      if(j.bounds){
        const probe=async table=>(await post('/dump',{table,format:'raw'})).arrayBuffer()
        const camera=await probe('ViewFrame'),body=await probe('Shell')
        bounds.push(frameBounds(camera,body,args,j.bounds==='screen'))
        if(j.movement){
           if(taps!==1)throw Error('Motion samples need instantaneous mesh positions')
           record.store(i,args,body)
        }
        if(keepViews){
          writeFileSync(ledger+'.part',JSON.stringify({key,bounds}))
          renameSync(ledger+'.part',ledger)
        }
      }
      if(["motion","seam8"].includes(name))measurements.push(measure(await (await post('/dump',{table:'Shell',format:'raw'})).arrayBuffer(),args))
      if(album)expose(i)
    }
  } finally {
    if(server.exitCode===null)await post('/quit',{}).catch(()=>server.kill())
    await exit
  }
 }
  if(measurements.length)writeFileSync(resolve(out,'geometry.json'),JSON.stringify(measurements))
  if(bounds.length)writeFileSync(resolve(out,streaming?'bounds-'+start+'.json':'bounds.json'),JSON.stringify(bounds,null,2))
  if(!existsSync(receipt)){
     writeFileSync(receipt+'.next',serialized)
     renameSync(receipt+'.next',receipt)
  }
} finally {
  if(streaming){
    const path=resolve(capture,'frame.png')
    if(existsSync(path))unlinkSync(path)
    rmdirSync(capture)
  }
}
}

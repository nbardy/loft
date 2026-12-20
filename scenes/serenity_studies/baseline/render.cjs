#!/usr/bin/env node
// Render any frame of the film with the baseline picks (picks.js), one pick overridden if asked.
//   node scenes/serenity_studies/baseline/render.cjs still 2 5.6 13.6 [--pick jet=original] [--original]
//   node scenes/serenity_studies/baseline/render.cjs clip 0 8 [--name opening-soft] [--pick spread=soft]
//   node scenes/serenity_studies/baseline/render.cjs picks [--pick ...]     print what the picks resolve to
// `--original` sets every row to its `original`; `--pick row=name` then sets one. Names are the studies' own and are
// checked against their tables: an unknown name is an error. Frames are cached by the hash of every input
// (graph, shaders, tables, time, size) under out/serenity-studies/baseline/.cache. Each GPU batch runs under
// `agent-build --gpu-share --mem 1`. See README.md.
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os'), Module=require('node:module')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const OUT=process.env.BASELINE_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/baseline')
const CACHE=path.join(OUT,'.cache')
const LOFT=path.resolve(process.env.LOFT||'target/lab/loft')
const AGENT_BUILD=path.join(os.homedir(),'.local/bin/agent-build')
const sha=(...parts)=>{const h=createHash('sha256');for(const p of parts)h.update(typeof p==='string'?p:Buffer.from(p.buffer?p.buffer:p,p.byteOffset||0,p.byteLength));return h.digest('hex').slice(0,24)}
const mkdir=d=>{fs.mkdirSync(d,{recursive:true});return d}
const BATCH=Number(process.env.BASELINE_BATCH||120)

// ---- the studies, loaded as they are --------------------------------------------------------
// camera/ and embers/ studies.cjs are scripts that run main() when loaded. Load them with the last line cut and
// the functions we need exported, so a new camera path or ember look added there is available here by name.
function loadStudy(file,exported) {
  const full=path.resolve(here,file), tail='main(process.argv.slice(2))'
  let src=fs.readFileSync(full,'utf8').replace(/^#!.*\n/,'')
  const i=src.lastIndexOf(tail)
  if(i<0||src.slice(i+tail.length).trim())throw Error(`${file} no longer ends with ${tail}; update loadStudy`)
  src=src.slice(0,i)+`\nmodule.exports=${exported}\n`
  const m=new Module(full,module); m.filename=full; m.paths=Module._nodeModulePaths(path.dirname(full)); m._compile(src,full)
  return m.exports
}
process.env.STUDY_OUT??=path.join(CACHE,'embers-probe') // the embers script's own cache (the original's drive trace)
const rig=require('../../orbital_burn/fitted-lens.js')()
const picks=require('./picks.js')
const emb=require('../embers/variants.js')
const camStudy=()=>camLoaded??=loadStudy('../camera/studies.cjs','{camera,FILM_GATES,frame,pending}')
const embStudy=()=>embLoaded??=loadStudy('../embers/studies.cjs','{traceFor,dials,frame,pending}')
let camLoaded=null, embLoaded=null
const camPaths=require('../camera/paths.js')
const jetTable=require('../jet/variants.js')
const planetTable=require('../planet/variants.js')
const starsTable=require('../stars/variants.js')
const lab=require('../lab/settings.js')(emb)
const R2=require('../camera/round2.js')
const choiceNames=id=>lab.CHOICES.find(c=>c.id===id).items.map(i=>i.name)
// A glow name is a choice of the lab's 'flash' group or a recipe slug (lab.RECIPES); same for signal.
const recipes=Array.isArray(lab.RECIPES)?Object.fromEntries(lab.RECIPES.map(r=>[r.slug,r])):(lab.RECIPES??{})
const patchOf=(group,name)=>{
  if(recipes[name])return recipes[name].patch??recipes[name]
  return lab.CHOICES.find(c=>c.id===group).items.find(i=>i.name===name).patch
}

// The jet study's spans and handler signature live in its script; read them there rather than copy them.
const jetSrc=fs.readFileSync(path.join(here,'../jet/study.cjs'),'utf8')
const SPANS=Object.fromEntries([...jetSrc.matchAll(/^\s*(\w+):\{until:([\d.]+)/gm)].map(m=>[m[1],Number(m[2])]))
const gasSig=/const gasSig='([^']+)'/.exec(jetSrc)?.[1]
if(!gasSig||!('launch' in SPANS)||!('linger' in SPANS))throw Error('jet/study.cjs changed its SPANS or gasSig; update render.cjs')

// ---- resolve picks ---------------------------------------------------------------------------
const embNames=kind=>emb.variants.filter(v=>v.kind===kind).map(v=>v.name)
const SPREADS=['original','soft','even','rim']
const known={
  spread:SPREADS, timing:embNames('timing'), look:embNames('look'), camera:camPaths.paths.map(p=>p.name),
  jet:jetTable.variants.map(v=>v.name), planet:planetTable.map(v=>v.name), sky:starsTable.map(v=>v.name),
  glow:[...choiceNames('flash'),...Object.keys(recipes)], signal:[...choiceNames('signal'),...Object.keys(recipes)],
}
function parseOverrides(argv) {
  const over={}, rest=[]
  for(let i=0;i<argv.length;i++) {
    if(argv[i]==='--original')over.original=true
    else if(argv[i]==='--pick') {
      const m=/^(\w+)=(.+)$/.exec(argv[++i]??'')
      if(!m)throw Error('--pick wants row=name')
      if(!picks.some(p=>p.row===m[1]))throw Error(`Unknown pick row ${m[1]}. Rows: ${picks.map(p=>p.row).join(', ')}`)
      over[m[1]]=m[2]
    } else rest.push(argv[i])
  }
  return {over,rest}
}
function chosen(over={}) {
  const out={}
  for(const p of picks) {
    let v=over[p.row]!==undefined?over[p.row]:over.original?p.original:p.pick
    if(v==='original')v=p.original
    out[p.row]=v
  }
  return out
}
function resolve(over={}) {
  const c=chosen(over), r={names:c}
  for(const k of Object.keys(known))if(!known[k].includes(c[k]))throw Error(`Unknown ${k} "${c[k]}". Known: ${known[k].join(', ')}`)
  // timing + spread + linger + pin, in the embers vocabulary
  const tv=emb.variants.find(v=>v.kind==='timing'&&v.name===c.timing)
  const look=emb.variants.find(v=>v.kind==='look'&&v.name===c.look)
  let timing={...tv.timing}
  if(c.spread!=='original') {
    const sv=emb.variants.find(v=>v.kind==='timing'&&v.name===c.spread)
    const knobs=Object.fromEntries(Object.keys(emb.ORIGINAL).filter(k=>sv.timing[k]!==emb.ORIGINAL[k]).map(k=>[k,sv.timing[k]]))
    if(tv.timing.edge!==null||tv.timing.pilot!==null)throw Error(`timing ${c.timing} already sets where the flies sit; use spread=original`)
    timing={...timing,...knobs}
  }
  // The lab's glow curve and signal settings, by name. Their patches (curve, linger, behaviour/one-flash, signal, dist, any) go into a lab state.
  const gp=patchOf('flash',c.glow), sp=patchOf('signal',c.signal)
  if(gp.linger!==undefined)timing.linger=gp.linger
  const labState={...lab.FILM,...Object.fromEntries(lab.TIMING_KEYS.map(k=>[k,timing[k]])),cues:[...timing.cues],edge:timing.edge,pilot:timing.pilot,
    look:look.look,curve:gp.curve??null,signal:sp.signal??null,dist:sp.dist??0,any:sp.any??false,
    behaviour:gp.behaviour??lab.FILM.behaviour,refractory:gp.refractory??lab.FILM.refractory,
    flashEnergy:gp.flashEnergy??lab.FILM.flashEnergy,flashLevel:gp.flashLevel??lab.FILM.flashLevel,flashSpread:gp.flashSpread??lab.FILM.flashSpread,
    fuelBase:gp.fuelBase??lab.FILM.fuelBase,fuelSpread:gp.fuelSpread??lab.FILM.fuelSpread,waveGain:gp.waveGain??lab.FILM.waveGain}
  if(labState.curve&&!lab.curveValid(labState.curve))throw Error(`glow ${c.glow}: the lab says its curve is invalid`)
  const cp=camPaths.validate(camPaths.paths.find(p=>p.name===c.camera))
  const cam=camStudy().camera(cp)
  const rejoin=cp.kind==='side'?cp.join[1]:cp.kind==='retime'?cam.clock.span[1]:null
  if(c.drive==='free')timing.pin=null
  else if(c.drive==='rejoin')timing.pin=rejoin??4.5
  else if(Number.isFinite(Number(c.drive))&&Number(c.drive)>=0)timing.pin=Number(c.drive)
  else throw Error(`drive must be free, rejoin or a second, got ${c.drive}`)
  timing.pinRamp=1
  emb.validate({kind:'look',name:'baseline',line:'baseline',look:look.look,timing})
  const jv=jetTable.variants.find(v=>v.name===c.jet)
  if(!Object.hasOwn(SPANS,jv.span))throw Error(`jet ${jv.name} has span ${jv.span}; spans: ${Object.keys(SPANS)}`)
  Object.assign(r,{timing,labState,look:look.look,cam,camPath:cp,rejoin,
    starsIdx:starsTable.findIndex(v=>v.name===c.sky),planetId:planetTable.find(v=>v.name===c.planet).id,
    gas:`const jetUntil = ${SPANS[jv.span].toFixed(2)};\nfn jumpGas${gasSig} { return ${jv.gas}(p,nozzle,age,focal,gate,intensity); }\n`,
    plume:`fn plume(ray: vec3f,x: f32) -> vec3f { return ${jv.plume}(ray,x); }\n`})
  return r
}
const label=over=>{
  const parts=Object.entries(over).map(([k,v])=>k==='original'?'original':`${k}=${v}`)
  return parts.length?parts.join('+'):'baseline'
}

// ---- sources hash ------------------------------------------------------------------------------
let srcHash=null
function sourceHash() {
  if(srcHash)return srcHash
  const files=[]
  const walk=(d,deep)=>{for(const e of fs.readdirSync(d,{withFileTypes:true})) {
    const p=path.join(d,e.name)
    if(e.isDirectory()){if(deep&&e.name!=='gen')walk(p,deep)}
    else if(/\.(wgsl|loft)$/.test(e.name))files.push(p)
  }}
  walk('stdlib',true)
  for(const d of ['orbital_burn','serenity_studies/camera','serenity_studies/embers','serenity_studies/jet','serenity_studies/planet',
    'serenity_studies/stars','serenity_studies/inserts','serenity_studies/lab','serenity_studies/baseline'])walk(path.join('scenes',d),false)
  files.sort()
  const st=fs.statSync(LOFT)
  return srcHash=sha(...files.map(f=>f+'\0'),...files.map(f=>fs.readFileSync(f)),`${LOFT}:${st.size}:${st.mtimeMs}`)
}

// ---- frames ------------------------------------------------------------------------------------
const pending=[]
const writeBin=(kind,data)=>{const f=path.join(mkdir(path.join(CACHE,kind)),sha(data)+'.bin');if(!fs.existsSync(f))fs.writeFileSync(f,data);return f}
function frame(r,t,size='1200x520') {
  const [w,h]=size.split('x').map(Number)
  const pose=r.cam.pose(t); pose.pass=0; pose.local=0
  const FG=camStudy().FILM_GATES, all=[...r.cam.gates,...FG]
  const gates=t>=Math.max(...all)||t<Math.min(...all)?FG:r.cam.gates
  const packed=rig.pack(pose,w,h)
  if(packed.length>44)throw Error('Lens grew past 11 rows; update render.cjs')
  // Rows 0-10 the film's, 11 camera gates, 12-13 glass gas and ember knobs, 14 arms (camera study), 15 stars, 16 planet.
  const set=r.camSettings??R2.FILM
  const lens=new Float32Array(68); lens.set(packed); lens.set(gates,44)
  lens.set([set.gas,set.local,set.haze,0,set.size,set.gain,set.cue,set.strike],48)
  lens.set(set.arms?[...set.arms,0]:[-1,0,0,0],56)
  lens[60]=r.starsIdx; lens[64]=r.planetId
  const gear=rig.gearRows(pose.fold)
  const dials=dials272(r)
  const trace=embStudy().traceFor(r.timing)
  const key=sha(sourceHash(),dials,lens,gear,fs.readFileSync(trace),r.gas,r.plume,String(t),size)
  const out=path.join(mkdir(path.join(CACHE,'frames')),key+'.png')
  if(!fs.existsSync(out))pending.push({kind:'baseline',t,size,out,lens:writeBin('lens',lens),gear:writeBin('gear',gear),
    dials:writeBin('dials',dials),trace,gas:r.gas,plume:r.plume,preroll:'collect='+(r.timing.lead+Math.round(96*t)-1)})
  return out
}
// Dials, 272 rows: the embers rows 0-264, row 265 the bulb fill, rows 266-271 the lab's glow curve, signal, glow mix, one-flash and refractory settings.
function dials272(r) {
  const d=new Float32Array(272*4)
  d.set(embStudy().dials(r.timing,r.look))
  const set=r.camSettings??R2.FILM
  if(set.station)d.set(set.station,265*4)
  d.set(lab.dials(r.labState).subarray(266*4),266*4)
  return d
}
// Metal inserts freeze at the cut. The bridge and feed own their clock,
// mesh and draw order in the insert study. Both graphs use the same sky IDs.
let insertsMod=null
const inserts=()=>insertsMod??=require('../inserts/inserts.cjs')
function frameInsert(r,shotName,i,size='1200x520',camera) {
  const I=inserts(), shot=I.plan.shots.find(x=>x.name===shotName)
  if(!shot)throw Error('Unknown insert '+shotName+'. Known: '+I.plan.shots.map(x=>x.name))
  const rows=I.frameRows(shot,i,camera)
  // Packing the 34-row cockpit into the old 20-row insert table loses
  // the canopy and the sky orientation, as well as the separate Extra mesh.
  if(shot.graph==='extras') {
    rows[72]=r.starsIdx; rows[76]=r.planetId
    I.sourceHash.value??=I.sourceHash()
    const job=I.job(rows,I.frameTime(shot,i),size,I.graphOf(shot).file,0,I.extraSpec(shot))
    if(!fs.existsSync(job.png))pending.push({kind:'extras',job})
    return job.png
  }
  const lens=new Float32Array(80); lens.set(rows); lens[72]=r.starsIdx; lens[76]=r.planetId
  const t=I.plan.time, gear=rig.gearRows(0), dials=dials272(r), trace=embStudy().traceFor(r.timing)
  const key=sha(sourceHash(),'insert',dials,lens,gear,fs.readFileSync(trace),r.gas,r.plume,String(t),size)
  const out=path.join(mkdir(path.join(CACHE,'frames')),key+'.png')
  if(!fs.existsSync(out))pending.push({kind:'baseline',graph:'inserts.loft',t,size,out,lens:writeBin('lens',lens),gear:writeBin('gear',gear),
    dials:writeBin('dials',dials),trace,gas:r.gas,plume:r.plume,preroll:'collect='+(r.timing.lead+Math.round(96*t)-1)})
  return out
}
// The optional fifth insert: the camera study's round 3 `close` framing (a side view between two arms, clear glass, bigger
// embers), its first 2.5 s, shifted to start at the cut and run live: the swarm and the glass keep going from the cut time.
const FIFTH={seconds:2.5}
function fifthRun(r) {
  const T0=inserts().plan.time, close=camPaths.paths.find(p=>p.name==='close')
  const p={kind:'side',name:'insert-close',join:[1e3,1e3+1],keys:close.keys.slice(0,3).map(k=>[k[0]+T0,...k.slice(1)])}
  const set=Object.freeze({...R2.FILM,...R2.S.clearBold,...R2.S.embers,station:null})
  return {...r,cam:camStudy().camera(p),camSettings:set,T0}
}
// The original film through fitted-native.cjs, for comparison.
function nativeFrame(t,size='1200x520') {
  const key=sha('native',sourceHash(),String(t),size)
  const out=path.join(mkdir(path.join(CACHE,'native')),key+'.png')
  if(!fs.existsSync(out))pending.push({kind:'native',t,size,out})
  return out
}
function runBatch(file) {
  const jobs=JSON.parse(fs.readFileSync(file,'utf8'))
  const {prepare,dir}=require('../../orbital_burn/fitted-assets.cjs')
  const {hashes}=prepare()
  mkdir(path.join(here,'gen'))
  for(const [i,job] of jobs.entries()) {
    if(job.kind==='extras') {
      inserts().renderJob(job.job)
      continue
    }
    if(job.kind==='cmd') { // a study's own batch or worker, run in this slot for check 2
      execFileSync(job.argv[0],job.argv.slice(1),{stdio:['ignore','ignore','inherit'],env:{...process.env,...job.env}})
      process.stdout.write(`\r${path.basename(file)} ${i+1}/${jobs.length}`)
      continue
    }
    if(job.kind==='native')
      execFileSync('node',['scenes/orbital_burn/fitted-native.cjs','Flight',String(job.t),job.size,job.out+'.tmp.png'],{stdio:['ignore','ignore','inherit']})
    else {
      fs.writeFileSync(path.join(here,'gen/gas.wgsl'),job.gas)
      fs.writeFileSync(path.join(here,'gen/plume.wgsl'),job.plume)
      const args=['render','scenes/serenity_studies/baseline/'+(job.graph||'fitted.loft'),'--size',job.size,'--time',String(job.t),'--out',job.out+'.tmp.png',
        '--table','Dials='+job.dials,'--table','Trace='+job.trace,'--table','Lens='+job.lens,'--table','Gear='+job.gear,'--preroll',job.preroll]
      for(const k of Object.keys(hashes))args.push('--table',k+'='+dir+'/'+k+'.bin')
      const t0=Date.now()
      execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
      fs.appendFileSync(path.join(CACHE,'timings.jsonl'),JSON.stringify({t:job.t,size:job.size,ms:Date.now()-t0})+'\n')
    }
    fs.renameSync(job.out+'.tmp.png',job.out)
    process.stdout.write(`\r${path.basename(file)} ${i+1}/${jobs.length}`)
  }
  process.stdout.write('\n')
}
// Run every pending render, at most BATCH frames per GPU slot. Call once all frames are requested.
function flush(label='batch') {
  mkdir(path.join(CACHE,'batches'))
  // Validate the graph and every shader before waiting in the GPU queue (the queue can be long, `loft check` takes a second).
  const first=pending.find(j=>j.kind==='baseline')
  if(first) {
    mkdir(path.join(here,'gen')); fs.writeFileSync(path.join(here,'gen/gas.wgsl'),first.gas); fs.writeFileSync(path.join(here,'gen/plume.wgsl'),first.plume)
    execFileSync(LOFT,['check','scenes/serenity_studies/baseline/fitted.loft'],{stdio:['ignore','ignore','inherit']})
  }
  while(pending.length) {
    const jobs=pending.splice(0,BATCH)
    const file=path.join(CACHE,'batches',label+'-'+sha(JSON.stringify(jobs))+'.json')
    fs.writeFileSync(file,JSON.stringify(jobs))
    console.log(`${label}: ${jobs.length} renders`)
    execFileSync(AGENT_BUILD,['--gpu-share','--mem','1','--max-wait','180','node',__filename,'--batch',file],{stdio:'inherit'})
  }
}
const rgbaHash=f=>sha(execFileSync('ffmpeg',['-v','error','-i',f,'-f','rawvideo','-pix_fmt','rgba','-'],{maxBuffer:1<<28}))
function encodeClip(name,frames,fps=24,dir=path.join(OUT,'clips')) {
  const out=path.join(mkdir(dir),name+'.mp4'), stamp=out+'.key', key=sha(...frames,String(fps))
  if(fs.existsSync(out)&&fs.existsSync(stamp)&&fs.readFileSync(stamp,'utf8')===key)return out
  const list=path.join(mkdir(CACHE),name+'.txt')
  fs.writeFileSync(list,frames.map(f=>`file '${f}'\nduration ${1/fps}`).join('\n')+`\nfile '${frames.at(-1)}'\n`)
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',list,'-r',String(fps),'-c:v','libsvtav1','-preset','10','-crf','42','-pix_fmt','yuv420p',out],{env:{...process.env,SVT_LOG:'1'}})
  fs.writeFileSync(stamp,key)
  return out
}

// ---- command line ---------------------------------------------------------------------------------
function opt(rest,name,def) {const i=rest.indexOf(name);if(i<0)return def;return rest.splice(i,2)[1]}
function main(argv) {
  if(argv[0]==='--batch')return runBatch(argv[1])
  const cmd=argv[0], {over,rest}=parseOverrides(argv.slice(1))
  const size=opt(rest,'--size','1200x520'), fps=Number(opt(rest,'--fps','24')), name=opt(rest,'--name',null)
  const r=resolve(over)
  if(cmd==='picks') {
    console.log(JSON.stringify({names:r.names,timing:r.timing,look:r.look,rejoin:r.rejoin,starsIdx:r.starsIdx,planetId:r.planetId},null,1))
  } else if(cmd==='still') {
    const times=rest.map(Number)
    if(!times.length||times.some(t=>!(t>=0&&t<=18)))throw Error('still wants times in 0..18')
    const files=times.map(t=>frame(r,t,size)); flush('still')
    for(const [i,t] of times.entries()) {
      const o=path.join(mkdir(path.join(OUT,'stills')),`${name||label(over)}-${t}.png`)
      fs.copyFileSync(files[i],o); console.log(o)
    }
  } else if(cmd==='clip') {
    const [t0,t1]=rest.map(Number)
    if(!(t0>=0&&t1>t0&&t1<=18))throw Error('clip wants t0 t1 within 0..18')
    const times=Array.from({length:Math.round((t1-t0)*fps)},(_,i)=>t0+i/fps)
    const files=times.map(t=>frame(r,t,size)); flush('clip')
    console.log(encodeClip(name||`${label(over)}-${t0}-${t1}`,files,fps))
  } else throw Error('Usage: render.cjs still|clip|picks ... [--pick row=name] [--original] [--size WxH] [--name N]')
}
module.exports={frameInsert,fifthRun,FIFTH,inserts,camStudy,embStudy,resolve,chosen,frame,nativeFrame,flush,rgbaHash,encodeClip,label,parseOverrides,picks,known,OUT,CACHE,mkdir,sha,pending,SPANS}
if(require.main===module)main(process.argv.slice(2))

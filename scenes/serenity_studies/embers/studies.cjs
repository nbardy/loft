#!/usr/bin/env node
// One command for the whole ember study. Run from anywhere, on the CPU:
//   node scenes/serenity_studies/embers/studies.cjs            render what changed, rebuild the page
//   node scenes/serenity_studies/embers/studies.cjs slow-small  only these variants (then the page)
//   node scenes/serenity_studies/embers/studies.cjs census [NAME...]   neighbour counts against radius
//   node scenes/serenity_studies/embers/studies.cjs match      variant 0 against the original renderer
//   node scenes/serenity_studies/embers/studies.cjs still NAME 2.5 10.25   single frames of one variant
// Each GPU batch (one variant) runs under `agent-build --gpu-share`. Frames are
// cached by the hash of every input, so a rerun renders only what changed.
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const rig=require('../../orbital_burn/fitted-lens.js')()
const {variants,ORIGINAL,FILM,validate,LOOK_TIMING_NAME,PAGES}=require('./variants.js')
const OUT=process.env.STUDY_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/embers')
// A page may set its own title, intro and still times (by output folder).
const PAGE=PAGES[path.basename(OUT)]??{}
const CACHE=path.join(OUT,'.cache')
const LOFT=path.resolve(process.env.LOFT||'target/lab/loft')
// Round 1's folder: the source of the copied reference clips (read only).
const ROUND1=path.join(os.homedir(),'git/loft/out/serenity-studies/embers')
const AGENT_BUILD=path.join(os.homedir(),'.local/bin/agent-build')
const rel=f=>'scenes/serenity_studies/embers/'+f
const read=f=>fs.readFileSync(path.join(here,f))
const sha=(...parts)=>{const h=createHash('sha256');for(const p of parts)h.update(typeof p==='string'?p:Buffer.from(p.buffer?p.buffer:p,p.byteOffset||0,p.byteLength));return h.digest('hex').slice(0,24)}
const mkdir=d=>{fs.mkdirSync(d,{recursive:true});return d}

// Look 0 never runs looks.wgsl, the probe never runs the film graph.
const SWARM=['swarm.loft','swarm.wgsl']
const FILM_SOURCES=[...SWARM,'fitted.loft','fitted_scene.loft','motes.wgsl']
const sourceHash=files=>sha(...files.map(f=>f+'\0'),...files.map(read))

// ---- dials -----------------------------------------------------------------
const smooth=(a,b,x)=>{const u=Math.max(0,Math.min(1,(x-a)/(b-a)));return u*u*(3-2*u)}
const filmStretch=speed=>Math.min(1.65-.15*smooth(.32,.4,speed),.8/speed)
function dials(timing,look) {
  const d=new Float32Array(265*4)
  d.set(rig.dials(timing))
  d[6]=timing.lead
  d.set([timing.stretch??filmStretch(timing.speed),timing.cap,timing.quantum,timing.linger],261*4)
  d.set([0,1,2,3].map(k=>timing.cues[k]??-1),262*4)
  d.set(timing.pin===null?[1e4,1,ORIGINAL.lead-1,0]:[timing.pin,timing.pinRamp,ORIGINAL.lead-1,0],263*4)
  d.set([look,timing.edge??0,timing.pilot??0,0],264*4)
  return d
}
const ticksAt=(timing,t)=>timing.lead+Math.round(96*t)

// ---- batch mode (inside agent-build) -----------------------------------------
function runBatch(file) {
  const jobs=JSON.parse(fs.readFileSync(file,'utf8'))
  const {prepare,dir}=require('../../orbital_burn/fitted-assets.cjs')
  const {hashes}=prepare()
  const tmp=mkdir(path.join(CACHE,'tables',path.basename(file,'.json')))
  for(const [i,job] of jobs.entries()) {
    const args=['render',job.graph,'--size',job.size,'--time',String(job.t),'--out',job.out+'.tmp.png',
      '--table','Dials='+job.dials,'--table','Trace='+job.trace,'--preroll',job.preroll]
    if(job.graph.endsWith('fitted.loft')) {
      const pose=rig.pose('Flight',job.t)
      pose.pass=0; pose.local=0
      const [w,h]=job.size.split('x').map(Number)
      fs.writeFileSync(tmp+'/Lens.bin',rig.pack(pose,w,h))
      fs.writeFileSync(tmp+'/Gear.bin',rig.gearRows(pose.fold))
      args.push('--table','Lens='+tmp+'/Lens.bin','--table','Gear='+tmp+'/Gear.bin')
      for(const key of Object.keys(hashes))args.push('--table',key+'='+dir+'/'+key+'.bin')
    }
    const t0=Date.now()
    execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
    fs.renameSync(job.out+'.tmp.png',job.out)
    // Wall time per frame, contended: a rough cost of a look, not a benchmark.
    fs.appendFileSync(path.join(CACHE,'timings.jsonl'),JSON.stringify({look:job.look,t:job.t,size:job.size,ms:Date.now()-t0})+'\n')
    process.stdout.write(`\r${path.basename(file)} ${i+1}/${jobs.length}`)
  }
  process.stdout.write('\n')
}

// ---- jobs --------------------------------------------------------------------
const pending=[]
function frame(timing,look,t,size='1200x520') {
  const d=dials(timing,look)
  const trace=traceFor(timing)
  const files=look===0?FILM_SOURCES:[...FILM_SOURCES,'looks.wgsl']
  const key=sha(sourceHash(files),d,fs.readFileSync(trace),String(t),size)
  const out=path.join(mkdir(path.join(CACHE,'frames')),key+'.png')
  if(!fs.existsSync(out))pending.push({graph:rel('fitted.loft'),look,size,t,out,dials:writeBin('dials',d),trace,
    preroll:'collect='+(ticksAt(timing,t)-1)})
  return out
}
function writeBin(kind,data) {
  const f=path.join(mkdir(path.join(CACHE,kind)),sha(data)+'.bin')
  if(!fs.existsSync(f))fs.writeFileSync(f,data)
  return f
}
// The probe runs the swarm alone and records 2048 ticks.
function probe(timing) {
  const d=dials(timing,0)
  const trace=traceFor(timing)
  const key=sha(sourceHash([...SWARM,'probe.loft','probe.wgsl','probe-show.wgsl']),d,fs.readFileSync(trace))
  const out=path.join(mkdir(path.join(CACHE,'probes')),key+'.png')
  if(!fs.existsSync(out))pending.push({graph:rel('probe.loft'),size:'2048x96',t:0,out,dials:writeBin('dials',d),trace,
    preroll:'record='+(2047-1)})
  return out
}
function flush(label) {
  if(!pending.length)return
  const jobs=pending.splice(0)
  const file=path.join(mkdir(path.join(CACHE,'batches')),label+'-'+sha(JSON.stringify(jobs))+'.json')
  fs.writeFileSync(file,JSON.stringify(jobs))
  console.log(`${label}: ${jobs.length} renders`)
  // About a second a frame; a long batch declares its time instead of
  // being stopped at the class limit.
  const minutes=Math.ceil(jobs.length*1.6/60)+3
  const hold=minutes>10?['--max-minutes',String(minutes),'one study batch']:[]
  execFileSync(AGENT_BUILD,['--gpu-share','--mem','1','--max-wait','90',...hold,'node',__filename,'--batch',file],{stdio:'inherit'})
}

// Decode a probe image: two RGB pixels per 32-bit word.
function words(png) {
  const raw=execFileSync('ffmpeg',['-v','error','-i',png,'-f','rawvideo','-pix_fmt','rgb24','-'],{maxBuffer:1<<26})
  const n=raw.length/6, w=new Uint32Array(n)
  for(let k=0;k<n;k++)w[k]=(raw[6*k]|raw[6*k+1]<<8|raw[6*k+2]<<16|raw[6*k+3]<<24)>>>0
  return w
}
const FIELDS=['pressure','light','charge','hinge','hingeSpeed','heat','opening','live','alignment','fire','glow','births']
const INTS=new Set(['live','fire','births'])
function decodeProbe(png,timing) {
  const w=words(png), f=new Float32Array(w.buffer)
  const rows=2047, series={}
  for(const [i,name] of FIELDS.entries())series[name]=Array.from({length:rows},(_,r)=>INTS.has(name)?w[32*r+i]:f[32*r+i])
  const rings=Array.from({length:rows},(_,r)=>Array.from(f.subarray(32*r+12,32*r+32)))
  const flies=[]
  for(let i=0;i<3072;i++){const b=2048*32+6*i;if(w[b+5])flies.push([f[b],f[b+1],f[b+2],f[b+3],f[b+4],w[b+5]])}
  // Row r holds tick r+1, film time (r+1-lead)/96.
  return {lead:timing.lead,series,rings,flies,words:w}
}

// The original drive, exact to the bit, for pinning. Rows start at tick 1.
// A variant that was not asked for must not start a render to find its
// trace; it is left off the page instead (Unrendered).
class Unrendered extends Error {}
let rendering=true
let originalTrace=null
function traceFor(timing) {
  if(timing.pin===null)return writeBin('trace',new Float32Array(8))
  if(!originalTrace) {
    const png=probe(ORIGINAL)
    if(!rendering&&!fs.existsSync(png))throw new Unrendered()
    flush('probe-original')
    const {words:w}=decodeProbe(png,ORIGINAL)
    const t=new Float32Array(2048*8), f=new Float32Array(w.buffer)
    for(let r=0;r<2047;r++)t.set([f[32*r],f[32*r+1],f[32*r+2],f[32*r+3],f[32*r+4]],8*r)
    originalTrace=writeBin('trace',t)
  }
  return originalTrace
}

// ---- variant kinds: one handler each ------------------------------------------
const STRIP=[.5,1,1.5,2,2.5,3,3.5,4,4.5]
const clipTimes=(a,b)=>Array.from({length:Math.round((b-a)*24)},(_,i)=>a+i/24)
const handlers={
  timing(v) {
    return {probe:probe(v.timing),clip:clipTimes(0,5).map(t=>frame(v.timing,0,t)),strip:STRIP}
  },
  look(v) {
    const stills=Object.fromEntries((v.stills??FILM.stills).map(t=>[t,frame(v.timing,v.look,t)]))
    return {clip:clipTimes(0,5).map(t=>frame(v.timing,v.look,t)),stills}
  },
  // A round 1 look shown as a reference: its clip is copied, its stills are
  // read from round 1's cache. Round 1's own page has no references.
  // `study` names a sibling output folder (default: round 1's embers). A
  // timing variant there has a clip but no stills.
  ref(v) {
    const src=v.study?path.join(path.dirname(ROUND1),v.study):ROUND1
    // Like a render: copied when named, kept on the page once copied.
    if(path.resolve(OUT)===src||!rendering&&!fs.existsSync(path.join(OUT,'clips',v.name+'.mp4')))throw new Unrendered()
    const r=JSON.parse(fs.readFileSync(path.join(src,'manifest.json'),'utf8')).variants.find(x=>x.name===v.from)
    if(!r||!r.clip)throw Error(`${v.name}: ${src} has no rendered ${v.from}`)
    return {copy:r.clip,stills:r.stills??{},clip:[]}
  },
  pick(v) {
    return {probe:probe(v.timing),clip:clipTimes(0,8).map(t=>frame(v.timing,v.look,t))}
  },
}
function plan(v) {
  const handler=handlers[v.kind]
  if(!handler)throw Error(`Unknown variant kind ${v.kind} in ${v.name}`)
  return handler(v)
}

// ---- clips, probes and the page ----------------------------------------------
function encodeClip(name,frames) {
  const out=path.join(mkdir(path.join(OUT,'clips')),name+'.mp4')
  const stamp=out+'.key', key=sha(...frames)
  if(fs.existsSync(out)&&fs.existsSync(stamp)&&fs.readFileSync(stamp,'utf8')===key)return out
  const list=path.join(CACHE,name+'.txt')
  fs.writeFileSync(list,frames.map(f=>`file '${f}'\nduration ${1/24}`).join('\n')+`\nfile '${frames.at(-1)}'\n`)
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',list,'-r','24','-c:v','libsvtav1',
    '-preset','10','-crf','42','-pix_fmt','yuv420p',out],{env:{...process.env,SVT_LOG:'1'}})
  fs.writeFileSync(stamp,key)
  return out
}

function census(names) {
  const chosen=(names.length?names:['original']).map(name=>{
    const v=variants.find(x=>x.name===name)
    if(!v)throw Error('Unknown variant '+name)
    return validate(v)
  })
  const times=names.length?[1,4]:[.5,1,2,3,4]
  const jobs=chosen.flatMap(v=>times.map(t=>({v,t,png:probeAt(v.timing,t)})))
  flush('census')
  const rows=jobs.map(({v,t,png})=>({name:v.name,radius:v.timing.radius,t,flies:decodeProbe(png,v.timing).flies}))
  fs.writeFileSync(path.join(mkdir(OUT),'census.json'),JSON.stringify(rows))
  execFileSync('uv',['run','-q','--with','numpy','python',path.join(here,'compose.py'),'census',path.join(OUT,'census.json')],{stdio:'inherit'})
}
// A probe that stops at film time t, for fly positions at that instant.
function probeAt(timing,t) {
  const d=dials(timing,0), trace=traceFor(timing)
  const key=sha(sourceHash([...SWARM,'probe.loft','probe.wgsl','probe-show.wgsl']),d,fs.readFileSync(trace),'at'+t)
  const out=path.join(mkdir(path.join(CACHE,'probes')),key+'.png')
  if(!fs.existsSync(out))pending.push({graph:rel('probe.loft'),size:'2048x96',t:0,out,dials:writeBin('dials',d),trace,
    preroll:'record='+(ticksAt(timing,t)-1)})
  return out
}

// Variant 0 through the fork must equal the original renderer, pixel for pixel.
function match(times=[2,5.6,10.25]) {
  const forks=times.map(t=>frame(ORIGINAL,0,t))
  flush('match')
  const rgba=f=>sha(execFileSync('ffmpeg',['-v','error','-i',f,'-f','rawvideo','-pix_fmt','rgba','-'],{maxBuffer:1<<26}))
  const rows=times.map((t,i)=>{
    const ref=path.join(mkdir(path.join(CACHE,'reference')),`native-${t}.png`)
    if(!fs.existsSync(ref))execFileSync(AGENT_BUILD,['--gpu-share','--mem','1','--max-wait','90','node','scenes/orbital_burn/fitted-native.cjs',
      'Flight',String(t),'1200x520',ref],{stdio:'inherit'})
    return {t,fork:rgba(forks[i]),original:rgba(ref)}
  })
  for(const r of rows)r.equal=r.fork===r.original
  fs.writeFileSync(path.join(mkdir(OUT),'match.json'),JSON.stringify(rows,null,1))
  console.table(rows)
  if(!rows.every(r=>r.equal))process.exitCode=1
}

// Single frames of some variants, in one batch: still NAME[,NAME...] T...
// Single frames: still NAME[,NAME...] T... [--size WxH]. A larger size gives
// the looks more pixels per ember (the close-ups).
function still(names,args) {
  const at=args.indexOf('--size')
  const size=at<0?'1200x520':args[at+1]
  const times=args.filter((_,i)=>at<0||i<at||i>at+1).map(Number)
  const chosen=names.split(',').map(name=>{
    const v=variants.find(x=>x.name===name)
    if(!v)throw Error('Unknown variant '+name)
    return validate(v)
  })
  const frames=chosen.flatMap(v=>times.map(t=>[v.name,t,frame(v.timing,v.look??0,t,size)]))
  flush('still')
  for(const [name,t,f] of frames) {
    const out=path.join(mkdir(path.join(OUT,'stills')),`${name}-${t}${size==='1200x520'?'':'-'+size}.png`)
    fs.copyFileSync(f,out)
    console.log(out)
  }
}

function main(argv) {
  if(argv[0]==='--batch')return runBatch(argv[1])
  if(argv[0]==='census')return census(argv.slice(1))
  if(argv[0]==='match')return match()
  if(argv[0]==='still')return still(argv[1],argv.slice(2))
  for(const v of variants)validate(v)
  const chosen=argv.length?variants.filter(v=>argv.includes(v.name)):variants
  for(const name of argv)if(!variants.some(v=>v.name===name))throw Error('Unknown variant '+name)
  const manifest={out:OUT,strip:STRIP,stills:PAGE.stills??FILM.stills,lookTiming:PAGE.lookTiming??LOOK_TIMING_NAME,
    title:PAGE.title,intro:PAGE.intro,variants:[]}
  // ONE_BATCH=1 renders every named variant in one GPU job, then builds the page.
  if(process.env.ONE_BATCH) {
    for(const v of chosen) {rendering=true; plan(v)}
    flush('batch')
  }
  for(const v of variants) {
    rendering=chosen.includes(v)
    let p
    try{p=plan(v)}catch(e){if(!(e instanceof Unrendered))throw e;pending.length=0;continue}
    if(rendering)flush(v.name)
    else pending.length=0
    const entry={name:v.name,kind:v.kind,line:v.line,look:v.look??0,timing:v.timing}
    if(p.copy) {
      entry.clip=path.join(mkdir(path.join(OUT,'clips')),v.name+'.mp4')
      if(rendering)fs.copyFileSync(p.copy,entry.clip)
      entry.frames={copied:p.copy}
    }
    if(p.probe&&fs.existsSync(p.probe)) {
      const probed=decodeProbe(p.probe,v.timing)
      delete probed.words; delete probed.flies
      entry.probe=path.join(mkdir(path.join(CACHE,'series')),v.name+'.json')
      fs.writeFileSync(entry.probe,JSON.stringify(probed))
    }
    // A copied reference has no frames of its own; it is not encoded.
    if(!p.copy) {
      if(p.clip.every(f=>fs.existsSync(f)))entry.clip=encodeClip(v.name,p.clip)
      entry.frames=Object.fromEntries(p.clip.map((f,i)=>[(i/24).toFixed(4),f]).filter(([,f])=>fs.existsSync(f)))
    }
    if(p.stills)entry.stills=Object.fromEntries(Object.entries(p.stills).filter(([,f])=>fs.existsSync(f)))
    manifest.variants.push(entry)
  }
  fs.writeFileSync(path.join(OUT,'manifest.json'),JSON.stringify(manifest,null,1))
  execFileSync('uv',['run','-q','--with','numpy','--with','pillow','python',path.join(here,'compose.py'),'page',path.join(OUT,'manifest.json')],{stdio:'inherit'})
}
main(process.argv.slice(2))

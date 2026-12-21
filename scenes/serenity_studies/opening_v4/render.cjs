#!/usr/bin/env node
// Opening v4 runner (0-5 s Inner Engine Start on top of Baseline v3).
// Wraps Baseline v3's resolved picks (spread=rim, timing=original, glow=owner-snap,
// signal=film, look=fizzle, camera=original, jet=final-tamed, planet=iss-night,
// sky=starlight-v4, drive=rejoin) without touching scenes/orbital_burn/ or
// scenes/serenity_studies/baseline/.
//
// Usage:
//   node scenes/serenity_studies/opening_v4/render.cjs sparks [stills|clip]
//   node scenes/serenity_studies/opening_v4/render.cjs validate
//   node scenes/serenity_studies/opening_v4/render.cjs stills [v3|v4|both] [0.9 2.0 3.2 4.2] [--size 1200x520] [--tag v4]
//   node scenes/serenity_studies/opening_v4/render.cjs clips [v3|v4|both] [--size 1200x520] [--fps 24]
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')

const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)

const OUT=process.env.OPENING_V4_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/opening-v4')
const CACHE=path.join(OUT,'.cache')
const LOFT=path.resolve(process.env.LOFT||'target/lab/loft')
const NAGA=process.env.NAGA||path.join(os.homedir(),'.cargo/bin/naga')
const AGENT_BUILD=path.join(os.homedir(),'.local/bin/agent-build')
const BATCH=Number(process.env.OPENING_V4_BATCH||55)

const sha=(...parts)=>{
  const h=createHash('sha256')
  for(const p of parts)h.update(typeof p==='string'?p:Buffer.from(p.buffer?p.buffer:p,p.byteOffset||0,p.byteLength))
  return h.digest('hex').slice(0,24)
}
const mkdir=d=>{fs.mkdirSync(d,{recursive:true});return d}

// Reuse baseline's exact pick resolver, rig, and lab/embers table builders (read-only).
const baseline=require('../baseline/render.cjs')
const rig=require('../../orbital_burn/fitted-lens.js')()
const R2=require('../camera/round2.js')
const lab=require('../lab/settings.js')(require('../embers/variants.js'))

function dials272(r) {
  const d=new Float32Array(272*4)
  d.set(baseline.embStudy().dials(r.timing,r.look))
  const set=r.camSettings??R2.FILM
  if(set.station)d.set(set.station,265*4)
  d.set(lab.dials(r.labState).subarray(266*4),266*4)
  return d
}

function writeGen(r) {
  const genDir=mkdir(path.join(here,'gen'))
  fs.writeFileSync(path.join(genDir,'gas.wgsl'),r.gas)
  fs.writeFileSync(path.join(genDir,'plume.wgsl'),r.plume)
}

// Validate both loft graphs with target/lab/loft check AND standalone naga on expanded WGSL.
function validate(r) {
  writeGen(r)
  for(const g of ['fitted.loft','fitted_v3.loft']) {
    execFileSync(LOFT,['check',path.join('scenes/serenity_studies/opening_v4',g)],{stdio:'inherit'})
  }
  const tmpDir=mkdir(path.join(CACHE,'naga'))
  const read=rel=>fs.readFileSync(path.resolve(here,rel),'utf8')
  const frameHeader='struct FrameUniforms { time: f32, dt: f32, frame: u32, _pad0: u32, size: vec2u, _pad1: vec2u, camera_pos: vec4f, camera_dir: vec4f, camera_right: vec4f, camera_up: vec4f, fov: f32, aspect: f32, near: f32, far: f32 }\n@group(0) @binding(0) var<uniform> frame: FrameUniforms;\n'
  const viewSrc=read('../baseline/view.wgsl')
  const boreSrc=read('../../orbital_burn/bore.wgsl')
  const emberV4=read('ember.wgsl')
  const looksV4=read('looks.wgsl')
  const boreLightV4=read('bore-light.wgsl')
  const fittedBore=read('../../orbital_burn/fitted-bore.wgsl')
  const motesSrc=read('../camera/motes.wgsl')

  const expanded={
    'chamber-sparks.wgsl': frameHeader+read('../engine/shaders/chamber-sparks.wgsl')
      .replace('{{VIEW}}',viewSrc).replace('{{RICOCHET}}',read('../inserts/ricochet.wgsl')).replaceAll('{{SIGN}}','-1.'),
    'bore-light-v4.wgsl': frameHeader+boreLightV4.replace('{{VIEW}}',viewSrc),
    'intake-v4.wgsl': frameHeader+fittedBore
      .replace('{{VIEW}}',viewSrc)
      .replace('{{BORE}}',boreSrc.replace('{{EMBER}}',emberV4))
      .replaceAll('{{SIGN}}','-1.'),
    'motes-v4.wgsl': frameHeader+motesSrc
      .replace('{{VIEW}}',viewSrc)
      .replace('{{EMBER}}',emberV4)
      .replace('{{LOOKS}}',looksV4)
      .replaceAll('{{Z}}','DepthA')
      .replaceAll('{{SIGN}}','-1.'),
  }
  for(const [name,src] of Object.entries(expanded)) {
    const f=path.join(tmpDir,name)
    fs.writeFileSync(f,src)
    execFileSync(NAGA,[f],{stdio:'inherit'})
  }
  console.log('Validated fitted.loft, fitted_v3.loft (loft check) + 4 expanded WGSL modules (naga): 0 errors.')
}

function sourceHashFor(mode) {
  const files=[
    'scenes/serenity_studies/baseline/view.wgsl',
    'scenes/serenity_studies/baseline/sky.wgsl',
    'scenes/serenity_studies/baseline/limb.wgsl',
    'scenes/serenity_studies/planet/planet-study.wgsl',
    'stdlib/planet/continuum_surface.wgsl',
    'stdlib/planet/clouds_volumetric.wgsl',
    'stdlib/planet/atmosphere_limb.wgsl',
    'stdlib/planet/orbit.wgsl',
    'scenes/serenity_studies/camera/motes.wgsl',
    'scenes/serenity_studies/lab/swarm.wgsl',
    'scenes/orbital_burn/bore.wgsl',
    'scenes/orbital_burn/fitted-bore.wgsl',
  ]
  if(mode!=='v4') {
    files.push('scenes/serenity_studies/engine/shaders/chamber-sparks.wgsl','scenes/serenity_studies/inserts/ricochet.wgsl')
    files.push(
      'scenes/serenity_studies/camera/bore-light.wgsl',
      'scenes/orbital_burn/ember.wgsl',
      'scenes/serenity_studies/embers/looks.wgsl',
      'scenes/serenity_studies/opening_v4/fitted_v3.loft',
      'scenes/serenity_studies/opening_v4/fitted_v3_scene.loft',
    )
  } else {
    files.push(
      'scenes/serenity_studies/opening_v4/bore-light.wgsl',
      'scenes/serenity_studies/opening_v4/ember.wgsl',
      'scenes/serenity_studies/opening_v4/looks.wgsl',
      'scenes/serenity_studies/opening_v4/fitted.loft',
      'scenes/serenity_studies/opening_v4/fitted_scene.loft',
    )
  }
  const st=fs.statSync(LOFT)
  return sha(mode,...files.map(f=>f+'\0'),...files.map(f=>fs.readFileSync(f)),`${LOFT}:${st.size}:${st.mtimeMs}`)
}

const pending=[]
const writeBin=(kind,data)=>{
  const f=path.join(mkdir(path.join(CACHE,kind)),sha(data)+'.bin')
  if(!fs.existsSync(f))fs.writeFileSync(f,data)
  return f
}

function queueFrame(mode,r,t,size='1200x520') {
  const [w,h]=size.split('x').map(Number)
  const pose=r.cam.pose(t); pose.pass=0; pose.local=0
  const FG=baseline.camStudy().FILM_GATES, all=[...r.cam.gates,...FG]
  const gates=t>=Math.max(...all)||t<Math.min(...all)?FG:r.cam.gates
  const packed=rig.pack(pose,w,h)
  const set=r.camSettings??R2.FILM
  const lens=new Float32Array(68); lens.set(packed); lens.set(gates,44)
  lens.set([set.gas,set.local,set.haze,0,set.size,set.gain,set.cue,set.strike],48)
  lens.set(set.arms?[...set.arms,0]:[-1,0,0,0],56)
  lens[60]=r.starsIdx; lens[64]=r.planetId
  lens[65]=Number(mode==='sparks')
  const gear=rig.gearRows(pose.fold)
  const dials=dials272(r)
  const trace=baseline.embStudy().traceFor(r.timing)
  const key=sha(sourceHashFor(mode),dials,lens,gear,fs.readFileSync(trace),r.gas,r.plume,t.toFixed(6),size)
  const out=path.join(mkdir(path.join(CACHE,'frames')),`${mode}-${key}.png`)
  if(!fs.existsSync(out)) {
    pending.push({
      mode, graph: mode==='v4'?'fitted.loft':'fitted_v3.loft',
      t, size, out,
      lens:writeBin('lens',lens), gear:writeBin('gear',gear), dials:writeBin('dials',dials),
      trace, gas:r.gas, plume:r.plume,
      preroll:'collect='+(r.timing.lead+Math.round(96*t)-1),
    })
  }
  return out
}

function runBatch(file) {
  const jobs=JSON.parse(fs.readFileSync(file,'utf8'))
  const {prepare,dir}=require('../../orbital_burn/fitted-assets.cjs')
  const {hashes}=prepare()
  const genDir=mkdir(path.join(here,'gen'))
  for(const [i,job] of jobs.entries()) {
    fs.writeFileSync(path.join(genDir,'gas.wgsl'),job.gas)
    fs.writeFileSync(path.join(genDir,'plume.wgsl'),job.plume)
    const args=[
      'render',path.join('scenes/serenity_studies/opening_v4',job.graph),
      '--size',job.size,'--time',String(job.t),'--out',job.out+'.tmp.png',
      '--table','Dials='+job.dials,'--table','Trace='+job.trace,
      '--table','Lens='+job.lens,'--table','Gear='+job.gear,'--preroll',job.preroll,
    ]
    for(const k of Object.keys(hashes))args.push('--table',k+'='+dir+'/'+k+'.bin')
    const t0=Date.now()
    execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
    fs.appendFileSync(path.join(CACHE,'timings.jsonl'),JSON.stringify({mode:job.mode,t:job.t,size:job.size,ms:Date.now()-t0})+'\n')
    fs.renameSync(job.out+'.tmp.png',job.out)
    process.stdout.write(`\r${path.basename(file)} ${i+1}/${jobs.length} (${job.mode} t=${job.t.toFixed(2)}s)`)
  }
  process.stdout.write('\n')
}

function flush(r,label='batch') {
  if(!pending.length)return
  validate(r)
  mkdir(path.join(CACHE,'batches'))
  while(pending.length) {
    const jobs=pending.splice(0,BATCH)
    const file=path.join(CACHE,'batches',label+'-'+sha(JSON.stringify(jobs))+'.json')
    fs.writeFileSync(file,JSON.stringify(jobs))
    console.log(`${label}: ${jobs.length} GPU renders via agent-build --gpu-burst`)
    const minutes=jobs.length<=4?'3':'5'
    execFileSync(AGENT_BUILD,['--gpu-burst','--gpu-util','40','--cpu-cores','1','--mem','1','--max-wait','90','--max-minutes',minutes,`opening_v4 ${label}`,'node',__filename,'--batch',file],{stdio:'inherit'})
  }
}

function encodeMp4(outPath,frames,fps=24) {
  const stamp=outPath+'.key', key=sha(...frames,String(fps))
  if(fs.existsSync(outPath)&&fs.existsSync(stamp)&&fs.readFileSync(stamp,'utf8')===key)return outPath
  mkdir(path.dirname(outPath))
  const list=path.join(mkdir(CACHE),path.basename(outPath)+'.txt')
  fs.writeFileSync(list,frames.map(f=>`file '${f}'\nduration ${1/fps}`).join('\n')+`\nfile '${frames.at(-1)}'\n`)
  // Use H.264 high-quality yuv420p (universal playback in browsers, QuickTime, review hubs)
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',list,'-r',String(fps),
    '-c:v','libx264','-preset','medium','-crf','18','-pix_fmt','yuv420p','-movflags','+faststart',outPath],{stdio:'inherit'})
  fs.writeFileSync(stamp,key)
  return outPath
}

function opt(rest,name,def) {
  const i=rest.indexOf(name)
  if(i<0)return def
  return rest.splice(i,2)[1]
}

function main(argv) {
  if(argv[0]==='--batch')return runBatch(argv[1])
  const cmd=argv[0]||'stills'
  const rest=argv.slice(1)
  const size=opt(rest,'--size','1200x520')
  const fps=Number(opt(rest,'--fps','24'))
  const tag=opt(rest,'--tag',null)
  const r=baseline.resolve({})

  if(cmd==='sparks') {
    const dest=mkdir(process.env.ASTRA_OUT||path.resolve(OUT,'../astra-v4'))
    if(rest[0]==='clip') {
      const frames=Array.from({length:60},(_,i)=>queueFrame('sparks',r,(i+18)/24))
      flush(r,'sparks')
      // The concat image demuxer defaults to 25 Hz. Stream the PNGs at
      // exactly 24 Hz so each shutter sample yields one decoded frame.
      const file=path.join(dest,'engine-sparks-v4.mp4')
      execFileSync('ffmpeg',['-v','error','-y','-f','image2pipe','-framerate','24','-i','-',
        '-c:v','libx264','-threads','2','-crf','16','-pix_fmt','yuv420p','-movflags','+faststart',file],
        {input:Buffer.concat(frames.map(f=>fs.readFileSync(f)))})
      return
    }
    if(rest.length && rest[0]!=='stills') throw Error('Expected sparks [stills|clip]')
    const dir=mkdir(path.join(dest,'stills'))
    // Submit both matched pairs together so a busy GPU queue cannot split the review.
    const pairs=[['early',.9],['peak',2]].map(([id,t])=>({
      prefix:path.join(dir,'engine-sparks-'+id),
      before:queueFrame('v3',r,t), after:queueFrame('sparks',r,t),
    }))
    flush(r,'sparks-stills')
    for(const {prefix,before,after} of pairs) {
      fs.copyFileSync(before,prefix+'-before.png')
      fs.copyFileSync(after,prefix+'-v4.png')
    }
    return
  }
  if(cmd==='validate') {
    validate(r)
    return
  }
  if(cmd==='stills') {
    const modeArg=(rest[0]==='v3'||rest[0]==='v4'||rest[0]==='both')?rest.shift():'both'
    const times=rest.length?rest.map(Number):[0.9,2.0,3.2,4.2]
    const modes=modeArg==='both'?['v3','v4']:[modeArg]
    const planned=[]
    for(const mode of modes) {
      for(const t of times) {
        planned.push({mode,t,src:queueFrame(mode,r,t,size)})
      }
    }
    flush(r,'stills-'+modeArg)
    const stillsDir=mkdir(path.join(OUT,'stills'))
    for(const item of planned) {
      const prefix=tag&&item.mode==='v4'?tag:item.mode
      const dst=path.join(stillsDir,`${prefix}-${item.t.toFixed(1)}s.png`)
      fs.copyFileSync(item.src,dst)
      console.log(dst)
    }
    return
  }
  if(cmd==='clips') {
    const modeArg=(rest[0]==='v3'||rest[0]==='v4'||rest[0]==='both')?rest.shift():'both'
    const modes=modeArg==='both'?['v3','v4']:[modeArg]
    const nFrames=Math.round(5.0*fps)
    const times=Array.from({length:nFrames},(_,i)=>i/fps)
    const perMode={}
    for(const mode of modes) {
      perMode[mode]=times.map(t=>queueFrame(mode,r,t,size))
    }
    flush(r,'clips-'+modeArg)
    for(const mode of modes) {
      const outFile=path.join(OUT,mode==='v3'?'opening-v3-before.mp4':'opening-v4-nailed.mp4')
      encodeMp4(outFile,perMode[mode],fps)
      console.log(outFile)
    }
    return
  }
  throw Error('Usage: render.cjs validate | sparks [stills|clip] | stills [v3|v4|both] [times...] | clips [v3|v4|both]')
}

if(require.main===module)main(process.argv.slice(2))

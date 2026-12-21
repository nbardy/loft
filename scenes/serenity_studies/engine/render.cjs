#!/usr/bin/env node
// The engine study: the bulb's shape, its feed tubes and a relief vent, on the composed baseline with its current
// picks. A variant is a (shape, tubes, vent) triple of names from shape.js; a view is a film time or one of VIEWS.
//   node scenes/serenity_studies/engine/render.cjs bake                  bake every table the commands below need (CPU)
//   node scenes/serenity_studies/engine/render.cjs check                 today/none/none against baseline/render.cjs
//   node scenes/serenity_studies/engine/render.cjs label|shapes|tubes|clips|vent|all
//   node scenes/serenity_studies/engine/render.cjs still SHAPE TUBES VENT VIEW...   (VIEW = film seconds or a VIEWS name)
//   node scenes/serenity_studies/engine/render.cjs page
// Per job, gen/ holds a complete graph: the baseline's fitted.loft and fitted_scene.loft re-based here, the
// forked shaders of shaders/ in place of the camera study's, view.wgsl and swarm.wgsl with the shape block, and the
// draw counts of the variant's mesh. Frames are cached by the hash of every input. See README.md.
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const B=require('../baseline/render.cjs') // also chdirs to the repository root
const S=require('./shape.js')
const bake=require('./bake.cjs')
const R2=require('../camera/round2.js')
const emb=require('../embers/variants.js')
const lab=require('../lab/settings.js')(emb)
const rig=require('../../orbital_burn/fitted-lens.js')()
const here=__dirname, root=path.resolve(here,'../../..'), GEN=path.join(here,'gen'), BASE=path.resolve(here,'../baseline')
const OUT=process.env.ENGINE_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/engine')
const CACHE=path.join(OUT,'.cache')
const LOFT=process.env.LOFT||path.resolve(root,'target/lab/loft')
const AGENT_BUILD=path.join(os.homedir(),'.local/bin/agent-build')
const BATCH=Number(process.env.ENGINE_BATCH||60)
const {sha,mkdir}=B

// The study's picks: the shape and tubes the tube, clip and vent renders use. Change after looking.
const PICK={shape:'thick-ring-hero',tubes:'ring-ports',vent:'ring-leak',waists:['waist-modest','waist-bold'],cinches:['ring-cinch-soft','ring-cinch-mid','ring-cinch-tight'],thickRings:['thick-ring-soft','thick-ring-mid','thick-ring-tight','thick-ring-hero']}
// Round 1 picks, for the history section and its commands (tubes, clips).
const ROUND1={shape:'throat-bold',tubes:'few-thick',top:['throat-bold','onion']}
const FILM_TIMES=[1,3.9,5,6,7,10.25]
// Fixed cameras (the camera study's `side` path with keys held still), the world at `t`, the glass gas and arms as set.
const VIEWS={
  'side':{t:6,keys:[[-1.95,.04,-1.85],[0,0,-1.85],44],settings:{...R2.S.clearSmall,arms:[.6,1e3,1e3+1]},
    line:'From port, level with the bulb, arms held 60% open, gas through the glass at 40%.'},
  'side-closed':{t:6,keys:[[-1.95,.04,-1.85],[0,0,-1.85],44],settings:{...R2.S.clearSmall,arms:[0,1e3,1e3+1]},
    line:'The same with the arms held closed: do they still close around the bulb?'},
  'side-clear':{t:3,keys:[[-1.95,.04,-1.85],[0,0,-1.85],44],settings:{...R2.S.clearBold,arms:[.6,1e3,1e3+1]},
    line:'The side view at 3 s (the feed at its strongest) with the glass nearly clear (camera study clear-bold).'},
  'tubes-close':{t:3,keys:[[-1.25,.06,-1.70],[0,0,-1.48],32],settings:{...R2.S.clearBold,arms:[.9,1e3,1e3+1]},
    line:'Close on the hull end of the bulb at 3 s, arms 90% open, glass nearly clear: the feed tubes and their streams.'},
  'ring-whole':{t:7.4,keys:[[-.85,.95,-.95],[0,0,-1.25],42],settings:R2.FILM,
    line:'Round 2: the ring from above and to port, a little forward of it: most of the circle, the pipes running into it, embers leaving at several points.'},
  'ring-close':{t:7.4,keys:[[-.75,.18,-1.45],[-.38,.05,-1.24],30],settings:R2.FILM,
    line:'Round 2: close on a stretch of the ring on the port side, looking forward along it: the seam, the pipes going in, the leak.'},
  'three-quarter':{t:6,keys:[[-1.15,.62,-2.95],[0,0,-1.8],38],settings:{...R2.S.clearSmall,arms:[.6,1e3,1e3+1]},
    line:'Three-quarter from behind and above, arms 60% open.'},
  'vent-close':{t:7.4,keys:[[-.36,.33,-2.66],[-.24,0,-2.15],32],settings:R2.FILM,
    line:'Vent insert, close: the chimney on the neck from above and aft; embers leave across the frame.'},
  'vent-wide':{t:7.4,keys:[[-.98,.36,-2.7],[-.3,0,-2.1],34],settings:R2.FILM,
    line:'Vent insert, wide: the bulb, the neck and the vent, embers drifting off into space.'},
}

// ---- the baseline's picks, one camera per view ------------------------------------------------------------------
let base=null
const baseline=()=>base??=B.resolve({})
const camFor=new Map()
function viewRun(view) {
  const r=baseline()
  if(typeof view==='number')return {...r,clock:t=>t}
  const v=VIEWS[view]; if(!v)throw Error(`Unknown view ${view}. Known: film seconds or ${Object.keys(VIEWS).join(', ')}`)
  if(!camFor.has(view)) {
    const [eye,target,fov]=v.keys
    camFor.set(view,B.camStudy().camera({kind:'side',name:'engine-'+view,join:[1e3,1e3+1],keys:[[0,eye,target,fov,0],[1,eye,target,fov,0]]}))
  }
  return {...r,cam:camFor.get(view),camSettings:Object.freeze({...R2.FILM,...v.settings})}
}
// Dials, 269 rows, as baseline/render.cjs dials269 (not exported there).
function dials269(r) {
  const d=new Float32Array(269*4)
  d.set(B.embStudy().dials(r.timing,r.look))
  const set=r.camSettings??R2.FILM
  if(set.station)d.set(set.station,265*4)
  d.set(lab.dials(r.labState).subarray(266*4,269*4),266*4)
  return d
}
// Lens, 17 rows, as baseline/render.cjs frame().
const CLAY=4 // surface.wgsl diagnostic channel: (occlusion, sun visibility, glow), read as grey clay
function lensFor(r,t,size,clay=false) {
  const [w,h]=size.split('x').map(Number)
  const pose=r.cam.pose(t); pose.pass=clay?CLAY:0; pose.local=0
  const FG=B.camStudy().FILM_GATES, all=[...r.cam.gates,...FG]
  const gates=t>=Math.max(...all)||t<Math.min(...all)?FG:r.cam.gates
  const set=r.camSettings??R2.FILM
  const lens=new Float32Array(68); lens.set(rig.pack(pose,w,h)); lens.set(gates,44)
  lens.set([set.gas,set.local,set.haze,0,set.size,set.gain,set.cue,set.strike],48)
  lens.set(set.arms?[...set.arms,0]:[-1,0,0,0],56)
  lens[60]=r.starsIdx; lens[64]=r.planetId
  return {lens,gear:rig.gearRows(pose.fold)}
}
// Screen position of a world point in a frame's lens (view.wgsl project()).
function project(lens,p,size='1200x520') {
  const [W,H]=size.split('x').map(Number), row=k=>[lens[4*k],lens[4*k+1],lens[4*k+2]]
  const eye=row(1),right=row(2),up=row(3),fwd=row(4), q=p.map((x,i)=>x-eye[i]), dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
  const d=dot(q,fwd), x=dot(q,right)/lens[20]/d, y=dot(q,up)/lens[21]/d
  return [(x*.5+.5)*W,(.5-y*.5)*H,d]
}

// ---- gen: one complete graph per (shape, tubes, vent) -----------------------------------------------------------
const REMAP={'view.wgsl':'view.wgsl','../camera/mesh.wgsl':'../shaders/mesh.wgsl','../../orbital_burn/corona.wgsl':'../shaders/corona.wgsl',
  '../camera/gas.wgsl':'../shaders/glass-gas.wgsl','../../orbital_burn/fitted-quartz.wgsl':'../shaders/quartz.wgsl','../camera/surface.wgsl':'../shaders/surface.wgsl',
  '../camera/motes.wgsl':'../shaders/motes.wgsl','../../orbital_burn/bore.wgsl':'../shaders/bore.wgsl','gen/plume.wgsl':'plume.wgsl','gen/gas.wgsl':'jetgas.wgsl'}
function rebase(text) {
  const used=new Set()
  const out=text.replace(/"([^"]+\.wgsl)"/g,(_,p)=>{
    if(REMAP[p]){used.add(p);return `"${REMAP[p]}"`}
    return `"${path.relative(GEN,path.resolve(BASE,p))}"`
  })
  return {out,used}
}
function counted(text,a,b) {
  if(!text.includes(a))throw Error(`baseline graph no longer has ${a}; update engine/render.cjs`)
  return text.split(a).join(b)
}
const pipePass=k=>`  pass pipe_${k} reads [Lens,Vessel,Sprites,Depth${k.toUpperCase()}] writes [Plate${k.toUpperCase()}] {
    draw("../shaders/pipe-embers.wgsl","screen","embers",vertices: 3,cull: none,blend: additive,
      view: "view.wgsl", z: "Depth${k.toUpperCase()}", sign: "${k==='a'?'-1.':'1.'}")
  }
`
function graph(counts,pipes=false) {
  const scene=rebase(fs.readFileSync(path.join(BASE,'fitted_scene.loft'),'utf8'))
  const film=rebase(fs.readFileSync(path.join(BASE,'fitted.loft'),'utf8'))
  const missing=Object.keys(REMAP).filter(k=>!scene.used.has(k)&&!film.used.has(k))
  if(missing.length)throw Error(`baseline graph no longer uses ${missing}; update REMAP`)
  let a=scene.out, b=film.out
  a=counted(a,'capacity: 467374)',`capacity: ${counts.vertices})`)
  a=counted(a,'capacity: 1923708)',`capacity: ${counts.corners})`)
  a=counted(a,'vertices: 1906140,',`vertices: ${counts.glassStart},`)
  a=counted(a,'vertices: 1917660,',`vertices: ${counts.contact},`)
  b=counted(b,'capacity: 1869496)',`capacity: ${counts.transfer})`)
  b=counted(b,'vertices: 1906140,',`vertices: ${counts.glassStart},`)
  b=counted(b,'[4994,3,1]',`[${counts.cover},3,1]`)
  if(pipes)for(const k of ['a','b'])b=counted(b,`  pass intake_${k} `,pipePass(k)+`  pass intake_${k} `)
  const head='# GENERATED by engine/render.cjs from ../../baseline/; do not edit.\n'
  return {'fitted_scene.loft':head+a,'fitted.loft':head+b}
}
function gen(shapeName,tubeName,ventName,r) {
  const shape=S.byName(S.SHAPES,shapeName,'shape'), tube=S.byName(S.TUBES,tubeName,'tubes'), vent=S.byName(S.VENTS,ventName,'vent')
  const tb=bake.tables(shapeName,tubeName,ventName,{need:false})
  const blk=S.block({shape,tube,vent,counts:tb.counts})
  const files={
    ...graph(tb.counts,tube.kind==='ports'),
    'swarm.loft':fs.readFileSync(path.join(here,'shaders/swarm.loft'),'utf8'),
    'swarm.wgsl':fs.readFileSync(path.join(here,'shaders/swarm.wgsl'),'utf8')+'\n'+blk,
    'view.wgsl':fs.readFileSync(path.resolve(here,'../camera/view.wgsl'),'utf8')+'\n'+blk,
    'jetgas.wgsl':r.gas,'plume.wgsl':r.plume,
  }
  return {files,tables:tb.files,tableHash:sha(JSON.stringify(tb.hashes))}
}
function writeGen(files) {
  mkdir(GEN)
  for(const [k,v] of Object.entries(files)){const f=path.join(GEN,k);if(!fs.existsSync(f)||fs.readFileSync(f,'utf8')!==v)fs.writeFileSync(f,v)}
}

// ---- frames -------------------------------------------------------------------------------------------------------
let srcHash=null
function sourceHash() {
  if(srcHash)return srcHash
  const files=[]
  const walk=(d,deep)=>{for(const e of fs.readdirSync(d,{withFileTypes:true})) {
    const p=path.join(d,e.name)
    if(e.isDirectory()){if(deep&&e.name!=='gen')walk(p,deep)}
    else if(/\.(wgsl|loft)$/.test(e.name))files.push(p)
  }}
  walk(path.join(root,'stdlib'),true)
  for(const d of ['orbital_burn','serenity_studies/camera','serenity_studies/embers','serenity_studies/jet','serenity_studies/planet',
    'serenity_studies/stars','serenity_studies/lab','serenity_studies/baseline','serenity_studies/engine/shaders'])walk(path.join(root,'scenes',d),false)
  files.sort()
  const st=fs.statSync(LOFT)
  return srcHash=sha(...files.map(f=>f+'\0'),...files.map(f=>fs.readFileSync(f)),`${LOFT}:${st.size}:${st.mtimeMs}`)
}
const pending=[]
const writeBin=(kind,data)=>{const f=path.join(mkdir(path.join(CACHE,kind)),sha(data)+'.bin');if(!fs.existsSync(f))fs.writeFileSync(f,data);return f}
// One frame of a variant: `view` is film seconds (the film camera) or a VIEWS name; `t` overrides the world time of a
// fixed view (for clips of it). Returns the cached PNG path; queues the render if missing.
function frame(variant,view,{t=null,size='1200x520',clay=false}={}) {
  const r=viewRun(view)
  const time=typeof view==='number'?view:(t??VIEWS[view].t)
  const g=gen(variant.shape,variant.tubes,variant.vent,r)
  const {lens,gear}=lensFor(r,time,size,clay)
  // A queued engine batch can outlive the shared probe cache. Keep its exact trace alongside the other tables.
  const dials=dials269(r), trace=fs.readFileSync(B.embStudy().traceFor(r.timing))
  const key=sha(sourceHash(),JSON.stringify(g.files),g.tableHash,lens,gear,dials,trace,String(time),size)
  const out=path.join(mkdir(path.join(CACHE,'frames')),key+'.png')
  if(!fs.existsSync(out)&&!pending.some(j=>j.out===out))pending.push({t:time,size,out,files:g.files,tables:g.tables,lens:writeBin('lens',lens),
    gear:writeBin('gear',gear),dials:writeBin('dials',dials),trace:writeBin('trace',trace),preroll:'collect='+(r.timing.lead+Math.round(96*time)-1)})
  return out
}
function runBatch(file) {
  const jobs=JSON.parse(fs.readFileSync(file,'utf8'))
  for(const [i,job] of jobs.entries()) {
    writeGen(job.files)
    const args=['render',path.relative(root,path.join(GEN,'fitted.loft')),'--size',job.size,'--time',String(job.t),'--out',job.out+'.tmp.png',
      '--table','Dials='+job.dials,'--table','Trace='+job.trace,'--table','Lens='+job.lens,'--table','Gear='+job.gear,'--preroll',job.preroll]
    for(const [k,f] of Object.entries(job.tables))args.push('--table',k+'='+f)
    const t0=Date.now()
    execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
    fs.appendFileSync(path.join(CACHE,'timings.jsonl'),JSON.stringify({t:job.t,ms:Date.now()-t0})+'\n')
    fs.renameSync(job.out+'.tmp.png',job.out)
    process.stdout.write(`\r${path.basename(file)} ${i+1}/${jobs.length}`)
  }
  process.stdout.write('\n')
}
function flush(label='batch') {
  mkdir(path.join(CACHE,'batches'))
  // Check every distinct graph before waiting for the GPU.
  const seen=new Set()
  for(const j of pending) {
    const k=sha(JSON.stringify(j.files)); if(seen.has(k))continue; seen.add(k)
    writeGen(j.files)
    execFileSync(LOFT,['check',path.relative(root,path.join(GEN,'fitted.loft'))],{stdio:['ignore','ignore','inherit']})
  }
  while(pending.length) {
    const jobs=pending.splice(0,BATCH)
    const file=path.join(CACHE,'batches',label+'-'+sha(JSON.stringify(jobs.map(j=>j.out)))+'.json')
    fs.writeFileSync(file,JSON.stringify(jobs))
    console.log(`${label}: ${jobs.length} renders`)
    const gpuArgs=process.env.ENGINE_GPU_BURST==='1'
      ?['--gpu-burst','--gpu-util','30','--cpu-cores','1','--mem','1','--max-wait','120','--max-minutes','5','engine thick-ring renders','--','node',__filename,'--batch',file]
      :['--gpu-share','--mem','1','--max-wait','120','node',__filename,'--batch',file]
    execFileSync(AGENT_BUILD,gpuArgs,{stdio:'inherit'})
  }
}

// ---- images --------------------------------------------------------------------------------------------------------
const py=(...a)=>execFileSync('uv',['run','-q','--with','pillow','python','-I',path.join(here,'imgs.py'),...a.map(String)],{stdio:['ignore','pipe','inherit']})
const rgbaHash=B.rgbaHash
function encodeClip(name,files,fps) {
  const out=path.join(mkdir(path.join(OUT,'clips')),name+'.mp4'), stamp=out+'.key', key=sha(...files,String(fps))
  if(fs.existsSync(out)&&fs.existsSync(stamp)&&fs.readFileSync(stamp,'utf8')===key)return out
  const list=path.join(mkdir(CACHE),name+'.txt')
  fs.writeFileSync(list,files.map(f=>`file '${f}'\nduration ${1/fps}`).join('\n')+`\nfile '${files.at(-1)}'\n`)
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',list,'-r','24','-c:v','libsvtav1','-preset','10','-crf',process.env.ENGINE_CRF||'42','-pix_fmt','yuv420p',out],{env:{...process.env,SVT_LOG:'1'}})
  fs.writeFileSync(stamp,key)
  return out
}
const V=(shape,tubes='none',vent='none')=>({shape,tubes,vent})
const vname=v=>[v.shape,v.tubes,v.vent].filter(x=>x!=='none').join('+')
const viewName=v=>typeof v==='number'?`t${v}`:v
const SHEET_VIEWS=[...FILM_TIMES,'side','side-closed']

// The combinations each command needs, so `bake` can make them all first (CPU, outside the GPU slot).
function needed() {
  return [V('today'),...PICK.waists.map(w=>V(w,PICK.tubes,PICK.vent))]
}
const WAIST_VIEWS=[6,7,10.25,'side','ring-whole','ring-close']

// ---- the labelled picture --------------------------------------------------------------------------------------------
// Parts of today's engine, each a world point on the part, nearest the camera, and its dimensions.
function parts(lens) {
  const eye=[lens[4],lens[5],lens[6]], az0=Math.atan2(eye[1],eye[0]), P=Math.PI/4
  const nearAz=step=>Math.round((az0-step)/P)*P+step
  const polar=(az,r,t)=>[r*Math.cos(az),r*Math.sin(az),-t]
  // An arm 60% open: the hinge formula of pose.js on its outer skin.
  const arm=(t,open=.6)=>{const a=.79*open,az=nearAz(P/2),x=S.radius(S.SHAPES[0],t)+.039,H=.472
    const r=H+(x-H)*Math.cos(a)+(t-1.354)*Math.sin(a), z=-1.354+(x-H)*Math.sin(a)-(t-1.354)*Math.cos(a)
    return [r*Math.cos(az),r*Math.sin(az),z]}
  const g=nearAz(0)
  return [
    {name:'bulb (glass)',p:polar(g,.39,1.65),text:'Bulb (glass): r .433 at the hull end, .143 at the throat; t 1.354 to 2.127 (.77 long)'},
    {name:'hoops',p:polar(g,S.radius(S.SHAPES[0],1.81),1.81),text:'Glass hoops (5), on the glass at t 1.40, 1.56, 1.81, 2.01, 2.11'},
    {name:'arms',p:arm(1.75),text:'Arms (8): curved plates hinged at r .472, t 1.354; closed they skin the bulb, open .79 rad'},
    {name:'hinge',p:polar(nearAz(P/2),.472,1.354),text:'Arm hinges (8) on the hinge circle r .472'},
    {name:'ring',p:polar(g,.495,1.30),text:'NECK B? Coupling ring between bulb and hull: bands r .46-.50, t 1.22-1.36'},
    {name:'lines',p:polar(nearAz(P*0)+.116/.437,.437,1.15),text:'Return lines (16 copper, in pairs) in the coupling drum, r .437, t 1.0-1.3'},
    {name:'neck',p:polar(g,.15,2.14),text:'NECK A? Ringed neck (fluted collar, 24 flutes): r .150 to .112, t 2.10-2.21'},
    {name:'nozzle',p:polar(g,.093,2.244),text:'Nozzle lip r .093 at t 2.244, face t 2.252'},
    {name:'swarm',p:[0,.12,-1.74],text:'Swarm: circulates t 1.49-1.99 inside the glass; born at t 1.49-1.52 in 8 sectors on the slot axes'},
    {name:'scoop',p:arm(1.60),text:'Cooling scoop on each arm (open mouth, t 1.50-1.70)'},
  ]
}
function label() {
  const v=V('today'), out={}
  for(const view of ['three-quarter','side']) {
    const png=frame(v,view)
    out[view]={png,lens:lensFor(viewRun(view),VIEWS[view].t,'1200x520').lens}
  }
  flush('label')
  for(const [view,{png,lens}] of Object.entries(out)) {
    const marks=parts(lens).map(x=>{const [px,py,d]=project(lens,x.p);return {x:px,y:py,d,name:x.name,text:x.text}}).filter(m=>m.d>0)
    const f=path.join(mkdir(path.join(OUT,'label')),`engine-${view}.webp`)
    py('label',png,f,JSON.stringify(marks),2400)
  }
}

// ---- commands -----------------------------------------------------------------------------------------------------------
function stillsOf(variants,views) {
  const grid=variants.map(v=>views.map(view=>frame(v,view)))
  return grid
}
function sheet(name,variants,views,grid,rowLabel=vname) {
  const f=path.join(mkdir(path.join(OUT,'sheets')),name+'.webp')
  py('sheet',f,400,views.length,...variants.map(rowLabel),'--',...views.map(x=>typeof x==='number'?`${x} s`:x),'--',...grid.flat())
  for(const [i,v] of variants.entries())for(const [k,view] of views.entries())
    py('convert',grid[i][k],path.join(mkdir(path.join(OUT,'stills')),`${vname(v)}-${viewName(view)}.webp`),1200)
  return f
}
function clipOf(v,view,t0,t1,fps) {
  const n=Math.round((t1-t0)*fps)
  return Array.from({length:n},(_,i)=>typeof view==='number'?frame(v,t0+i/fps):frame(v,view,{t:t0+i/fps}))
}
function check() {
  const v=V('today'), ours=[2,5.6,10.25].map(t=>frame(v,t)); flush('check')
  const got=execFileSync('node',[path.join(BASE,'render.cjs'),'still',2,5.6,10.25].map(String),{encoding:'utf8',stdio:['ignore','pipe','inherit']})
  const theirs=got.trim().split('\n').filter(l=>l.endsWith('.png'))
  const rows=ours.map((f,i)=>({t:[2,5.6,10.25][i],engine:rgbaHash(f),baseline:rgbaHash(theirs[i]),equal:rgbaHash(f)===rgbaHash(theirs[i])}))
  console.table(rows)
  fs.writeFileSync(path.join(mkdir(OUT),'checks.json'),JSON.stringify(rows,null,1))
}
function main(argv) {
  if(argv[0]==='--batch')return runBatch(argv[1])
  const cmd=argv[0]
  if(cmd==='bake') {for(const v of needed()){bake.tables(v.shape,v.tubes,v.vent);console.log('baked',vname(v))}return}
  if(cmd==='check')return check()
  if(cmd==='lint') { // every needed graph through `loft check`, no GPU
    for(const v of needed())frame(v,v.vent==='none'?1:'vent-close')
    const seen=new Set()
    for(const j of pending.splice(0)){const k=sha(JSON.stringify(j.files));if(seen.has(k))continue;seen.add(k);writeGen(j.files)
      execFileSync(LOFT,['check',path.relative(root,path.join(GEN,'fitted.loft'))],{stdio:['ignore','inherit','inherit']})}
    return console.log('checked',seen.size,'graphs')
  }
  if(cmd==='label')return label()
  if(cmd==='clay') { // round 2 blocking: the waist from the film cameras and the side, small tiles
    const vs=[V('today'),...PICK.waists.map(w=>V(w,PICK.tubes))], views=[6,7,10.25,'side','three-quarter','ring-whole']
    const grid=vs.map(v=>views.map(view=>frame(v,view,{size:'600x260',clay:true}))); flush('clay')
    const f=path.join(mkdir(path.join(OUT,'sheets')),'clay.webp')
    py('sheet',f,400,views.length,...vs.map(vname),'--',...views.map(x=>typeof x==='number'?`${x} s`:x),'--',...grid.flat())
    return console.log(f)
  }
  if(cmd==='waist') { // round 2 beauty
    const vs=[V('today'),...PICK.waists.map(w=>V(w,PICK.tubes,PICK.vent))]
    const grid=stillsOf(vs,WAIST_VIEWS); flush('waist')
    return console.log(sheet('waist',vs,WAIST_VIEWS,grid))
  }
  if(cmd==='ringvent') { // round 2 vent shot: the ring leak, two framings
    const v=V(PICK.shape,PICK.tubes,PICK.vent)
    const lists=['ring-whole','ring-close'].map(view=>[view,clipOf(v,view,VIEWS[view].t,VIEWS[view].t+2.5,24)]); flush('ringvent')
    for(const [view,files] of lists) {
      console.log(encodeClip(`vent-${view}`,files,24))
      for(const k of [0,24,36,48])py('convert',files[k],path.join(mkdir(path.join(OUT,'stills')),`vent-${view}-${k}.webp`),1200)
    }
    return
  }
  if(cmd==='shapes'||cmd==='all') {
    const vs=S.SHAPES.filter(s=>s.history||s.name==='today').map(s=>V(s.name)); const grid=stillsOf(vs,SHEET_VIEWS); flush('shapes')
    console.log(sheet('shapes',vs,SHEET_VIEWS,grid))
  }
  if(cmd==='tubes'||cmd==='all') {
    const views=[1,3.9,6,7,'side-clear','tubes-close']
    const vs=S.TUBES.filter(t=>t.history||t.kind==='none').map(t=>V(ROUND1.shape,t.name)); const grid=stillsOf(vs,views); flush('tubes')
    console.log(sheet('tubes',vs,views,grid))
  }
  if(cmd==='clips'||cmd==='all') {
    const jobs=[...ROUND1.top.map(s=>[V(s),12]),...S.TUBES.filter(t=>t.history).map(t=>[V(ROUND1.shape,t.name),12])]
    const lists=jobs.map(([v,fps])=>[v,fps,clipOf(v,0,0,6,fps)]); flush('clips')
    for(const [v,fps,files] of lists)console.log(encodeClip(`${vname(v)}-0-6`,files,fps))
  }
  if(cmd==='vent') { // round 1's chimney is gone; this renders the ring leak on round 1's two framings
    const v=V(PICK.shape,PICK.tubes,PICK.vent)
    const lists=['vent-close','vent-wide'].map(view=>[view,clipOf(v,view,VIEWS[view].t,VIEWS[view].t+2.5,24)]); flush('vent')
    for(const [view,files] of lists) {
      console.log(encodeClip(`${view}`,files,24))
      for(const k of [0,24,36,48])py('convert',files[k],path.join(mkdir(path.join(OUT,'stills')),`${view}-${k}.webp`),1200)
    }
  }
  if(cmd==='still') {
    const [shape,tubes,vent,...views]=argv.slice(1), v=V(shape,tubes,vent)
    const files=views.map(x=>frame(v,Number.isFinite(Number(x))?Number(x):x)); flush('still')
    for(const [i,f] of files.entries()){const o=path.join(mkdir(path.join(OUT,'stills')),`${vname(v)}-${viewName(Number.isFinite(Number(views[i]))?Number(views[i]):views[i])}.png`);fs.copyFileSync(f,o);console.log(o)}
  }
  if(cmd==='cinch') { // round 3: ring-cinch-soft/mid/tight (bulb 0%) at 10.25, side, ring-close
    const views=[10.25,'side','ring-close']
    const vs=PICK.cinches.map(w=>V(w,PICK.tubes,PICK.vent))
    const grid=stillsOf(vs,views); flush('cinch')
    for(const [i,v] of vs.entries())for(const [k,view] of views.entries()) {
      const pngOut=path.join(mkdir(path.join(OUT,'stills')),`${vname(v)}-${viewName(view)}.png`)
      fs.copyFileSync(grid[i][k],pngOut)
      console.log(pngOut)
    }
    return console.log(sheet('ring-cinch',vs,views,grid))
  }
  if(cmd==='thick-ring') { // round 4b: big thick butt-collar ring (t .776-1.014) tightened, bulb 0%
    const views=[10.25,'side','ring-whole','ring-close']
    const vs=PICK.thickRings.map(w=>V(w,PICK.tubes,PICK.vent))
    const grid=stillsOf(vs,views); flush('thick-ring')
    for(const [i,v] of vs.entries())for(const [k,view] of views.entries()) {
      const pngOut=path.join(mkdir(path.join(OUT,'stills')),`${vname(v)}-${viewName(view)}.png`)
      fs.copyFileSync(grid[i][k],pngOut)
      console.log(pngOut)
    }
    return console.log(sheet('thick-ring',vs,views,grid))
  }
  if(cmd==='cinch-vent') { // round 3: short ringvent clip for the selected ring-cinch shape
    const shape=argv[1]||PICK.shape, view=argv[2]||'ring-close', secs=Number(argv[3]||1.5)
    const v=V(shape,PICK.tubes,PICK.vent)
    const files=clipOf(v,view,VIEWS[view].t,VIEWS[view].t+secs,24); flush('cinch-vent')
    console.log(encodeClip(`vent-${shape}`,files,24))
    return
  }
  if(cmd==='page')return require('./page.cjs')({OUT,S,VIEWS,PICK,ROUND1,FILM_TIMES,SHEET_VIEWS,WAIST_VIEWS,vname})
  if(!['bake','check','lint','clay','waist','cinch','thick-ring','cinch-vent','ringvent','label','shapes','tubes','clips','vent','all','still','page'].includes(cmd))
    throw Error('usage: render.cjs bake|check|label|shapes|tubes|clips|vent|cinch|thick-ring|cinch-vent|all|still|page')
}
module.exports={frame,flush,VIEWS,PICK,project,lensFor,viewRun}
if(require.main===module)main(process.argv.slice(2))

// Planet study runner. From the worktree root:
//   node scenes/serenity_studies/planet/study.cjs [--only a,b] [--big a,b] [--skip clips,shimmer] [--direct]
// Renders every variant in variants.js through fitted.loft (the shot) and
// planet-only.loft (no ship), caches each frame by content hash, and writes
// sheets, crops, clips, metrics and index.html to ~/git/loft/out/serenity-studies/planet/.
// Without --direct each render batch runs under agent-build --gpu-share.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const here=__dirname,root=path.resolve(here,'../../..')
process.chdir(root)
const variants=require('./variants.js')
const rig=require('../../orbital_burn/fitted-lens.js')()
const {prepare,dir:assetDir}=require('../../orbital_burn/fitted-assets.cjs')

const OUT=path.join(os.homedir(),'git/loft/out/serenity-studies/planet')
const CACHE=path.join(OUT,'cache'),WORK=path.join(root,'out/serenity-study-planet')
const LOFT=process.env.LOFT||path.join(root,'target/lab/loft')
const GRAPHS={shot:'scenes/serenity_studies/planet/fitted.loft',bare:'scenes/serenity_studies/planet/planet-only.loft'}
const SMALL='1200x520',LARGE='2400x1040'

// ---- arguments
const argv=process.argv.slice(2)
const opt=(name,fallback)=>{const i=argv.indexOf(name);return i<0?fallback:argv[i+1]}
const list=s=>s?s.split(',').filter(Boolean):[]
if(argv[0]==='--worker'){worker(argv[1]);process.exit(0)}
const byName=new Map(variants.map(v=>[v.name,v]))
for(const [i,v] of variants.entries())if(v.id!==i)throw Error(`variants.js row ${i} has id ${v.id}; ids must be 0..n-1 in order`)
const pick=names=>names.map(n=>{if(!byName.has(n))throw Error(`Unknown variant "${n}". Known: ${[...byName.keys()].join(', ')}`);return byName.get(n)})
const chosen=argv.includes('--only')?pick(list(opt('--only'))):variants
const big=pick(list(opt('--big','')))
const skip=new Set(list(opt('--skip','')))
const direct=argv.includes('--direct')

// ---- content keys: the graph and template files, plus only the WGSL chunks this
// variant reaches (its dispatcher case, its handler, and what they call), so adding
// or editing one variant re-renders only the variants that share the edited code.
const read=f=>fs.readFileSync(path.join(here,f),'utf8')
const study=read('planet-study.wgsl')
const chunks=new Map(study.split(/^(?=fn |const |struct |var)/m).map(c=>[(/^(?:fn|const|struct|var<private>)\s+(\w+)/.exec(c)||[,''])[1],c]))
function sourceKey(v){
  const dispatch=chunks.get('studyPlanet').split('\n').filter(l=>!/case \d+u:/.test(l)||l.includes(`case ${v.id}u:`)).join('\n')
  const seen=new Set(),queue=[dispatch]
  while(queue.length)for(const word of queue.pop().match(/\b\w+\b/g)??[])
    if(chunks.has(word)&&word!=='studyPlanet'&&!seen.has(word)){seen.add(word);queue.push(chunks.get(word))}
  return createHash('sha256').update([read('fitted.loft'),read('planet-only.loft'),read('planet-sky.wgsl'),read('limb.wgsl'),
    dispatch,...[...seen].sort().map(k=>chunks.get(k)),String(v.id),fs.statSync(LOFT).mtimeMs].join('\0')).digest('hex').slice(0,16)
}
const keys=new Map(variants.map(v=>[v.name,sourceKey(v)]))
const job=(v,graph,time,size)=>({variant:v.name,id:v.id,graph,time:+time.toFixed(4),size,
  file:path.join(CACHE,`${v.name}-${graph}-${time.toFixed(4)}-${size}-${keys.get(v.name)}.png`)})

// ---- what to render
const STILLS=[5,7,8.5,10.25,12],CLIP={from:6,to:12,fps:24},SHIMMER=[7,10],STEP=1/48
const jobs=[],clips=[]
for(const v of chosen){
  for(const t of skip.has('times')?[10.25]:STILLS)jobs.push(job(v,'shot',t,SMALL))
  jobs.push(job(v,'bare',10.25,SMALL),job(v,'bare',10.25,LARGE))
  if(!skip.has('shimmer'))for(const t of SHIMMER)for(const size of [SMALL,LARGE])for(let k=0;k<5;k++)jobs.push(job(v,'bare',t+k*STEP,size))
  if(!skip.has('clips')){
    const mp4=path.join(CACHE,`${v.name}-clip-${keys.get(v.name)}.mp4`)
    const frames=[]
    for(let k=0;k<=(CLIP.to-CLIP.from)*CLIP.fps;k++){
      const j=job(v,'shot',CLIP.from+k/CLIP.fps,SMALL)
      j.file=path.join(WORK,'clip',path.basename(j.file))
      frames.push(j)
    }
    clips.push({v,mp4,frames})
    if(!fs.existsSync(mp4))jobs.push(...frames)
  }
}
// The original's 2400 frame gives the hull mask for the high-frequency measure.
for(const v of [byName.get('original'),...big])jobs.push(job(v,'shot',10.25,LARGE))
// --cost: GPU frame time of the whole shot and of the planet-only graph, three runs each.
// The GPU is shared with other agents, so read these as rough relative numbers.
const costs=[]
if(argv.includes('--cost'))for(const v of chosen)for(const graph of ['shot','bare'])for(let r=0;r<3;r++)
  costs.push({...job(v,graph,10.25,SMALL),cost:true,file:path.join(WORK,`cost-${v.name}-${graph}-${r}.png`)})

// ---- render missing frames in GPU batches of under 8 minutes
fs.mkdirSync(CACHE,{recursive:true});fs.mkdirSync(path.join(WORK,'clip'),{recursive:true})
const seen=new Set(),todo=jobs.filter(j=>!seen.has(j.file)&&seen.add(j.file)&&!fs.existsSync(j.file))
console.log(`${jobs.length} frames wanted, ${todo.length} to render`)
const cost=j=>j.size===LARGE?5.5:2.4
for(let i=0;i<todo.length;){
  let s=0,batch=[]
  while(i<todo.length&&s<420){batch.push(todo[i]);s+=cost(todo[i]);i++}
  const file=path.join(WORK,`batch-${process.pid}.json`)
  fs.writeFileSync(file,JSON.stringify(batch))
  const cmd=['node',__filename,'--worker',file]
  if(direct)execFileSync(cmd[0],cmd.slice(1),{stdio:'inherit'})
  else execFileSync(path.join(os.homedir(),'.local/bin/agent-build'),['--gpu-share','--mem','1.5','--max-wait','40',...cmd],{stdio:'inherit'})
  console.log(`rendered ${i}/${todo.length}`)
}
for(const j of todo)if(!fs.existsSync(j.file))throw Error('Missing render '+j.file)
if(costs.length){
  const file=path.join(WORK,'cost-batch.json'),log=path.join(WORK,'cost.log')
  fs.writeFileSync(file,JSON.stringify(costs));fs.rmSync(log,{force:true})
  const cmd=['node',__filename,'--worker',file]
  if(direct)execFileSync(cmd[0],cmd.slice(1),{stdio:'inherit'})
  else execFileSync(path.join(os.homedir(),'.local/bin/agent-build'),['--gpu-share','--mem','1.5','--max-wait','40',...cmd],{stdio:'inherit'})
  const out={},median=a=>a.sort((x,y)=>x-y)[a.length>>1]
  for(const line of fs.readFileSync(log,'utf8').trim().split('\n')){
    const [name,graph,ms]=line.split(' ');((out[name]??={})[graph]??=[]).push(+ms)
  }
  const result=Object.fromEntries(Object.entries(out).map(([n,g])=>[n,{frame_ms:median(g.shot),planet_only_ms:median(g.bare)}]))
  const prior=fs.existsSync(path.join(OUT,'cost.json'))?JSON.parse(fs.readFileSync(path.join(OUT,'cost.json'),'utf8')):{}
  fs.writeFileSync(path.join(OUT,'cost.json'),JSON.stringify({...prior,...result},null,1))
}

// ---- clips: SVT-AV1 from the lossless frames, then drop the frames
for(const {v,mp4,frames} of clips){
  if(fs.existsSync(mp4))continue
  const listFile=path.join(WORK,`${v.name}-frames.txt`)
  fs.writeFileSync(listFile,frames.map(f=>`file '${f.file}'\nduration ${1/CLIP.fps}`).join('\n')+'\n')
  execFileSync('ffmpeg',['-y','-v','error','-f','concat','-safe','0','-i',listFile,'-r',String(CLIP.fps),
    '-c:v','libsvtav1','-preset','10','-crf','42','-pix_fmt','yuv420p',mp4],{stdio:'inherit'})
  for(const f of frames)fs.rmSync(f.file,{force:true})
}

// ---- geometry for the measurements: planet masks and the camera-motion warp
function camera(t,size){
  const [w,h]=size.split('x').map(Number),L=rig.pack(rig.pose('Flight',t),w,h)
  return {w,h,right:L.slice(8,11),up:L.slice(12,15),fwd:L.slice(16,19),ext:[L[20],L[21]],axis:L.slice(28,31)}
}
const C=.56,R=Math.sqrt(1-C*C),dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
// For each pixel of time t: is it inner planet (limb > .02), and where does that
// ground point land at time u. NaN where it is not planet or leaves the frame.
function warp(t,u,size){
  const a=camera(t,size),b=camera(u,size),out=new Float32Array(a.w*a.h*2).fill(NaN)
  for(let y=0;y<a.h;y++)for(let x=0;x<a.w;x++){
    const qx=((x+.5)/a.w-.5)*2*a.ext[0],qy=-((y+.5)/a.h-.5)*2*a.ext[1]
    const r=[0,1,2].map(i=>a.fwd[i]+a.right[i]*qx+a.up[i]*qy),l=Math.hypot(...r),ray=r.map(v=>v/l)
    const mu=dot(ray,a.axis);if((mu-C)/R<.02)continue
    const tt=mu-Math.sqrt((mu-C)*(mu+C)),P=ray.map(v=>v*tt)
    const z=dot(P,b.fwd),sx=(dot(P,b.right)/z/b.ext[0]/2+.5)*b.w-.5,sy=(-dot(P,b.up)/z/b.ext[1]/2+.5)*b.h-.5
    if(sx<0||sy<0||sx>b.w-1||sy>b.h-1)continue
    out[2*(y*a.w+x)]=sx;out[2*(y*a.w+x)+1]=sy
  }
  return out
}
fs.mkdirSync(path.join(OUT,'measure'),{recursive:true})
const warps=[]
if(!skip.has('shimmer'))for(const t of SHIMMER)for(const size of [SMALL,LARGE])for(let k=0;k<4;k++){
  const f=path.join(WORK,`warp-${t}-${k}-${size}.f32`)
  if(!fs.existsSync(f))fs.writeFileSync(f,Buffer.from(warp(t+k*STEP,t+(k+1)*STEP,size).buffer))
  warps.push({t,k,size,file:f})
}
const mask=path.join(WORK,`mask-10.25-${SMALL}.f32`),maskLarge=path.join(WORK,`mask-10.25-${LARGE}.f32`)
if(!fs.existsSync(mask))fs.writeFileSync(mask,Buffer.from(warp(10.25,10.25,SMALL).buffer))
if(!fs.existsSync(maskLarge))fs.writeFileSync(maskLarge,Buffer.from(warp(10.25,10.25,LARGE).buffer))

// ---- sheets, crops, metrics and page
const plan={out:OUT,variants:variants.map(v=>({...v,key:keys.get(v.name),chosen:chosen.includes(v)})),
  stills:STILLS,small:SMALL,large:LARGE,shimmer:SHIMMER,step:STEP,big:big.map(v=>v.name),
jobs:jobs.filter(j=>!j.file.startsWith(WORK)),warps,mask,maskLarge,
  clips:clips.map(c=>({name:c.v.name,mp4:c.mp4}))}
fs.writeFileSync(path.join(WORK,'plan.json'),JSON.stringify(plan))
execFileSync('uv',['run','--quiet','--with','pillow','--with','numpy','python','-I',path.join(here,'publish.py'),path.join(WORK,'plan.json')],{stdio:'inherit'})

// ---- one batch inside the GPU slot
function worker(file){
  const batch=JSON.parse(fs.readFileSync(file,'utf8'))
  const {hashes}=prepare()
  const tables=path.join(root,'out/serenity-study-planet/tables')
  fs.mkdirSync(tables,{recursive:true})
  for(const j of batch){
    const [w,h]=j.size.split('x').map(Number),pose=rig.pose('Flight',j.time)
    const data={Lens:rig.pack(pose,w,h),Dials:rig.dials(),Gear:rig.gearRows(pose.fold),
      Planet:new Float32Array([j.id,j.graph==='bare'?1:0,0,0])}
    const args=['render',GRAPHS[j.graph],'--size',j.size,'--time',String(j.time),'--out',j.file]
    // planet-only.loft declares no Transfer table (it has no hull lighting).
    for(const key of Object.keys(hashes))if(j.graph==='shot'||key!=='Transfer')args.push('--table',`${key}=${assetDir}/${key}.bin`)
    for(const [key,value] of Object.entries(data)){
      writeFileSyncSafe(path.join(tables,key+'.bin'),value)
      args.push('--table',`${key}=${path.join(tables,key+'.bin')}`)
    }
    args.push('--preroll','collect='+(rig.steps(j.time)-1))
    if(!j.cost){execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']});continue}
    const text=execFileSync(LOFT,[...args,'--max-frame-ms','100000'],{encoding:'utf8',stdio:['ignore','pipe','inherit']})
    const ms=/GPU frame ([0-9.]+) ms/.exec(text)
    if(!ms)throw Error('No GPU frame time in: '+text)
    fs.appendFileSync(path.join(WORK,'cost.log'),`${j.variant} ${j.graph} ${ms[1]}\n`)
  }
}
function writeFileSyncSafe(f,data){fs.writeFileSync(f,Buffer.from(data.buffer,data.byteOffset,data.byteLength))}

#!/usr/bin/env node
// Inserts study: renders the shots in shots.js through the forked live graph,
// cuts them into the film and writes the page. One command:
//   node scenes/serenity_studies/inserts/inserts.cjs            render what changed, clips, cut, page
//   node scenes/serenity_studies/inserts/inserts.cjs match      the film's frames through the fork vs fitted-native.cjs
//   node scenes/serenity_studies/inserts/inserts.cjs page       clips, cut, measurements and page only (no GPU)
//   node scenes/serenity_studies/inserts/inserts.cjs probe FILE single frames from a list of specs (see probe())
// GPU work goes through agent-build in batches; frames are cached by content hash.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const {execFileSync,spawnSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const ROOT=path.resolve(__dirname,'../../..')
process.chdir(ROOT)
const HOME=path.join(os.homedir(),'git/loft')
const OUT=path.join(HOME,'out/serenity-studies/inserts')
const CACHE=path.join(OUT,'.cache')
const TABLES=path.join(ROOT,'out/inserts-tables')
const GRAPH='scenes/serenity_studies/inserts/fitted.loft'
const LOFT=process.env.LOFT||path.join(ROOT,'target/lab/loft')
const AGENT=path.join(os.homedir(),'.local/bin/agent-build')
const rig=require('../../orbital_burn/fitted-lens.js')()
const {fittedAxes}=require('../../orbital_burn/framing.js')
const assets=require('../../orbital_burn/fitted-assets.cjs')
const plan=require('./shots.js')
const ROWS=18
const sha=b=>createHash('sha256').update(b).digest('hex')
const [W,H]=plan.size.split('x').map(Number)

// ---------- vectors
const add=(a,b)=>a.map((v,i)=>v+b[i]), sub=(a,b)=>a.map((v,i)=>v-b[i]), mul=(a,k)=>a.map(v=>v*k)
const dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0), len=a=>Math.hypot(...a), unit=a=>mul(a,1/len(a))
const clamp01=x=>Math.max(0,Math.min(1,x)), smooth=x=>{x=clamp01(x);return x*x*(3-2*x)}

// ---------- camera keys
// Every key becomes the same flat camera: eye, target, lens, roll, aperture,
// near, exposure, plus the preset's fixed fields (sun, world).
function camera(key) {
  if(key.view) {
    const p=rig.views[key.view]
    if(!p)throw Error('Unknown framing.js view '+key.view)
    const [f,s,u]=fittedAxes(p)
    const [mr,mu,mf]=key.move||[0,0,0], [lr,lu]=key.look||[0,0]
    const eye=add(sub(p.aim,mul(f,p.range)),mul(add(add(mul(s,mr),mul(u,mu)),mul(f,mf)),p.range))
    const target=add(p.aim,mul(add(mul(s,lr),mul(u,lu)),p.size))
    return {eye,target,lens:p.size/p.range*(key.zoom||1),roll:p.roll||0,aperture:p.aperture||0,
      near:p.near??.25,exposure:p.exposure??1,fixed:{sun:p.sun??0,world:p.world??0}}
  }
  for(const k of ['eye','target','lens'])if(key[k]===undefined)throw Error('Camera key needs view or eye/target/lens: missing '+k)
  return {eye:key.eye,target:key.target,lens:key.lens,roll:key.roll??0,aperture:key.aperture??0,
    near:key.near??.25,exposure:key.exposure??1,fixed:{sun:key.sun??0,world:key.world??0}}
}
const flat=c=>[...c.eye,...c.target,Math.log(c.lens),c.roll,c.aperture,Math.log(c.near),c.exposure]
// C1 cubic Hermite through every key, tangents by finite differences;
// the end tangents are `ends` times the chord slope.
function track(shot,u) {
  const ks=shot.keys.map(k=>({u:k.u,v:flat(camera(k))})), n=ks.length
  if(n<2||ks[0].u!==0||ks[n-1].u!==1)throw Error(shot.name+': keys must start at u=0 and end at u=1')
  const slope=(i,j)=>mul(sub(ks[j].v,ks[i].v),1/(ks[j].u-ks[i].u))
  const tan=i=>i===0?mul(slope(0,1),shot.ends[0]):i===n-1?mul(slope(n-2,n-1),shot.ends[1]):slope(i-1,i+1)
  let i=0; while(i<n-2&&u>ks[i+1].u)i++
  const h=ks[i+1].u-ks[i].u, t=clamp01((u-ks[i].u)/h)
  const h00=2*t**3-3*t*t+1,h10=t**3-2*t*t+t,h01=-2*t**3+3*t*t,h11=t**3-t*t
  const v=ks[i].v.map((_,j)=>h00*ks[i].v[j]+h10*h*tan(i)[j]+h01*ks[i+1].v[j]+h11*h*tan(i+1)[j])
  return {eye:v.slice(0,3),target:v.slice(3,6),lens:Math.exp(v[6]),roll:v[7],aperture:v[8],near:Math.exp(v[9]),
    exposure:v[10],fixed:camera(shot.keys[0]).fixed}
}
function pose(c) {
  const d=sub(c.target,c.eye),range=len(d),f=mul(d,1/range)
  return {...rig.pose('Wash',plan.time),view:'insert',...c.fixed,yaw:Math.atan2(-f[0],-f[2]),pitch:Math.asin(-f[1]),
    roll:c.roll,range,size:c.lens*range,aim:c.target,near:c.near,aperture:c.aperture,exposure:c.exposure}
}

// ---------- the sign's strike
function strike(points,frame) {
  if(frame<=points[0][0])return points[0][1]
  for(let i=1;i<points.length;i++)if(frame<=points[i][0]){
    const [a,x]=points[i-1],[b,y]=points[i]
    return x+(y-x)*(frame-a)/(b-a)
  }
  return points.at(-1)[1]
}
// Sodium orange when dim, the lamp's warm white when full. The warm-up
// (after the catch, below full) shimmers by 4% at an irrational period.
function lampColour(level,frame,warm) {
  const w=smooth((level-.25)/.75)
  const shimmer=warm?1+.04*Math.sin(frame*2.7)*Math.sin(frame*.61+1):1
  return [1,.55+.45*w,.25+.75*w].map(c=>c*level*shimmer)
}

// ---------- the hand and lever
function lever(spec,s) {
  const {back,forward}=spec.lever, [p0,p1]=spec.hand.push
  if(s<=p0)return back
  if(s<=p1){const x=(s-p0)/(p1-p0);return back+(forward-back)*(x<.5?4*x**3:1-(-2*x+2)**3/2)}
  const t=s-p1
  return forward+.09*Math.exp(-t/.11)*Math.sin(2*Math.PI*t/.3)
}
// Contact pose: palm over the grip, facing down the lever, fingers over its
// front. Before landing, the hand eases in from above and behind (the
// pilot's side); after the push it carries on a little and relaxes.
function hand(spec,s) {
  const {pivot,length}=spec.lever, h=spec.hand, size=h.size
  const theta=lever(spec,s)
  const axis=[0,Math.cos(theta),Math.sin(theta)], ahead=[0,-Math.sin(theta),Math.cos(theta)]
  const grip=add(pivot,mul(axis,length))
  const gripR=.0024
  let centre=add(add(grip,mul(axis,gripR+.055*size)),mul(ahead,-.12*size))
  let normal=mul(axis,-1), fingers=ahead, curl=.95, opacity=1
  const [a0,a1]=h.appear
  if(s<h.land){
    const x=clamp01((s-a0)/(h.land-a0)), e=1-(1-x)**3
    const away=add(mul(axis,.75*size),mul(ahead,-1.5*size))
    centre=add(centre,mul(away,1-e))
    normal=unit(add(mul(normal,e),mul(unit([0,-.55,.85]),1-e)))
    fingers=unit(add(mul(fingers,e),mul(unit([0,.45,.9]),1-e)))
    curl=.3+.65*e
    opacity=smooth((s-a0)/(a1-a0))
  }else{
    const [, p1]=h.push
    const after=clamp01((s-p1)/(h.settle-p1)), e=1-(1-after)**2
    centre=add(centre,add(mul(ahead,.22*size*e),mul(axis,.12*size*e)))
    curl=.95-.4*e
    // A short flare at the hit.
    opacity=1+.6*Math.exp(-Math.max(0,s-h.push[0])/.18)*(s>=h.push[0])
    const [f0,f1]=h.fade
    opacity*=1-.7*smooth((s-f0)/(f1-f0))
  }
  return {centre,fingers,normal,size,curl,opacity,theta}
}

// ---------- one frame: shot handlers, one per kind
const kinds={
  metal(shot,frame,rows){},
  sign(shot,frame,rows){
    const level=strike(shot.strike,frame)
    const catchFrame=shot.strike.findIndex(([,l])=>l>=1)
    const warm=frame>shot.strike[catchFrame][0]&&level<1
    const colour=lampColour(level,frame,warm)
    rows.set([1,shot.light.dark,shot.light.spot,0],44)
    rows.set([...mul(colour,shot.light.boost),0],48)
    rows.set([...colour,0],68)
  },
  cockpit(shot,frame,rows){
    const s=frame/plan.fps, h=hand(shot,s)
    rows.set([2,1,0,0],44)
    rows.set([0,0,0,Math.max(0,h.opacity)],48)
    rows.set([...h.centre,h.curl],52)
    rows.set([...h.fingers,h.size],56)
    rows.set([...h.normal,h.theta],60)
    rows.set([...shot.lever.pivot,shot.lever.length],64)
  }
}
function frameRows(shot,frame,cameraOverride) {
  const handler=kinds[shot.kind]
  if(!handler)throw Error(`Shot ${shot.name}: unknown kind ${shot.kind} (expected ${Object.keys(kinds).join(', ')})`)
  const frames=Math.round(shot.seconds*plan.fps)
  const c=cameraOverride?camera(cameraOverride):track(shot,frames>1?frame/(frames-1):0)
  const rows=new Float32Array(ROWS*4)
  rows.set(rig.pack(pose(c),W,H))
  handler(shot,frame,rows)
  return rows
}
const framesOf=shot=>Math.round(shot.seconds*plan.fps)

// ---------- rendering
// ghost.wgsl enters the key only for frames that run it (mode bit 2): with
// the bit clear its pass discards every fragment before anything else.
const FORK=['fitted.loft','fitted_scene.loft','swarm.loft','surface.wgsl','lamps.wgsl']
let prepared
const assetHashes=()=>(prepared??=assets.prepare()).hashes
function sourceHash() {
  const hashes=assetHashes()
  return sha(FORK.map(f=>sha(fs.readFileSync(path.join(__dirname,f)))).join('')+JSON.stringify(hashes)+sha(fs.readFileSync(LOFT)))
}
const ghostHash=()=>ghostHash.value??=sha(fs.readFileSync(path.join(__dirname,'ghost.wgsl')))
function job(rows,time,size,graph=GRAPH) {
  const ghost=(rows[44]&2)?ghostHash():''
  const key=sha(sourceHash.value+ghost+graph+size+time+sha(Buffer.from(rows.buffer)))
  return {key,rows:Array.from(rows),time,size,graph,png:path.join(CACHE,key+'.png')}
}
function renderJob(j) {
  const hashes=assetHashes()
  fs.mkdirSync(TABLES,{recursive:true}); fs.mkdirSync(CACHE,{recursive:true})
  const tables={Lens:new Float32Array(j.rows),Dials:rig.dials(),Gear:rig.gearRows(0)}
  for(const [k,d] of Object.entries(tables))fs.writeFileSync(path.join(TABLES,k+'.bin'),d)
  const args=['render',j.graph,'--size',j.size,'--time',String(j.time),'--out',j.png+'.tmp.png']
  for(const k of Object.keys(hashes))if(!tables[k])args.push('--table',k+'='+assets.dir+'/'+k+'.bin')
  for(const k of Object.keys(tables))args.push('--table',k+'='+path.join(TABLES,k+'.bin'))
  args.push('--preroll','collect='+(rig.steps(j.time)-1))
  execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
  fs.renameSync(j.png+'.tmp.png',j.png)
}
// Run the uncached jobs on the GPU, in agent-build batches of at most 130.
function runJobs(jobs,label) {
  const todo=[...new Map(jobs.filter(j=>!fs.existsSync(j.png)).map(j=>[j.key,j])).values()]
  console.log(`${label}: ${jobs.length} frames, ${todo.length} to render`)
  for(let i=0;i<todo.length;i+=130){
    const file=path.join(TABLES,`batch-${process.pid}-${i}.json`)
    fs.mkdirSync(TABLES,{recursive:true})
    fs.writeFileSync(file,JSON.stringify(todo.slice(i,i+130)))
    const r=spawnSync(AGENT,['--gpu-share','--mem','1','--max-wait','90','node',__filename,'batch',file],{stdio:'inherit'})
    if(r.status!==0)throw Error(`agent-build batch failed with status ${r.status}`)
  }
}
function batch(file) {
  const list=JSON.parse(fs.readFileSync(file)), t0=Date.now()
  for(const [i,j] of list.entries()){
    const t=Date.now(); renderJob(j)
    if(i%10===0)console.log(`frame ${i+1}/${list.length} ${((Date.now()-t)/1000).toFixed(2)} s`)
  }
  console.log(`batch: ${list.length} frames in ${((Date.now()-t0)/1000).toFixed(1)} s, ${((Date.now()-t0)/1000/list.length).toFixed(2)} s/frame (contended GPU)`)
}
function shotJobs(shot) {
  return Array.from({length:framesOf(shot)},(_,f)=>job(frameRows(shot,f),plan.time,plan.size))
}

// ---------- pixels (Pillow under uv)
function py(code,...args) {
  return execFileSync('uv',['run','-q','--with','pillow','--with','numpy','python','-I','-c',code,...args],{encoding:'utf8'})
}
const RGBA_HASH=`import sys,hashlib
from PIL import Image
for f in sys.argv[1:]: print(hashlib.sha256(Image.open(f).convert('RGBA').tobytes()).hexdigest())`

// ---------- commands
function match() {
  // The film's camera through the fork (rows 11-17 zero) and through fitted-native.cjs.
  const probes=[['Flight',10.625],['Flight',5],['Registry',10.625],['Wash',10.625]]
  const jobs=probes.map(([v,t])=>{
    const p=rig.pose(v,t),rows=new Float32Array(ROWS*4); rows.set(rig.pack(p,W,H))
    return {...job(rows,t,plan.size),view:v}
  })
  const native=probes.map(([v,t])=>path.join(OUT,'match',`native-${v}-${t}.png`))
  fs.mkdirSync(path.join(OUT,'match'),{recursive:true})
  const file=path.join(TABLES,'match.json'); fs.mkdirSync(TABLES,{recursive:true})
  fs.writeFileSync(file,JSON.stringify({jobs,native,probes}))
  const r=spawnSync(AGENT,['--gpu-share','--mem','1','--max-wait','90','node',__filename,'match-gpu',file],{stdio:'inherit'})
  if(r.status!==0)throw Error('match batch failed')
  const a=py(RGBA_HASH,...jobs.map(j=>j.png)).trim().split('\n'), b=py(RGBA_HASH,...native).trim().split('\n')
  const lines=probes.map(([v,t],i)=>`${v} ${t} s: fork ${a[i].slice(0,16)} native ${b[i].slice(0,16)} ${a[i]===b[i]?'MATCH':'DIFFER'}`)
  console.log(lines.join('\n'))
  fs.writeFileSync(path.join(OUT,'match','result.txt'),lines.join('\n')+'\n')
  if(a.some((h,i)=>h!==b[i]))process.exitCode=1
}
function matchGpu(file) {
  const {jobs,native,probes}=JSON.parse(fs.readFileSync(file))
  for(const j of jobs)renderJob(j)
  for(const [i,[v,t]] of probes.entries())
    execFileSync('node',['scenes/orbital_burn/fitted-native.cjs',v,String(t),plan.size,native[i]],{stdio:['ignore','ignore','inherit']})
}
// probe FILE: a JS module exporting [{name, shot, frame, camera?}] -> OUT/probe/NAME.png
function probe(file) {
  const specs=require(path.resolve(file))
  const jobs=specs.map(s=>{
    const shot=plan.shots.find(x=>x.name===s.shot)
    if(!shot)throw Error('Unknown shot '+s.shot)
    return {...job(frameRows({...shot,...s.patch},s.frame,s.camera),plan.time,s.size||plan.size),name:s.name}
  })
  runJobs(jobs,'probe')
  fs.mkdirSync(path.join(OUT,'probe'),{recursive:true})
  for(const j of jobs)fs.copyFileSync(j.png,path.join(OUT,'probe',j.name+'.png'))
}

module.exports={plan,frameRows,framesOf,hand,lever,strike,lampColour,camera,track,pose,shotJobs,job,W,H,OUT,ROWS}
if(require.main===module){
  const [cmd='all',...rest]=process.argv.slice(2)
  sourceHash.value=sourceHash()
  const commands={
    all(){const jobs=plan.shots.flatMap(shotJobs);runJobs(jobs,'shots');require('./page.cjs').build()},
    render(){runJobs(plan.shots.flatMap(shotJobs),'shots')},
    page(){require('./page.cjs').build()},
    match, probe:()=>probe(rest[0]), batch:()=>batch(rest[0]), 'match-gpu':()=>matchGpu(rest[0])
  }
  if(!commands[cmd])throw Error(`Unknown command ${cmd}: ${Object.keys(commands).join(', ')}`)
  commands[cmd]()
}

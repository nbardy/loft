#!/usr/bin/env node
// One command for the camera study. Run from anywhere, on the CPU:
//   node scenes/serenity_studies/camera/studies.cjs              measure, render what changed, rebuild the page
//   node scenes/serenity_studies/camera/studies.cjs gentle orbit only these paths (then the page)
//   node scenes/serenity_studies/camera/studies.cjs measure      the numbers only (no GPU)
//   node scenes/serenity_studies/camera/studies.cjs match        variant 0 against fitted-native.cjs
//   node scenes/serenity_studies/camera/studies.cjs still NAME[,NAME] T... [look=SECONDS]
// Each GPU batch runs under `agent-build --gpu-share`. Frames are cached by the
// hash of every input, so a rerun renders only what changed.
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const rig=require('../../orbital_burn/fitted-lens.js')()
const filmLens=require('../../orbital_burn/preview.js')
const embers=require('../embers/variants.js')
const {paths,validate,C}=require('./paths.js')
const motion=require('./motion.js')
const OUT=process.env.STUDY_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/camera')
const CACHE=path.join(OUT,'.cache')
const LOFT=path.resolve(process.env.LOFT||'target/lab/loft')
const AGENT_BUILD=path.join(os.homedir(),'.local/bin/agent-build')
const SIZE='1200x520', FPS=24, CLIP=[0,8], SHEET=[1,2,3,4,4.5,5,6,7]
// The swarm of every clip: the embers study's slow-small timing, even spread, dot ember.
const SWARM=embers.variants.find(v=>v.name==='slow-small-even').timing
const FILM_GATES=[4,6.7,5.55,7.15]
// The arms barely open before 8 s on this swarm (hinge .07 at 8 s).
const OPENING=.05
const sha=(...parts)=>{const h=createHash('sha256');for(const p of parts)h.update(typeof p==='string'?p:Buffer.from(p.buffer?p.buffer:p,p.byteOffset||0,p.byteLength));return h.digest('hex').slice(0,24)}
const mkdir=d=>{fs.mkdirSync(d,{recursive:true});return d}
const SOURCES=['camera/fitted.loft','camera/fitted_scene.loft','camera/swarm.loft','camera/view.wgsl','camera/sky.wgsl',
  'camera/motes.wgsl','camera/bore-light.wgsl','camera/swarm.wgsl','camera/gas.wgsl','camera/surface.wgsl','camera/mesh.wgsl','embers/looks.wgsl']
const round2=require('./round2.js')
const sourceHash=()=>sha(...SOURCES.map(f=>fs.readFileSync(path.join(here,'..',f))))
const {min,max,hypot,exp,log,atan,PI}=Math
const S=(a,b,x)=>{const u=max(0,min(1,(x-a)/(b-a)));return u*u*u*(u*(6*u-15)+10)}
const smooth=(a,b,t)=>{const u=max(0,min(1,(t-a)/(b-a)));return u*u*(3-2*u)}
const mix=(a,b,k)=>a.map((x,i)=>x+(b[i]-x)*k)
const sub=(a,b)=>a.map((x,i)=>x-b[i])
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]

// ---- the film's camera as a state, and a pose from any state -----------------
function filmState(t) {
  const c=filmLens(t,1,1,{})
  return {eye:c.eye,front:c.front,roll:c.roll,tangent:c.tangent,dz:c.dz}
}
// Film-time parts of the pose (sun, jet) follow the film clock, never the camera.
function onFilmClock(pose,t) {
  pose.time=t
  pose.sun=25+34*smooth(5,13,t)
  pose.jet=smooth(8.2,9.55,t)*(1-smooth(11.45,12.65,t))
  return pose
}
// Same formulas as fitted-lens.js pose('Flight'), from a state.
function poseFrom(s,t) {
  const pose=rig.pose('Flight',t)
  const range=dot(sub([0,0,-1.75],s.eye),s.front)
  if(!(range>.05))throw Error(`The lens looks away from the bulb at ${t} s`)
  Object.assign(pose,{yaw:Math.atan2(-s.front[0],-s.front[2]),pitch:Math.asin(-s.front[1]),
    aim:s.eye.map((v,i)=>v+range*s.front[i]),roll:s.roll,range,dz:s.dz,size:range*s.tangent,
    near:min(.24,.001+.038*max(0,range-.69)+.19*s.dz)})
  return pose
}

// ---- the film's motion, the retime clock --------------------------------------
let filmRate=null
// m(tau): peak px per 48 fps frame at tau, the larger of the ship-and-swarm
// peak and the whole-frame peak (stars move with turns and zoom, and a clock
// that raced through the arc would make them strobe), on a 1/96 s grid,
// widened by a running max over +-.06 s and smoothed, so the clock never
// plans on a dip between two fast frames.
function filmMotion() {
  if(filmRate)return filmRate
  const step=1/96, n=Math.round(9/step)+1
  const raw=Float64Array.from({length:n},(_,i)=>{const t=i*step
    const opts={hull:t>=FILM_GATES[0],opening:OPENING}
    return max(motion.flow(filmState(t),filmState(t+1/48),{...opts,sky:false}).peak,motion.flow(filmState(t),filmState(t+1/48),opts).peak)})
  const wide=raw.map((_,i)=>max(...raw.slice(max(0,i-6),i+7)))
  const g=[-6,-5,-4,-3,-2,-1,0,1,2,3,4,5,6].map(k=>exp(-.5*(k/6)**2)), gs=g.reduce((a,b)=>a+b)
  const m=wide.map((_,i)=>max(.25,g.reduce((s,w,k)=>s+w*wide[min(n-1,max(0,i+k-6))],0)/gs))
  filmRate={step,m,at:t=>{const x=min(n-1.001,max(0,t/step)),i=Math.floor(x);return m[i]+(m[i+1]-m[i])*(x-i)}}
  return filmRate
}
// Integrate dtau/dt = g(t)/m(tau) from a to b; returns tau at b and the table.
function integrate(a,b,ease,top) {
  const m=filmMotion().at, L=b-a, e=ease*L, h=1/960
  const g=t=>{const w=S(0,e,t-a)*S(0,e,b-t);return (1-w)*m(t)+w*top}
  const table=[[a,a]]
  let t=a, tau=a
  while(t<b-1e-9) {
    const dt=min(h,b-t)
    const k1=g(t)/m(tau), k2=g(t+dt)/m(tau+dt*k1)
    tau+=dt*(k1+k2)/2; t+=dt; table.push([t,tau])
  }
  return {tau,table}
}
const bisect=(f,lo,hi,want,rising)=>{for(let i=0;i<60;i++){const mid=(lo+hi)/2;(f(mid)<want)===rising?lo=mid:hi=mid}return (lo+hi)/2}
function solveClock(p) {
  let [a,b]=p.span, top=p.cap
  if(a===null)a=bisect(x=>integrate(x,b,p.ease,top).tau,.05,b-1,b,false)
  else if(b===null)b=bisect(x=>integrate(a,x,p.ease,top).tau-x,a+1,8.2,0,true)
  else top=bisect(x=>integrate(a,b,p.ease,x).tau,.01,400,b,true)
  const {tau,table}=integrate(a,b,p.ease,top)
  if(Math.abs(tau-b)>1e-4)throw Error(`${p.name}: the clock cannot rejoin at ${b} s (reaches ${tau.toFixed(3)})`)
  for(let i=1;i<table.length;i++)if(!(table[i][1]>table[i-1][1]))throw Error(`${p.name}: the clock runs backwards`)
  const lookup=(t,from,to)=>{
    if(t<=table[0][from])return t-table[0][from]+table[0][to]
    if(t>=table.at(-1)[from])return t-table.at(-1)[from]+table.at(-1)[to]
    let lo=0,hi=table.length-1
    while(hi-lo>1){const mid=(lo+hi)>>1;table[mid][from]<=t?lo=mid:hi=mid}
    const [x0,y0]=[table[lo][from],table[lo][to]],[x1,y1]=[table[hi][from],table[hi][to]]
    return y0+(y1-y0)*(t-x0)/(x1-x0)
  }
  return {span:[a,b],top,tau:t=>lookup(t,0,1),inverse:x=>lookup(x,1,0)}
}

// ---- side paths: C1 cubic through keys, blended with the film ------------------
// The film's camera as spline values: eye, aim point, log tangent, roll.
function filmValues(t) {
  const f=filmState(t)
  return [...f.eye,...f.eye.map((e,i)=>e+max(.3,dot(sub(C,f.eye),f.front))*f.front[i]),log(f.tangent),f.roll]
}
function spline(keys,t) {
  const n=keys.length, T=keys.map(k=>k[0])
  const V=keys.map(k=>k[1]==='film'?filmValues(k[0]):[...k[1],...k[2],log(2*Math.tan(k[3]*PI/360)),k[4]])
  // A film key moves at the film's rate; the first key starts at rest.
  const slope=i=>keys[i][1]==='film'?filmValues(T[i]+.005).map((x,j)=>(x-filmValues(T[i]-.005)[j])/.01)
    :i===0?V[0].map(()=>0):i===n-1?V[i].map((x,j)=>(x-V[i-1][j])/(T[i]-T[i-1]))
    :V[i].map((_,j)=>(V[i+1][j]-V[i-1][j])/(T[i+1]-T[i-1]))
  if(t<=T[0])return V[0]
  if(t>=T[n-1])return V[n-1].map((x,j)=>x+slope(n-1)[j]*(t-T[n-1]))
  let i=0; while(T[i+1]<t)i++
  const d=T[i+1]-T[i], u=(t-T[i])/d, m0=slope(i), m1=slope(i+1)
  const h00=2*u**3-3*u*u+1,h10=u**3-2*u*u+u,h01=-2*u**3+3*u*u,h11=u**3-u*u
  return V[i].map((x,j)=>h00*x+h10*d*m0[j]+h01*V[i+1][j]+h11*d*m1[j])
}
function sideState(p,t) {
  const k=(p.leave?S(p.leave[0],p.leave[1],t):1)*(1-S(p.join[0],p.join[1],t))
  if(k===0)return filmState(t)
  const v=mix(filmValues(t),spline(p.keys,t),k), eye=v.slice(0,3)
  return {eye,front:motion.norm(sub(v.slice(3,6),eye)),roll:v[7],tangent:exp(v[6]),dz:filmState(t).dz}
}
// The lens is in the throat, inside the bulb, until it passes the lip.
const inThroat=e=>e[2]>-2.262&&hypot(e[0],e[1])<.08

// ---- one handler per kind: pose(t), gates and the clock -------------------------
const handlers={
  film(p) {
    return {pose:t=>rig.pose('Flight',t),state:filmState,gates:FILM_GATES}
  },
  retime(p) {
    const clock=solveClock(p)
    const gates=FILM_GATES.map(clock.inverse)
    return {clock,gates,state:t=>filmState(clock.tau(t)),
      pose:t=>onFilmClock(rig.pose('Flight',clock.tau(t)),t)}
  },
  side(p,look) {
    let h=0
    if(inThroat(sideState(p,0).eye)) {
      for(let t=0;t<=8;t+=1/960)if(!inThroat(sideState(p,t).eye)){h=t;break}
      if(!h)throw Error(`${p.name}: the lens never leaves the throat`)
    }
    const gates=[h,h+(look??p.look??2.7),FILM_GATES[2],FILM_GATES[3]]
    return {gates,state:t=>sideState(p,t),
      pose:t=>t>=p.join[1]?rig.pose('Flight',t):poseFrom(sideState(p,t),t)}
  },
}
function camera(p,look) {
  const handler=handlers[p.kind]
  if(!handler)throw Error(`Unknown path kind ${p.kind} in ${p.name}`)
  return handler(p,look)
}
// Lens rows 0-10 as the film packs them, row 11 the camera gates. Before
// every gate and after every gate, the film's gates draw the same picture:
// use them there, so frames on the film's path share the original's cache.
function lensBytes(cam,t,set=round2.FILM) {
  const pose=cam.pose(t); pose.pass=0; pose.local=0
  const [w,h]=SIZE.split('x').map(Number)
  const all=[...cam.gates,...FILM_GATES]
  const gates=t>=max(...all)||t<min(...all)?FILM_GATES:cam.gates
  const lens=new Float32Array(60)
  lens.set(rig.pack(pose,w,h)); lens.set(gates,44)
  // Row 12: the gas seen through the glass; row 13: the embers (round2.js).
  lens.set([set.gas,set.local,set.haze,0,set.size,set.gain,set.cue,set.strike],48)
  // Row 14: the arms' opening for this shot (mesh.wgsl); negative is the film.
  lens.set(set.arms?[...set.arms,0]:[-1,0,0,0],56)
  return {lens,gear:rig.gearRows(pose.fold)}
}

// ---- dials (as in ../embers/studies.cjs) -----------------------------------------
const filmStretch=speed=>Math.min(1.65-.15*smooth(.32,.4,speed),.8/speed)
function dials(timing,look=0,set=round2.FILM) {
  const d=new Float32Array(266*4)
  d.set(rig.dials(timing))
  d[6]=timing.lead
  d.set([timing.stretch??filmStretch(timing.speed),timing.cap,timing.quantum,timing.linger],261*4)
  d.set([0,1,2,3].map(k=>timing.cues[k]??-1),262*4)
  if(timing.pin!==null)throw Error('Pinned timings need the trace; the camera study uses unpinned swarms')
  d.set([1e4,1,embers.ORIGINAL.lead-1,0],263*4)
  d.set([look,timing.edge??0,timing.pilot??0,0],264*4)
  d.set(set.station??[0,0],265*4)
  return d
}

// ---- frames and batches -----------------------------------------------------------
const pending=[]
function writeBin(kind,data) {
  const f=path.join(mkdir(path.join(CACHE,kind)),sha(data)+'.bin')
  if(!fs.existsSync(f))fs.writeFileSync(f,data)
  return f
}
let sources=null
function frame(cam,t,timing=SWARM,set=round2.FILM) {
  sources??=sourceHash()
  const d=dials(timing,0,set), {lens,gear}=lensBytes(cam,t,set)
  const key=sha(sources,d,lens,gear,String(t),SIZE)
  const out=path.join(mkdir(path.join(CACHE,'frames')),key+'.png')
  if(!fs.existsSync(out))pending.push({t,out,dials:writeBin('dials',d),lens:writeBin('lens',lens),gear:writeBin('gear',gear),
    preroll:'collect='+(timing.lead+Math.round(96*t)-1)})
  return out
}
function runBatch(file) {
  const jobs=JSON.parse(fs.readFileSync(file,'utf8'))
  const {prepare,dir}=require('../../orbital_burn/fitted-assets.cjs')
  const {hashes}=prepare()
  const trace=writeBin('trace',new Float32Array(8))
  for(const [i,job] of jobs.entries()) {
    const graph='scenes/serenity_studies/camera/'+(job.probe?'probe.loft':'fitted.loft')
    const args=['render',graph,'--size',job.probe?'2048x96':SIZE,'--time',String(job.t),'--out',job.out+'.tmp.png',
      '--table','Dials='+job.dials,'--table','Trace='+trace,'--preroll',job.preroll]
    if(!job.probe) {
      args.push('--table','Lens='+job.lens,'--table','Gear='+job.gear)
      for(const key of Object.keys(hashes))args.push('--table',key+'='+dir+'/'+key+'.bin')
    }
    execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
    fs.renameSync(job.out+'.tmp.png',job.out)
    process.stdout.write(`\r${path.basename(file)} ${i+1}/${jobs.length}`)
  }
  process.stdout.write('\n')
}
// Batches of at most 150 frames (about 2.5 s each), so one GPU job stays under ten minutes.
function flush(label) {
  while(pending.length) {
    const jobs=pending.splice(0,+(process.env.STUDY_BATCH||150))
    const file=path.join(mkdir(path.join(CACHE,'batches')),label+'-'+sha(JSON.stringify(jobs))+'.json')
    fs.writeFileSync(file,JSON.stringify(jobs))
    console.log(`${label}: ${jobs.length} renders`)
    execFileSync(AGENT_BUILD,['--gpu-share','--mem','1','--max-wait','120','node',__filename,'--batch',file],{stdio:'inherit'})
  }
}

// ---- measurement ---------------------------------------------------------------------
// Per 48 fps frame: distance to the bulb, vertical field, peak px per frame of
// the ship and swarm at 48 and 24 fps (2400 wide), the same with the sky, the fastest ember, the lens's clearance from
// the ship and whether the near plane cuts it.
function measure(p,cam) {
  const rows=[]
  for(let f=0;f<=8.5*48;f++) {
    const t=f/48, a=cam.state(t), b=cam.state(t+1/48), c=cam.state(t+1/24)
    const hull=t>=cam.gates[0]
    const m48=motion.flow(a,b,{hull,opening:OPENING,sky:false}), m24=motion.flow(a,c,{hull,opening:OPENING,sky:false})
    const all48=motion.flow(a,b,{hull,opening:OPENING})
    const near=cam.pose(t).near
    const room=hull?motion.clearance(a,near,OPENING):{distance:null,clips:false}
    rows.push({t,range:hypot(...sub(a.eye,C)),vfov:2*atan(a.tangent/2)*180/PI,peak48:m48.peak,median48:m48.median,
      ember48:m48.ember,peak24:m24.peak,all48:all48.peak,clearance:room.distance,clips:room.clips,near})
  }
  return rows
}
// Where a path rejoins the film and how well: the largest jump in position,
// velocity and direction rate across the last frame boundary at the rejoin.
function rejoin(p,cam) {
  const at=p.kind==='retime'?cam.clock.span[1]:p.kind==='side'?p.join[1]:null
  if(at===null)return null
  const d=1/96, s=t=>cam.state(t), f=filmState
  const vel=(g,t)=>sub(g(t+d).eye,g(t-d).eye).map(x=>x/(2*d))
  const turn=(g,t)=>sub(g(t+d).front,g(t-d).front).map(x=>x/(2*d))
  return {at,
    position:hypot(...sub(s(at).eye,f(at).eye)),
    velocity:[hypot(...vel(s,at-d)),hypot(...vel(f,at+d))],
    turn:[hypot(...turn(s,at-d)),hypot(...turn(f,at+d))],
    direction:Math.acos(min(1,dot(s(at).front,f(at).front)))}
}

// ---- clips, sheets and the page -------------------------------------------------------------
function encodeClip(name,frames) {
  const out=path.join(mkdir(path.join(OUT,'clips')),name+'.mp4')
  const stamp=out+'.key', key=sha(...frames)
  if(fs.existsSync(out)&&fs.existsSync(stamp)&&fs.readFileSync(stamp,'utf8')===key)return out
  const list=path.join(CACHE,name+'.txt')
  fs.writeFileSync(list,frames.map(f=>`file '${f}'\nduration ${1/FPS}`).join('\n')+`\nfile '${frames.at(-1)}'\n`)
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',list,'-r',String(FPS),'-c:v','libsvtav1',
    '-preset','10','-crf','42','-pix_fmt','yuv420p',out],{env:{...process.env,SVT_LOG:'1'}})
  fs.writeFileSync(stamp,key)
  return out
}
function webp(src,name,width=600) {
  const out=path.join(mkdir(path.join(OUT,'stills')),name+'.webp')
  execFileSync('cwebp',['-quiet','-q','95','-resize',String(width),'0',src,'-o',out])
  return out
}
// One sheet image for judging at a glance: a row per path, the SHEET times across.
function sheetImage(rows) {
  const out=path.join(mkdir(path.join(OUT,'sheets')),'sheet.webp')
  const inputs=rows.flatMap(r=>r.map(f=>['-i',f])).flat()
  const n=rows.length, k=SHEET.length
  const filter=rows.map((r,i)=>r.map((_,j)=>`[${i*k+j}]scale=400:-1[c${i}_${j}]`).join(';')+';'+
    r.map((_,j)=>`[c${i}_${j}]`).join('')+`hstack=${k}[r${i}]`).join(';')+';'+rows.map((_,i)=>`[r${i}]`).join('')+`vstack=${n}`
  const png=path.join(CACHE,'sheet.png')
  execFileSync('ffmpeg',['-v','error','-y',...inputs,'-filter_complex',filter,png])
  execFileSync('cwebp',['-quiet','-q','95',png,'-o',out])
  return out
}
function svgPlot(series,key,{label,log:useLog=false,ymax}) {
  const w=760,h=220,l=46,b=24,colors=['#ddd','#f2a541','#e4572e','#a23b72','#3fa7d6','#59cd90','#8f6bd6','#e0c34a']
  const ys=series.flatMap(s=>s.rows.map(r=>r[key])).filter(v=>v>0)
  const top=ymax??max(...ys), bottom=useLog?max(.05,min(...ys)):0
  const Y=v=>useLog?h-b-(log(max(bottom,v))-log(bottom))/(log(top)-log(bottom))*(h-b-8):h-b-min(v,top)/top*(h-b-8)
  const X=t=>l+t/8.5*(w-l-8)
  let s=`<svg viewBox="0 0 ${w} ${h}" width="${w}" height="${h}"><rect width="${w}" height="${h}" fill="#111"/>`
  for(let t=0;t<=8;t++)s+=`<line x1="${X(t)}" x2="${X(t)}" y1="8" y2="${h-b}" stroke="#333"/><text x="${X(t)}" y="${h-6}" fill="#888" font-size="11" text-anchor="middle">${t}s</text>`
  const ticks=useLog?[.1,.3,1,3,10].filter(v=>v>=bottom&&v<=top):[0,.25,.5,.75,1].map(f=>+(f*top).toPrecision(2))
  for(const v of ticks)s+=`<line x1="${l}" x2="${w-8}" y1="${Y(v)}" y2="${Y(v)}" stroke="#2a2a2a"/><text x="${l-4}" y="${Y(v)+4}" fill="#888" font-size="11" text-anchor="end">${v}</text>`
  series.forEach((ser,i)=>{
    const pts=ser.rows.filter(r=>r[key]!==null).map(r=>`${X(r.t).toFixed(1)},${Y(r[key]).toFixed(1)}`).join(' ')
    s+=`<polyline points="${pts}" fill="none" stroke="${colors[i%colors.length]}" stroke-width="${i?1.4:2.2}"/>`
    s+=`<text x="${w-12}" y="${18+13*i}" fill="${colors[i%colors.length]}" font-size="11" text-anchor="end">${ser.name}</text>`
  })
  return s+`<text x="${l+4}" y="20" fill="#bbb" font-size="12">${label}</text></svg>`
}
function page(entries) {
  const esc=s=>String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))
  const rel=f=>path.relative(OUT,f)
  const fmt=(v,d=1)=>v===null||v===undefined?'–':v.toFixed(d)
  let html=`<!doctype html><meta charset="utf-8"><title>Serenity camera study</title>
<style>body{background:#0b0b0b;color:#ddd;font:14px/1.45 system-ui,sans-serif;margin:24px;max-width:1300px}
h1,h2{font-weight:600}video{width:600px;height:260px;background:#000}.clip{display:inline-block;margin:0 14px 18px 0;vertical-align:top;width:600px}
.name{font-weight:600;color:#fff}.line{color:#aaa}table{border-collapse:collapse}td,th{padding:3px 8px;border-bottom:1px solid #222;text-align:right}
td:first-child,th:first-child{text-align:left}.sheet img{width:150px;display:block}.sheet td{padding:2px}.weak li{margin-bottom:6px}</style>
<h1>Opening camera study</h1>
<p>The first eight seconds of the Serenity film with the slow-small, even swarm (plain dot ember) on every path. A: the film's move on a new clock. B: new paths that look into the glass from the side. Every path rejoins the film's camera, which is unchanged from there to 18 s. Clips are 1200x520 at 24 fps; numbers are at 2400 wide.</p>
<h2>Clips, 0 to 8 s</h2>`
  for(const e of entries)html+=`<div class="clip">${e.clip?`<video src="${rel(e.clip)}" controls loop muted preload="metadata"></video>`:'<p>(not rendered)</p>'}
<div class="name">${esc(e.name)} <span class="line">(${e.kind})</span></div><div class="line">${esc(e.line)}</div></div>`
  html+=`<h2>Sheet</h2><p>Frames at ${SHEET.join(', ')} s. <a href="sheets/sheet.webp">One image</a>.</p><table class="sheet"><tr><th></th>${SHEET.map(t=>`<th>${t} s</th>`).join('')}</tr>`
  for(const e of entries)html+=`<tr><td class="name">${esc(e.name)}</td>${SHEET.map(t=>`<td>${e.stills?.[t]?`<img src="${rel(e.stills[t])}">`:''}</td>`).join('')}</tr>`
  html+=`</table><h2>Motion and distance</h2>`
  html+=svgPlot(entries,'peak48',{label:'ship and swarm: peak px per frame, 48 fps, 2400 wide (99th percentile of 50 px cells)'})
  html+=svgPlot(entries,'all48',{label:'with the sky: peak px per frame, 48 fps (stars move with turns and zoom)'})
  html+=svgPlot(entries,'range',{label:'distance from the lens to the middle of the bulb (units, log)',log:true})
  html+=svgPlot(entries,'vfov',{label:'vertical field of view (degrees)'})
  html+=`<table><tr><th>path</th><th>peak px/frame 48 fps</th><th>at</th><th>peak px/frame 24 fps</th><th>with sky, 48 fps</th><th>fastest ember px/frame 48</th><th>closest to ship</th><th>near plane cuts</th><th>rejoins at</th><th>jump in position</th><th>speed before/after</th><th>turn rate before/after (rad/s)</th></tr>`
  for(const e of entries) {
    const top=e.rows.reduce((a,r)=>r.peak48>a.peak48?r:a), j=e.rejoin
    const room=e.rows.filter(r=>r.clearance!==null)
    html+=`<tr><td>${esc(e.name)}</td><td>${fmt(top.peak48)}</td><td>${fmt(top.t,2)} s</td><td>${fmt(max(...e.rows.map(r=>r.peak24)))}</td><td>${fmt(max(...e.rows.map(r=>r.all48)))}</td><td>${fmt(max(...e.rows.map(r=>r.ember48)))}</td>
<td>${fmt(min(...room.map(r=>r.clearance)),3)}</td><td>${e.rows.some(r=>r.clips)?'yes':'no'}</td><td>${j?fmt(j.at,2)+' s':'–'}</td><td>${j?j.position.toExponential(1):'–'}</td>
<td>${j?fmt(j.velocity[0],3)+' / '+fmt(j.velocity[1],3):'–'}</td><td>${j?fmt(j.turn[0],3)+' / '+fmt(j.turn[1],3):'–'}</td></tr>`
  }
  html+=`</table><h2>Weak spots</h2><div class="weak">${fs.existsSync(path.join(here,'WEAK.html'))?fs.readFileSync(path.join(here,'WEAK.html'),'utf8'):''}</div>`
  fs.writeFileSync(path.join(OUT,'index.html'),html)
  console.log(path.join(OUT,'index.html'))
}

// ---- commands ----------------------------------------------------------------------
function match(times=[2,5.6,10.25]) {
  const cam=camera(paths[0])
  const forks=times.map(t=>frame(cam,t,embers.ORIGINAL))
  flush('match')
  const rgba=f=>sha(execFileSync('ffmpeg',['-v','error','-i',f,'-f','rawvideo','-pix_fmt','rgba','-'],{maxBuffer:1<<26}))
  const refs=times.map(t=>path.join(mkdir(path.join(CACHE,'reference')),`native-${t}.png`))
  const missing=times.map((t,i)=>[t,refs[i]]).filter(([,f])=>!fs.existsSync(f))
  // All missing references in one GPU job.
  if(missing.length)execFileSync(AGENT_BUILD,['--gpu-share','--mem','1','--max-wait','120','sh','-c',
    missing.map(([t,f])=>`node scenes/orbital_burn/fitted-native.cjs Flight ${t} ${SIZE} '${f}'`).join(' && ')],{stdio:'inherit'})
  const rows=times.map((t,i)=>({t,fork:rgba(forks[i]),original:rgba(refs[i])}))
  for(const r of rows)r.equal=r.fork===r.original
  fs.writeFileSync(path.join(mkdir(OUT),'match.json'),JSON.stringify(rows,null,1))
  console.table(rows)
  if(!rows.every(r=>r.equal))process.exitCode=1
}
function still(names,args) {
  const look=args.find(a=>a.startsWith('look='))
  const times=args.filter(a=>!a.startsWith('look=')).map(Number)
  const chosen=names.split(',').map(name=>{const p=paths.find(x=>x.name===name);if(!p)throw Error('Unknown path '+name);return validate(p)})
  const frames=chosen.flatMap(p=>{const cam=camera(p,look?Number(look.slice(5)):undefined);return times.map(t=>[p.name,t,frame(cam,t)])})
  flush('still')
  for(const [name,t,f] of frames) {
    const out=path.join(mkdir(path.join(OUT,'probe')),`${name}-${t}${look?'-'+look:''}.png`)
    fs.copyFileSync(f,out); console.log(out)
  }
}
function study(argv,render) {
  for(const p of paths)validate(p)
  for(const name of argv)if(!paths.some(p=>p.name===name))throw Error('Unknown path '+name)
  const chosen=argv.length?paths.filter(p=>argv.includes(p.name)):paths
  const clipTimes=Array.from({length:(CLIP[1]-CLIP[0])*FPS},(_,i)=>CLIP[0]+i/FPS)
  const entries=[], numbers={}
  for(const p of paths) {
    const cam=camera(p)
    const rows=measure(p,cam), j=rejoin(p,cam)
    const frames=clipTimes.map(t=>frame(cam,t))
    if(render&&chosen.includes(p))flush(p.name)
    else pending.length=0
    const entry={name:p.name,kind:p.kind,line:p.line,rows,rejoin:j,gates:cam.gates}
    if(cam.clock)entry.clock={span:cam.clock.span,top:cam.clock.top}
    if(frames.every(f=>fs.existsSync(f))) {
      entry.clip=encodeClip(p.name,frames)
      entry.stills=Object.fromEntries(SHEET.map(t=>[t,webp(frames[Math.round(t*FPS)],`${p.name}-${t}`)]))
    }
    entries.push(entry)
    const top=rows.reduce((a,r)=>r.peak48>a.peak48?r:a)
    numbers[p.name]={peak48:+top.peak48.toFixed(1),at:top.t,peak24:+max(...rows.map(r=>r.peak24)).toFixed(1),all48:+max(...rows.map(r=>r.all48)).toFixed(1),
      closest:+min(...rows.filter(r=>r.clearance!==null).map(r=>r.clearance)).toFixed(3),clips:rows.some(r=>r.clips),
      rejoin:j,gates:cam.gates.map(g=>+g.toFixed(3)),clock:entry.clock}
    console.log(p.name,JSON.stringify(numbers[p.name]))
  }
  fs.writeFileSync(path.join(mkdir(OUT),'numbers.json'),JSON.stringify({numbers,series:entries.map(e=>({name:e.name,rows:e.rows}))}))
  const done=entries.filter(e=>e.stills)
  if(done.length)sheetImage(done.map(e=>SHEET.map(t=>e.stills[t])))
  page(entries)
}
// ---- round 2: what is seen through the glass ---------------------------------
const OUT2=process.env.STUDY_OUT2||path.join(os.homedir(),'git/loft/out/serenity-studies/camera-round2')
const SHEET2=[1,2,3,4,5,6,7], AXIAL=[2,3.9]
const timingOf=name=>{const v=embers.variants.find(x=>x.name===name);if(!v)throw Error('Unknown timing '+name);return v.timing}
const pathOf=name=>{const p=paths.find(x=>x.name===name);if(!p)throw Error('Unknown path '+name);return validate(p)}
// The swarm alone for 2047 ticks: the drive (pressure, light, heat, opening) per tick.
function probeDrive(timing,set) {
  sources??=sourceHash()
  const d=dials(timing,0,set)
  const key=sha(sources,fs.readFileSync(path.join(here,'probe.loft')),fs.readFileSync(path.join(here,'probe.wgsl')),d)
  const out=path.join(mkdir(path.join(CACHE,'probes')),key+'.png')
  if(!fs.existsSync(out))pending.push({probe:true,t:0,out,dials:writeBin('dials',d),preroll:'record=2046'})
  return out
}
function readDrive(png,timing) {
  const raw=execFileSync('ffmpeg',['-v','error','-i',png,'-f','rawvideo','-pix_fmt','rgb24','-'],{maxBuffer:1<<26})
  const n=raw.length/6, w=new Uint32Array(n)
  for(let k=0;k<n;k++)w[k]=(raw[6*k]|raw[6*k+1]<<8|raw[6*k+2]<<16|raw[6*k+3]<<24)>>>0
  const f=new Float32Array(w.buffer), names=['pressure','light','charge','hinge','hingeSpeed','heat','opening']
  // Row r holds tick r+1, film time (r+1-lead)/96.
  const at=t=>{const r=timing.lead+Math.round(96*t)-1;return Object.fromEntries(names.map((k,i)=>[k,f[32*r+i]]))}
  return {at}
}
// mode: 'stills' (sheet, axial, probes), 'clips' (everything), 'page' (render
// nothing, build from what exists), or 'only:NAME' (the clip of one variant).
function roundRun(T,R,mode) {
  const only=mode.startsWith('only:')?mode.slice(5):null
  const old=fs.existsSync(path.join(R.out,'manifest.json'))?JSON.parse(fs.readFileSync(path.join(R.out,'manifest.json'),'utf8')):null
  const all=[...T.variants,...T.stillsOnly]
  for(const v of all)T.validate(v.settings,v.name)
  const clipTimes=Array.from({length:(R.clip[1]-R.clip[0])*FPS},(_,i)=>R.clip[0]+i/FPS)
  const plan=all.filter(v=>!v.reference).map(v=>{
    const cam=camera(pathOf(v.path)), timing=timingOf(v.timing)
    const wantClip=only?v.name===only:mode==='page'?v.name!=='no-gas':mode!=='stills'&&!T.stillsOnly.includes(v)
    const clip=wantClip?clipTimes.map(t=>frame(cam,t,timing,v.settings)):null
    const sheet=Object.fromEntries(R.sheet.map(t=>[t,frame(cam,t,timing,v.settings)]))
    return {v,clip,sheet}
  })
  const film=camera(paths[0])
  const axial=T.axial.map(([name,set])=>({name,set,frames:Object.fromEntries(AXIAL.map(t=>[t,frame(film,t,SWARM,set)]))}))
  const drive=T.drives
    .map(([timing,set])=>({timing,fill:set.station!==null,png:probeDrive(timingOf(timing),set)}))
  if(only){const keep=pending.splice(0).filter(j=>plan.find(p=>p.v.name===only).clip.includes(j.out));pending.push(...keep)}
  if(mode==='page')pending.length=0
  else flush(R.label+'-'+(only??mode))
  mkdir(R.out)
  // Round 1 references: copied, not rendered again.
  // reference: [earlier output folder, its clip name], copied in, not rendered.
  for(const v of T.variants.filter(v=>v.reference)) {
    const [dir,name]=v.reference, from=path.join(path.dirname(R.out),dir)
    fs.copyFileSync(path.join(from,'clips',name+'.mp4'),path.join(mkdir(path.join(R.out,'clips')),v.name+'.mp4'))
    for(const t of R.sheet){const src=path.join(from,'stills',`${name}-${t}.webp`);if(fs.existsSync(src))fs.copyFileSync(src,path.join(mkdir(path.join(R.out,'stills')),`${v.name}-${t}.webp`))}
  }
  // A missing frame keeps the still from an earlier pass, if there is one, marked early.
  const early=new Set()
  const still=(src,name,width=600)=>{const out=path.join(mkdir(path.join(R.out,'stills')),name+'.webp')
    if(fs.existsSync(src)){execFileSync('cwebp',['-quiet','-q','95','-resize',String(width),'0',src,'-o',out]);return out}
    if(fs.existsSync(out)){early.add(out);return out}
    return null}
  const entries=T.variants.map(v=>{
    const p=plan.find(x=>x.v===v)
    const e={name:v.name,line:v.line,path:v.path,timing:v.timing,settings:v.settings}
    if(v.reference){e.clip=path.join(R.out,'clips',v.name+'.mp4');e.stills=Object.fromEntries(R.sheet.map(t=>[t,path.join(R.out,'stills',`${v.name}-${t}.webp`)]).filter(([,f])=>fs.existsSync(f)));return e}
    if(p.clip&&p.clip.every(f=>fs.existsSync(f))){const c=encodeClip(v.name,p.clip);const dst=path.join(mkdir(path.join(R.out,'clips')),v.name+'.mp4');fs.copyFileSync(c,dst);e.clip=dst}
    e.stills=Object.fromEntries(R.sheet.map(t=>[t,still(p.sheet[t],`${v.name}-${t}`)]))
    e.full=Object.fromEntries(R.sheet.map(t=>[t,p.sheet[t]]))
    return e
  })
  for(const p of plan.filter(p=>T.stillsOnly.includes(p.v)))
    entries.push({name:p.v.name,line:p.v.line,path:p.v.path,timing:p.v.timing,settings:p.v.settings,stillsOnly:!(p.clip&&p.clip.every(f=>fs.existsSync(f))),
      clip:p.clip&&p.clip.every(f=>fs.existsSync(f))?(()=>{const dst=path.join(mkdir(path.join(R.out,'clips')),p.v.name+'.mp4');fs.copyFileSync(encodeClip(p.v.name,p.clip),dst);return dst})():null,
      stills:Object.fromEntries(R.sheet.map(t=>[t,still(p.sheet[t],`${p.v.name}-${t}`)])),full:p.sheet})
  const ax=axial.map(a=>({name:a.name,stills:Object.fromEntries(AXIAL.map(t=>[t,still(a.frames[t],`axial-${a.name}-${t}`)])),full:a.frames}))
  // The drive does not depend on the glass or the embers: an earlier probe of the same swarm stands.
  const drives=!drive.length?[]:drive.every(d=>fs.existsSync(d.png))?drive.map(d=>{const r=readDrive(d.png,timingOf(d.timing));return {...d,rows:[2,4,6,8,10,12].map(t=>({t,...r.at(t)}))}}):old.drives
  for(const e of [...entries,...ax])e.early=Object.values(e.stills).some(f=>early.has(f))
  fs.writeFileSync(path.join(R.out,'manifest.json'),JSON.stringify({entries,axial:ax,drives,sheet:R.sheet,axialTimes:AXIAL,page:R.page},null,1))
  // The page itself is assembled by round2-page.cjs from the manifest.
  execFileSync('node',[path.join(here,'round2-page.cjs'),path.join(R.out,'manifest.json')],{stdio:'inherit'})
}
const ROUNDS={
  round2:{table:'./round2.js',label:'round2',out:OUT2,sheet:SHEET2,clip:[0,8],
    page:{title:'Camera study, round 2: seeing the embers through the glass',notes:'round2-notes.html',weak:'round2-weak.html'}},
  round3:{table:'./round3.js',label:'round3',out:path.join(path.dirname(OUT2),'camera-round3'),sheet:[.5,1,2,3,3.9,4.5],clip:[0,5],
    page:{title:'Camera study, round 3: beside, opened and closer',notes:'round3-notes.html',weak:'round3-weak.html'}},
}
function main(argv) {
  if(ROUNDS[argv[0]]){const R=ROUNDS[argv[0]];return roundRun(require(R.table),R,argv[1]??'clips')}
  if(argv[0]==='--batch')return runBatch(argv[1])
  if(argv[0]==='match')return match()
  if(argv[0]==='still')return still(argv[1],argv.slice(2))
  if(argv[0]==='measure')return study([],false)
  return study(argv,true)
}
main(process.argv.slice(2))

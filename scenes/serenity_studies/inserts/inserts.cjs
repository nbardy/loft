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
const plan=require('./shots.js')
const OUT=path.resolve(process.env.INSERTS_OUT||path.join(HOME,'out/serenity-studies',plan.out))
const CACHE=path.join(OUT,'.cache')
// Parallel shots share the baked hull but each worker replaces Lens and Gear.
const TABLES=path.resolve(process.env.INSERTS_TABLES||path.join(ROOT,'out/inserts-tables'))
const GRAPH='scenes/serenity_studies/inserts/fitted.loft'
const LOFT=process.env.LOFT||path.join(ROOT,'target/lab/loft')
const AGENT=path.join(os.homedir(),'.local/bin/agent-build')
const rig=require('../../orbital_burn/fitted-lens.js')()
const {fittedAxes}=require('../../orbital_burn/framing.js')
const assets=require('../../orbital_burn/fitted-assets.cjs')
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
  // {cam: name} recalls a named view from cameras.js (other fields override).
  if(key.cam){const c=require('./cameras.js')[key.cam];if(!c)throw Error('Unknown camera '+key.cam);key={...c,...key,cam:undefined}}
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
  // `look: [yaw, pitch]` (radians; yaw toward +x, the screen's left when
  // looking forward; pitch up) may stand for `target`, 0.2 ahead.
  const target=key.target??(key.look&&add(key.eye,mul([Math.sin(key.look[0])*Math.cos(key.look[1]),Math.sin(key.look[1]),Math.cos(key.look[0])*Math.cos(key.look[1])],.2)))
  for(const [k,v] of [['eye',key.eye],['target',target],['lens',key.lens]])if(v===undefined)throw Error('Camera key needs view or eye/target(or look)/lens: missing '+k)
  return {eye:key.eye,target,lens:key.lens,roll:key.roll??0,aperture:key.aperture??0,
    near:key.near??.25,exposure:key.exposure??1,fixed:{sun:key.sun??0,world:key.world??0}}
}
const flat=c=>[...c.eye,...c.target,Math.log(c.lens),c.roll,c.aperture,Math.log(c.near),c.exposure]
// C1 cubic Hermite through every key, tangents by finite differences;
// the end tangents are `ends` times the chord slope.
function track(shot,u) {
  const ks=shot.keys.map(k=>({u:k.u,v:flat(camera(k))})), n=ks.length
  if(n<2||ks[0].u!==0||ks[n-1].u!==1)throw Error(shot.name+': keys must start at u=0 and end at u=1')
  const slope=(i,j)=>mul(sub(ks[j].v,ks[i].v),1/(ks[j].u-ks[i].u))
  const start=mul(slope(0,1),shot.ends[0]),end=mul(slope(n-2,n-1),shot.ends[1])
  function tan(i) {
    if(i===0)return start
    if(i===n-1)return end
    if(!shot.clamped)return slope(i-1,i+1)
    // Equate accelerations on the two sides of the grip. The far chord
    // alone kept velocity continuous but made the dolly jerk at frame 84.
    if(n!==3)throw Error('Clamped dolly needs one interior key')
    const h=ks[1].u
    return mul(add(mul(sub(mul(slope(0,1),3),start),1-h),
                   mul(sub(mul(slope(1,2),3),end),h)),.5)
  }
  let i=0; while(i<n-2&&u>ks[i+1].u)i++
  const h=ks[i+1].u-ks[i].u, t=clamp01((u-ks[i].u)/h)
  const h00=2*t**3-3*t*t+1,h10=t**3-2*t*t+t,h01=-2*t**3+3*t*t,h11=t**3-t*t
  const v=ks[i].v.map((_,j)=>h00*ks[i].v[j]+h10*h*tan(i)[j]+h01*ks[i+1].v[j]+h11*h*tan(i+1)[j])
  return {eye:v.slice(0,3),target:v.slice(3,6),lens:Math.exp(v[6]),roll:v[7],aperture:v[8],near:Math.exp(v[9]),
    exposure:v[10],fixed:camera(shot.keys[0]).fixed}
}
// `sun:'film'` takes the film camera's sun at this story time.
function pose(c,time=plan.time) {
  const d=sub(c.target,c.eye),range=len(d),f=mul(d,1/range)
  const fixed={...c.fixed,sun:c.fixed.sun==='film'?rig.pose('Flight',time).sun:c.fixed.sun}
  return {...rig.pose('Wash',time),view:'insert',...fixed,yaw:Math.atan2(-f[0],-f[2]),pitch:Math.asin(-f[1]),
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

// ---------- the cockpit: glow, flicker, hand and lever, by frame
// The lever swings in the hull's y-z plane; theta 0 is upright, negative is
// aft (toward the pilot and down). Beats are frame numbers in shots.js.
const ease=x=>{x=clamp01(x);return x<.5?4*x**3:1-(-2*x+2)**3/2}
const parts=require('./parts.js')
const extras=require('./extras.cjs')
// The throttle a cockpit shot uses: parts.js's design, by name.
function throttleOf(shot) {
  const t=parts.throttlesAt(shot.throttleScale||1.4)[shot.throttle]
  if(!t)throw Error(`Shot ${shot.name}: unknown throttle ${shot.throttle}: ${Object.keys(parts.throttles).join(', ')}`)
  return t
}
function lever(shot,f) {
  const [rest,wind,pulled]=throttleOf(shot).travel, b=shot.beats
  if(f<=b.wind[0])return rest
  if(f<=b.wind[1])return rest+(wind-rest)*ease((f-b.wind[0])/(b.wind[1]-b.wind[0]))
  // The held beat: a tremor in the arm, no motion.
  if(f<=b.yank[0])return wind+.008*Math.sin(2.3*f)
  // The yank accelerates all the way into the stop.
  if(f<=b.yank[1])return wind+(pulled-wind)*((f-b.yank[0])/(b.yank[1]-b.yank[0]))**2
  const t=f-b.yank[1]
  return pulled+.12*Math.exp(-t/1.5)*Math.sin(Math.PI*t/2.5)
}
// The throttle's lamps (parts.js): 0 armed, amber, blinking through the held
// beats; 1-5 the travel, each lit as the lever passes its fifth of the
// travel; 6 launch, on at the stop. At the stop all of them flare.
function lamps(shot,f,theta) {
  const [rest,,pulled]=throttleOf(shot).travel, b=shot.beats
  const out=new Array(8).fill(0)
  if(f>=b.grip[1]&&f<b.yank[1])out[0]=Math.floor((f-b.grip[1])/6)%2?.15:1
  const gone=(rest-theta)/(rest-pulled)
  for(let i=1;i<=5;i++)out[i]=gone>=(i-.5)/5?1:.04
  const flare=f>=b.yank[1]?1+.8*Math.exp(-(f-b.yank[1])/2):0
  if(flare){for(let i=1;i<=5;i++)out[i]=flare;out[6]=1.5*flare}
  return out
}
// Palm down on the grip, fingers over its front, thumb along it (a right
// hand on the right half of a cross grip). The hand reaches in from below
// and behind (the seated viewer's own right hand), eases onto the grip,
// closes, tightens in the wind-up, flares at the yank and carries on down
// past the stop (follow-through).
function cockpitState(shot,f) {
  const t=throttleOf(shot), b=shot.beats, size=shot.hand.size
  const theta=lever(shot,f)
  const axis=[0,Math.cos(theta),Math.sin(theta)]
  // The knurled bar turns in the fingers. Only the grip *position* follows
  // the full 95° throw. The palm rolls 20° about the same crossbar instead.
  const watch=shot.set==='watch'
  const roll=watch ? .21*theta-.13 : theta
  const up=[0,Math.cos(roll),Math.sin(roll)], ahead=[0,-Math.sin(roll),Math.cos(roll)]
  const hold=add(add(parts.pivot,mul(axis,t.length)),[-.45*t.grip,0,0])
  let centre=add(add(hold,mul(up,.0045+.05*size)),mul(ahead,-.13*size))
  let normal=mul(up,-1), fingers=ahead
  const [r0,r1]=b.reach, x=clamp01((f-r0)/(r1-r0)), e=1-(1-x)**3
  centre=add(centre,mul(shot.hand.from,size*(1-e)))
  normal=unit(add(mul(normal,e),mul(unit([.3,-.5,.8]),1-e)))
  fingers=unit(add(mul(fingers,e),mul(unit([0,.55,.85]),1-e)))
  const past=clamp01((f-b.yank[1])/3)
  centre=add(centre,mul([0,-1,-.4],(watch ? .012 : .14)*size*(1-(1-past)**2)))
  const curl=.25+.55*e+.45*smooth((f-b.grip[0])/(b.grip[1]-b.grip[0]))+.1*smooth((f-b.wind[0])/(b.wind[1]-b.wind[0]))
  const opacity=smooth((f-r0)/(.45*(r1-r0)))*(1+.8*Math.exp(-Math.max(0,f-b.yank[0])/3)*(f>=b.yank[0]))
  const [g0,g1,g2,g3]=b.glow
  const glow=smooth((f-g0)/(g1-g0))*(1-smooth((f-g2)/(g3-g2)))
  const flicker=b.flicker[f]??0
  // A latch (if the design has one) flips open over its beat before the wind-up.
  const latch=t.latch&&b.latch?t.latchOpen*ease((f-b.latch[0])/(b.latch[1]-b.latch[0])):0
  return {theta,glow,flicker,latch,lamps:lamps(shot,f,theta),hand:{centre,fingers,normal,size,curl,opacity}}
}
const starsTable=require('../stars/variants.js'), planetTable=require('../planet/variants.js')
// The end scene's sky and the baseline's planet, by name (rows 18 and 19).
function skyRows(shot,rows) {
  const stars=starsTable.findIndex(v=>v.name===shot.sky.stars)
  const planet=planetTable.find(v=>v.name===shot.sky.planet)
  if(stars<0||!planet)throw Error(`Shot ${shot.name}: unknown sky ${JSON.stringify(shot.sky)}`)
  rows.set([stars,0,0,0],72); rows.set([planet.id,0,0,0],76)
  // Zero altitude retains the original hull-relative sky for archived probes.
  const {heading,time=0,pitch=0,altitudeKm=0}=shot.sky
  if(![heading,time,pitch,altitudeKm].every(Number.isFinite)||altitudeKm<0)
    throw Error(`Shot ${shot.name}: invalid sky attitude or altitude`)
  rows.set([heading,time,pitch,altitudeKm],116)
}

// ---------- one frame: shot handlers, one per kind
const kinds={
  metal(shot,frame,rows){},
  sign(shot,frame,rows){
    const level=strike(shot.strike,frame)
    const catchFrame=shot.strike.findIndex(([,l])=>l>=1)
    const warm=frame>shot.strike[catchFrame][0]&&level<1
    const colour=lampColour(level,frame,warm)
    const {dark,spot,boost,skirt=0,skirtSpot=0}=shot.light
    rows.set([1|(shot.light.finishes?4:0),dark,spot,skirtSpot],44)
    rows.set([...mul(colour,boost),0],48)
    rows.set([...colour,skirt],68)
  },
  // The feed line: embers in the sight glasses, the copper cut inside them.
  feed(shot,frame,rows){
    const line=parts.feedLine, e=shot.embers
    rows.set([...line.from,line.radius],100)
    rows.set([...line.to,frame/plan.fps+e.start],104)
    // Up to three sight glasses; unused spans are empty.
    const span=i=>line.spans[i]||[0,0]
    rows.set([...span(0),...span(1)],108)
    rows.set([...span(2),e.count,e.speed],112)
  },
  cockpit(shot,frame,rows){
    const {theta,glow,flicker,latch,lamps,hand}=cockpitState(shot,frame)
    const t=throttleOf(shot)
    rows.set([2|(shot.canopy?.clean?8:0)|(shot.set==='watch'?16:0),1,0,0],44)
    rows.set([glow,flicker,frame/plan.fps,Math.max(0,hand.opacity)],48)
    rows.set([...hand.centre,hand.curl],52)
    rows.set([...hand.fingers,hand.size],56)
    rows.set([...hand.normal,theta],60)
    if(shot.lamp)rows.set([...shot.lamp.at,shot.lamp.power],68)
    // `cabin` (a name in cabin.js): the canopy reshaped for this shot.
    const cab=require('./cabin.js').variants[shot.cabin||'film']
    if(cab===undefined)throw Error(`Shot ${shot.name}: unknown cabin ${shot.cabin}`)
    if(cab)rows.set([...cab.front,...cab.top,1,0,0,0],128)
    // `set` (set.js proportions): the cockpit set replaces the ship; the hull
    // is not drawn and the local light field (built from the hull) is off.
    if(shot.set){rows[133]=1;rows[43]=3}
    if(shot.canopy?.hide)rows.set([...shot.canopy.hide.min,1,...shot.canopy.hide.max,0],120)
    // Pivot for the Extra lever; length 0 keeps ghost.wgsl's old lever off.
    rows.set([...parts.pivot,0],64)
    rows.set(lamps,80)
    rows.set([...add(parts.pivot,t.latchHinge||[0,0,0]),latch],88)
    // `seat` (optional) cuts the seat inside a box (extras-place.wgsl).
    if(shot.seat)rows.set([...shot.seat.min,1,...shot.seat.max,0],92)
    skyRows(shot,rows)
  },
  // A held place for a shot not chosen yet: a dark card drawn on the CPU
  // by page.cjs, no GPU frames.
  slot:null
}
// The graph a shot renders through; the extras graph carries 34 Lens rows
// and the Extra table built from the shot's parts.
const graphs={
  fitted:{file:'scenes/serenity_studies/inserts/fitted.loft',rows:18,sources:[]},
  extras:{file:'scenes/serenity_studies/inserts/extras.loft',rows:34,
    sources:['extras.loft','extras_scene.loft','cabin-mesh.wgsl','extras-surface.wgsl','extras-place.wgsl','extras-depth.wgsl','pipe-embers.wgsl','ricochet.wgsl','sky-cockpit.wgsl',
      'no-plume.wgsl','parts.js','extras.cjs','../baseline/limb.wgsl','../planet/planet-study.wgsl','../stars/variants.js',
      '../../../stdlib/planet/continuum_surface.wgsl',
      '../../../stdlib/planet/clouds_volumetric.wgsl',
      '../../../stdlib/planet/atmosphere_limb.wgsl',
      '../../../stdlib/planet/orbit.wgsl']}
}
const graphOf=shot=>{const g=graphs[shot.graph||'fitted'];if(!g)throw Error(`Shot ${shot.name}: unknown graph ${shot.graph}`);return g}
const extraSpec=shot=>shot.graph==='extras'?{throttle:shot.throttle||null,scale:shot.throttleScale||1.4,sightGlasses:shot.kind==='feed',set:shot.set||null}:null
function frameRows(shot,frame,cameraOverride) {
  const handler=kinds[shot.kind]
  if(handler===null)throw Error(`Shot ${shot.name} is a ${shot.kind}: it has no rendered frames`)
  if(!handler)throw Error(`Shot ${shot.name}: unknown kind ${shot.kind} (expected ${Object.keys(kinds).join(', ')})`)
  const frames=Math.round(shot.seconds*plan.fps)
  const c=cameraOverride?camera(cameraOverride):track(shot,frames>1?frame/(frames-1):0)
  const rows=new Float32Array(graphOf(shot).rows*4)
  // `bus` (a shot's instrument and cabin-light power, 1 in the film) brightens a console.
  rows.set(rig.pack({...pose(c,frameTime(shot,frame)),...(shot.bus?{bus:shot.bus}:{})},W,H))
  handler(shot,frame,rows)
  // `channel` (a still's patch): 1 clay, 2-6 base colour, normal, roughness,
  // visibility (Lens[0].y, as fitted-native.cjs's channel argument).
  if(shot.channel)rows[1]=shot.channel
  return rows
}
const framesOf=shot=>Math.round(shot.seconds*plan.fps)
// Story time of a frame: the insert time, or with `clock:'film'` the film's
// own clock running up to the frame before the film resumes.
function frameTime(shot,frame) {
  if(shot.clock===undefined)return plan.time
  if(shot.clock!=='film')throw Error(`Shot ${shot.name}: clock must be 'film' or absent`)
  return plan.resume-(framesOf(shot)-frame)/plan.fps
}

// ---------- rendering
// ghost.wgsl enters the key only for frames that run it (mode bit 2): with
// the bit clear its pass discards every fragment before anything else.
const FORK=['fitted.loft','fitted_scene.loft','swarm.loft','surface.wgsl','lamps.wgsl','finish.wgsl']
let prepared
const assetHashes=()=>(prepared??=assets.prepare()).hashes
function sourceHash() {
  const hashes=assetHashes()
  return sha(FORK.map(f=>sha(fs.readFileSync(path.join(__dirname,f)))).join('')+JSON.stringify(hashes)+sha(fs.readFileSync(LOFT)))
}
const ghostHash=()=>ghostHash.value??=sha(fs.readFileSync(path.join(__dirname,'ghost.wgsl')))
// `samples` > 0 renders on the path tracer (../../orbital_burn/cinema.loft,
// unforked: the metal shots use none of the fork's controls), as
// fitted-native.cjs does for its stills.
function job(rows,time,size,graph=GRAPH,samples=0,extra=null) {
  const ghost=(rows[44]&2)?ghostHash():''
  const engine=samples?'cinema'+samples:''
  const g=Object.values(graphs).find(x=>x.file===graph)
  const more=g&&g.sources.length?sha(g.sources.map(f=>sha(fs.readFileSync(path.join(__dirname,f)))).join('')+JSON.stringify(extra)):''
  const table=extra?extras.extraTable(extra,TABLES):null
  const key=sha(sourceHash.value+ghost+engine+more+graph+size+time+(table||'')+sha(Buffer.from(rows.buffer)))
  return {key,rows:Array.from(rows),time,size,graph,samples,extra:table,png:path.join(CACHE,key+'.png')}
}
let tree
function cinemaTables(j) {
  const load=(name,T)=>{const d=fs.readFileSync(assets.dir+'/'+name+'.bin');return new T(d.buffer,d.byteOffset,d.length/4)}
  const lens=new Float32Array(52)
  lens.set(j.rows.slice(0,44))
  lens[2]=lens[3]=0
  lens[47]=1; lens[48]=j.aperture*.026; lens[50]=5
  tree??=require('../../orbital_burn/fitted-tree.js')(load('Vertices',Float32Array),load('Corners',Uint32Array),rig.gearRows(0))
  return {Lens:lens,Dials:rig.dials(),Gear:rig.gearRows(0),Tree:tree}
}
function renderJob(j) {
  const hashes=assetHashes()
  fs.mkdirSync(TABLES,{recursive:true}); fs.mkdirSync(CACHE,{recursive:true})
  const cinema=j.samples>0
  const tables=cinema?cinemaTables(j):{Lens:new Float32Array(j.rows),Dials:rig.dials(),Gear:rig.gearRows(0)}
  for(const [k,d] of Object.entries(tables))if(k!=='Tree'||!fs.existsSync(path.join(TABLES,'Tree.bin'))||!renderJob.tree)fs.writeFileSync(path.join(TABLES,k+'.bin'),d)
  if(cinema)renderJob.tree=true
  const graph=cinema?'scenes/orbital_burn/cinema.loft':j.graph
  const args=['render',graph,'--size',j.size,'--time',String(j.time),'--out',j.png+'.tmp.png']
  if(cinema){
    const [w,h]=j.size.split('x').map(Number)
    args.push('--set','cinema_pixels='+w*h)
    if(j.samples>1)args.push('--repeat','open_exposure..expose_mesh='+j.samples)
  }
  for(const k of Object.keys(hashes))if(!tables[k]&&!(cinema&&k==='Transfer'))args.push('--table',k+'='+assets.dir+'/'+k+'.bin')
  for(const k of Object.keys(tables))args.push('--table',k+'='+path.join(TABLES,k+'.bin'))
  if(j.extra)args.push('--table','Extra='+j.extra)
  args.push('--preroll','collect='+(rig.steps(j.time)-1))
  execFileSync(LOFT,args,{stdio:['ignore','ignore','inherit']})
  fs.renameSync(j.png+'.tmp.png',j.png)
}
// Run the uncached jobs on the GPU, in agent-build batches of at most 130.
function runJobs(jobs,label) {
  const todo=[...new Map(jobs.filter(j=>!fs.existsSync(j.png)).map(j=>[j.key,j])).values()]
  console.log(`${label}: ${jobs.length} frames, ${todo.length} to render`)
  // Batches stay under about 7 minutes: a live frame costs about 2.7 s, a
  // path-traced one about 3 s plus 0.17 s a sample (contended GPU).
  const cost=j=>j.samples?3+.17*j.samples:2.7
  const batches=[[]]; let spent=0
  for(const j of todo){if(spent+cost(j)>420&&batches.at(-1).length){batches.push([]);spent=0}batches.at(-1).push(j);spent+=cost(j)}
  for(const [i,list] of batches.entries()){
    if(!list.length)continue
    const file=path.join(TABLES,`batch-${process.pid}-${i}.json`)
    fs.mkdirSync(TABLES,{recursive:true})
    fs.writeFileSync(file,JSON.stringify(list))
    const r=spawnSync(AGENT,['--gpu-share','--cpu-cores','2','--mem','1','--max-wait','90','node',__filename,'batch',file],{stdio:'inherit'})
    if(r.status!==0)throw Error(`agent-build batch failed with status ${r.status}`)
  }
}
function batch(file) {
  // A parallel shot may have published cache keys while this batch
  // waited for the GPU. Time only the frames we actually render.
  const list=JSON.parse(fs.readFileSync(file)).filter(j=>!fs.existsSync(j.png))
  if(!list.length)return
  const t0=Date.now()
  for(const [i,j] of list.entries()){
    const t=Date.now(); renderJob(j)
    console.log(`frame ${i+1}/${list.length} ${((Date.now()-t)/1000).toFixed(2)} s`)
  }
  console.log(`batch: ${list.length} frames in ${((Date.now()-t0)/1000).toFixed(1)} s, ${((Date.now()-t0)/1000/list.length).toFixed(2)} s/frame (contended GPU)`)
}
function shotJobs(shot) {
  if(kinds[shot.kind]===null)return []
  return Array.from({length:framesOf(shot)},(_,f)=>({...job(frameRows(shot,f),frameTime(shot,f),plan.size,graphOf(shot).file,shot.samples||0,extraSpec(shot)),
    aperture:shot.samples?track(shot,framesOf(shot)>1?f/(framesOf(shot)-1):0).aperture:0}))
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
    const sh={...shot,...s.patch}
    const samples=s.samples??sh.samples??0
    const aperture=s.camera?camera(s.camera).aperture:track(sh,s.frame/Math.max(1,framesOf(sh)-1)).aperture
    return {...job(frameRows(sh,s.frame,s.camera),frameTime(sh,s.frame),s.size||plan.size,graphOf(sh).file,samples,extraSpec(sh)),aperture,name:s.name}
  })
  runJobs(jobs,'probe')
  fs.mkdirSync(path.join(OUT,'probe'),{recursive:true})
  for(const j of jobs)fs.copyFileSync(j.png,path.join(OUT,'probe',j.name+'.png'))
}

// decide: the stills of plan.decisions (rendered like probes, or an existing
// image by path) as WebP in OUT/decide/, listed in OUT/decide.json for the page.
function stillJob(s) {
  const shot=plan.shots.find(x=>x.name===s.shot)
  if(!shot)throw Error('Unknown shot '+s.shot)
  const sh={...shot,...s.patch}
  const aperture=s.camera?camera(s.camera).aperture:track(sh,s.frame/Math.max(1,framesOf(sh)-1)).aperture
  return {...job(frameRows(sh,s.frame,s.camera),frameTime(sh,s.frame),s.size||plan.size,graphOf(sh).file,0,extraSpec(sh)),aperture}
}
// A blocking sheet (a decision with `blocking`): every camera on every cabin
// as small clay tiles, one labelled sheet per cabin, with the fraction of the
// frame that sees sky through the glass (cabin-view.cjs) under each tile.
function blockingStills(d) {
  const b=d.blocking
  // `variants`: [{name, patch, cast}] (cast: the cabin-view.cjs geometry).
  return b.variants.flatMap(v=>b.cameras.map(c=>({shot:b.shot,frame:b.frame,size:b.size,
    patch:{...v.patch,channel:b.channel},camera:{...b.lens,eye:c.eye,target:c.target,lens:c.lens},label:c.name,variant:v})))
}
function blockingSheets(d) {
  const {frame:cast}=require('./cabin-view.cjs')
  const look=(e,t)=>{const v=t.map((x,i)=>x-e[i]),h=Math.hypot(v[0],v[2]);return [Math.atan2(v[0],v[2]),Math.atan2(v[1],h)]}
  const stills=blockingStills(d)
  return d.blocking.variants.map(v=>{
    const tiles=stills.filter(s=>s.variant===v).map(s=>{
      const [yaw,pitch]=look(s.camera.eye,s.camera.target)
      const glass=cast(s.camera.eye,yaw,pitch,s.camera.lens,48,20,[],v.cast).sky
      return {png:stillJob(s).png,label:`${s.label}  glass ${Math.round(100*glass)}%`}
    })
    const src=`decide/${d.name}-${v.name}.webp`
    py(`import sys,json
from PIL import Image,ImageDraw
t=json.loads(sys.argv[1]); cols=4
ims=[Image.open(x['png']).convert('RGB') for x in t]; w,h=ims[0].size
M=Image.new('RGB',(cols*w,((len(ims)+cols-1)//cols)*(h+18)),(8,10,12)); D=ImageDraw.Draw(M)
for i,(im,x) in enumerate(zip(ims,t)):
    X,Y=(i%cols)*w,(i//cols)*(h+18); M.paste(im,(X,Y)); D.text((X+6,Y+h+3),x['label'],fill=(220,220,200))
M.save(sys.argv[2],quality=95)`,JSON.stringify(tiles),path.join(OUT,src))
    return {src,caption:v.caption}
  })
}
function decide() {
  const list=plan.decisions||[]
  const rendered=list.flatMap(d=>d.blocking?blockingStills(d).map(stillJob):d.stills.filter(s=>!s.image).map(stillJob))
  runJobs(rendered,'decide')
  fs.mkdirSync(path.join(OUT,'decide'),{recursive:true})
  const out=list.map(d=>({title:d.title,line:d.line,stills:d.blocking?blockingSheets(d):d.stills.map((s,i)=>{
    const src=`decide/${d.name}-${i}.webp`
    const from=s.image?path.join(HOME,s.image):stillJob(s).png
    py(`import sys\nfrom PIL import Image\nImage.open(sys.argv[1]).convert('RGB').save(sys.argv[2],quality=95)`,from,path.join(OUT,src))
    return {src,caption:s.caption}
  })}))
  fs.writeFileSync(path.join(OUT,'decide.json'),JSON.stringify(out,null,1))
}

module.exports={sourceHash,plan,frameRows,framesOf,frameTime,cockpitState,kinds,lever,graphOf,extraSpec,throttleOf,strike,lampColour,camera,track,pose,shotJobs,job,renderJob,W,H,OUT,ROWS}
if(require.main===module){
  const [cmd='all',...rest]=process.argv.slice(2)
  sourceHash.value=sourceHash()
  const commands={
    all(){const jobs=plan.shots.flatMap(shotJobs);runJobs(jobs,'shots');decide();require('./page.cjs').build()},
    decide,
    // clip SHOT: render one shot and write OUT/SHOT.mp4 (no cut, no page).
    clip(){const shot=rest[0]==='watch'?plan.watch:plan.shots.find(x=>x.name===rest[0]);if(!shot)throw Error('Unknown shot '+rest[0])
      runJobs(shotJobs(shot),shot.name);require('./page.cjs').clip(shot)},
    render(){runJobs(plan.shots.flatMap(shotJobs),'shots')},
    page(){require('./page.cjs').build()},
    match, probe:()=>probe(rest[0]), batch:()=>batch(rest[0]), 'match-gpu':()=>matchGpu(rest[0])
  }
  if(!commands[cmd])throw Error(`Unknown command ${cmd}: ${Object.keys(commands).join(', ')}`)
  commands[cmd]()
}

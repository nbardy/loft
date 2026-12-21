// The engine study's one table: bulb shapes, feed tubes and the relief vent, as named data with one line each,
// plus the profile math that the mesh warp (bake.cjs), the swarm, the glass, the gas and the bore all share.
// Everything here is generated into WGSL by `block()`; nothing else in the study knows a radius.
//
// Stations t run aft along the axis (world z = -t). Today's glass is R0(t) = .433 - .075u - .264u^2,
// u = (t - 1.354)/.845, from t = 1.354 (hull end, r .433) to t = 2.127 (throat end, r .143); the ringed neck
// (fluted torch collar) runs t 2.096..2.21 at r .15...112; the nozzle lip is r .093 at t 2.244, its face t 2.252.
//
// A shape moves every surface at station t by one radial offset D(t) = G(t) f(t), where G is today's glass radius
// (constant .433 ahead of the bulb, .094 behind the throat) and
//   f(t) = bulb * B(t) - pull * N(t)
//   B(t) = sin^2(pi x^g), x = (t - 1.354)/(2.10 - 1.354), g = ln .5 / ln peak     (0 at both ends, 1 at x = peak)
//   N(t) = throat: smooth(1.97, 2.10, t) (1 - smooth(2.215, 2.252, t))          (the collar and the glass end)
//          hull:   smooth(1.08, 1.20, t) (1 - smooth(1.40, 1.56, t))            (the coupling ring and the hinges)
// Inside the glass line (r <= G) the mesh scales by 1 + D/G; outside it shifts by D, so arms, hoops and collars
// keep their thickness and their clearance to the glass. The nozzle face (t 2.252) and the hull ahead of t 1.08
// never move. The new glass radius is R(t) = R0(t) + D(t); every shader adds D (and subtracts dD/dt from its slope).
'use strict'
const {sin,cos,PI,log,max,min,hypot,atan2,round,sqrt}=Math
const T0=1.354, SPAN=.845, BEND=2.10, PITCH=PI/4

// Round 2 (the owner: "the ring round the edge between the body and the bulb that we tighten"): the waist rows pull
// the whole coupling ring in (t 1.00 to 1.40, so its ribs taper in from the body drum), hinges with it, and swell the
// bulb behind it. `span` is the neck window [a0, a1, c0, c1] of N(t). Rows marked history are round 1.
const WAIST=[1.00,1.10,1.40,1.56]
const RING_ONLY=[1.00,1.08,1.33,1.43]
// Round 4b (the owner: "not the ring neck, the big thick ring tighter, the one near the butt"):
// The big thick louver/3-rod collar sits at t = 0.776..1.014 (centered at 0.896, r = 0.562),
// ahead of the ribbed barrel (t = 1.014..1.355) and bulb (t = 1.354..2.252).
// There is a clean vertex gap at t = 0.758..0.776, so [0.760, 0.776, 1.014, 1.12] tightens
// 100% of the big thick ring while leaving the aft cargo hull (t <= 0.758), the aft ribbed
// barrel (t >= 1.12) and the classic Firefly bulb (bulb: 0) completely untouched.
const THICK_RING=[.760,.776,1.014,1.12]
// Sweet-spot hero taper: keeps the big thick ring (t .776..1.014) at constant radius,
// then eases out to the exact aft anchor of the 32 straight radial ribs and chrome hoop
// (t = 1.22). That drops max aft slope across the copper sight-glass spans (1.033..1.150)
// from 53 deg to 34.6 deg so brass collars stay clean and unkinked while leaving the aft
// cargo hull (<= .758), coupling collar (>= 1.22), and classic Firefly bulb untouched.
const THICK_RING_HERO=[.760,.776,1.014,1.22]
const SHAPES=[
  {name:'today', neck:'none', pull:0, bulb:0, peak:.5,
   line:'The film as it is: the bulb widest at the hull (r .433), the coupling ring r .46-.50 between body and bulb.'},
  {name:'thick-ring-soft', neck:'hull', span:THICK_RING, pull:.12, bulb:0, peak:.42,
   line:'Big thick butt-collar ring (t .776-1.014) tightened 9% (r .562 -> .510); ribbed neck and classic Firefly bulb untouched.'},
  {name:'thick-ring-mid', neck:'hull', span:THICK_RING, pull:.19, bulb:0, peak:.42,
   line:'Big thick butt-collar ring (t .776-1.014) tightened 15% (r .562 -> .480) into a crisp waist; ribbed neck and classic bulb untouched.'},
  {name:'thick-ring-tight', neck:'hull', span:THICK_RING, pull:.27, bulb:0, peak:.42,
   line:'Big thick butt-collar ring (t .776-1.014) tightened 21% (r .562 -> .445) into a bold tight waist; ribbed neck and classic bulb untouched.'},
  {name:'thick-ring-hero', neck:'hull', span:THICK_RING_HERO, pull:.22, bulb:0, peak:.42,
   line:'Big thick butt-collar ring (t .776-1.014) tightened 17% (r .562 -> .467) with smooth taper to the 1.22 rib hoop so the 8 copper sight-glass pipes stay clean and unkinked; classic Firefly bulb untouched.'},
  {name:'thick-ring-astra', neck:'hull', span:THICK_RING_HERO, pull:.22, bulb:0, peak:.42, cartridge:true,
   line:'The same .467 waist and stock bulb with a rigid sight glass and swaged copper return in each bay.'},
  {name:'ring-cinch-soft', neck:'hull', span:RING_ONLY, pull:.07, bulb:0, peak:.42,
   line:'Classic Firefly bulb untouched (bulb 0%); ONLY the ribbed coupling ring pulled inward 7% cleanly.'},
  {name:'ring-cinch-mid', neck:'hull', span:RING_ONLY, pull:.11, bulb:0, peak:.42,
   line:'Classic Firefly bulb untouched (bulb 0%); ONLY the ribbed coupling ring pulled inward 11% into a crisp mechanical waist.'},
  {name:'ring-cinch-tight', neck:'hull', span:RING_ONLY, pull:.15, bulb:0, peak:.42,
   line:'Classic Firefly bulb untouched (bulb 0%); ONLY the ribbed coupling ring pulled inward 15%.'},
  {name:'waist-modest', neck:'hull', span:WAIST, pull:.13, bulb:.10, peak:.42,
   line:'The coupling ring pulled in 13% (bands r .491 to .435), ribs tapering in from the body drum, hinges in by .056; bulb up to +10% behind it.'},
  {name:'waist-bold', neck:'hull', span:WAIST, pull:.25, bulb:.18, peak:.42,
   line:'The ring pulled in 25% (bands r .491 to .383), hinges in by .108: a clear waist between body and bulb; bulb up to +18% behind it.'},
  {name:'throat-modest', history:true, neck:'throat', pull:.10, bulb:.10, peak:.6,
   line:'The ringed neck at the nozzle pulled in 10% (r .150 to .136); the bulb swollen up to 10% (r +.035 at its middle).'},
  {name:'throat-bold', history:true, neck:'throat', pull:.22, bulb:.22, peak:.62,
   line:'The same, bolder: neck in 22% (r .117), bulb up to 22% (r +.08): a fat bulb pinching hard into the nozzle.'},
  {name:'hull-modest', history:true, neck:'hull', pull:.10, bulb:.10, peak:.45,
   line:'The other reading: the coupling ring between bulb and hull pulled in 10% (r .491 to .448), hinges with it; bulb up to 10%.'},
  {name:'hull-bold', history:true, neck:'hull', pull:.22, bulb:.22, peak:.45,
   line:'The hull reading, bolder: the coupling ring in 22% (r .396), the bulb rounding out from a narrow root.'},
  {name:'onion', history:true, neck:'throat', pull:.17, bulb:.2, peak:.72,
   line:'My proportion: the neck in 17% (r .125), the bulb filled late (peak 72% of the way aft) so its shoulder sits right on the neck.'},
]

// Feed tubes: the ends of the coupling's copper return lines. The drum carries 16 lines (8 pairs) at r .437 from
// t 1.005 to 1.295, at azimuths j*45 deg +- 15.2 deg (mesh.js: beam at(.437, +-.116, ...)). A tube continues one line:
// from the line's aft end (r .437, t 1.29) down through the base plate (r .31, t 1.375), along a sight-glass span
// (glass: [i, j], two collars and no wall, so the embers show) and on to a glowing quartz mouth. An ember is born at
// the plate entry of the tube that serves its birth sector, runs along the tube for half its feed time, leaves the
// mouth with a push and eases into its orbit (feedMove in shaders/swarm.wgsl).
const LINE=.116/.437 // a return line's azimuth offset from its pair's axis, radians
// Round 2 (the owner: "the 'feed tubes' were supposed to be on the outside of the ship, the pipes by the rivet close
// up"): copper feed pipes run aft along the hull over the coupling ring, each with sight glasses, and enter the ring
// round its circumference. Pipe 0 is the inserts study's feed line exactly (inserts/parts.js feedLine: centre
// (.4815, .1526), r .505 at azimuth .3075, pipe r .019, z -1.02 to -1.29, sight-glass spans at .05-.15, .22-.32,
// .39-.48 of its length); the others repeat it every 45 deg. Embers are born at the port where their pipe enters
// and ease into the orbit; the embers inside the pipes are drawn by shaders/pipe-embers.wgsl.
const FEEDLINE={az:atan2(.1526,.4815),r:hypot(.4815,.1526),t:[1.02,1.29],pipe:.019,spans:[[.05,.15],[.22,.32],[.39,.48]]}
const TUBES=[
  {name:'none', kind:'none', line:'No tubes: embers appear in place (the film).'},
  {name:'ring-ports', kind:'ports', feed:.7, push:.07, pipes:8, count:14, speed:.32,
   line:'Eight copper feed pipes along the hull (the inserts\' feed line and its copies every 45 deg), sight glasses on each, entering the ring; embers stream along them and are born at the eight ports inside the ring.'},
  {name:'few-thick', history:true, kind:'tubes', feed:.8, push:.10,
   line:'Four copper feed tubes (r .016) continuing return lines 0+, 2+, 4+, 6+ through the base plate; a sight glass at t 1.375-1.45, quartz mouths at r .22, t 1.53. Each feeds two of the eight birth sectors.',
   tubes:Array.from({length:4},(_,i)=>({az:2*i*PITCH+LINE,line:`${2*i}+`,path:[[.437,1.29],[.40,1.345],[.31,1.375],[.29,1.45],[.22,1.53]],glass:[2,3],r:.016}))},
  {name:'many-fine', history:true, kind:'tubes', feed:.7, push:.08,
   line:'All sixteen return lines continue as fine copper capillaries (r .0065), alternately short (mouth t 1.47) and long (t 1.60), each with a sight glass.',
   tubes:Array.from({length:16},(_,i)=>{const s=i>>1, long=i&1
     return {az:s*PITCH+(long?LINE:-LINE),line:`${s}${long?'+':'-'}`,glass:[2,3],r:.0065,
       path:long?[[.437,1.29],[.40,1.345],[.25,1.38],[.235,1.47],[.15,1.60]]:[[.437,1.29],[.40,1.345],[.34,1.372],[.33,1.42],[.29,1.47]]}})},
  {name:'ring', history:true, kind:'ring', feed:.7, push:.08,
   line:'Four return lines (0+, 2+, 4+, 6+) drop through the plate with sight glasses into a copper ring manifold (r .24, t 1.40); 24 short quartz nozzles point aft and in; each ember leaves the nearest one.',
   ring:{r:.24,t:1.40,pipe:.011,nozzles:24,nozzle:.005,reach:[-.012,.035],risers:4}},
]

// The relief vent on the ringed neck (a short radial chimney at the slot axis facing port, x < 0) and the puff it
// lets out. A share of the embers that reach the neck while the vent is open leave through it instead of the nozzle.
const VENTS=[
  {name:'none', line:'No vent.'},
  {name:'ring-leak', t:1.33, r:.51, ports:12, share:.35, station:1.68, flicker:1.3, aft:.55, speed:[.28,.58], drag:[1.4,2.8], life:[1.5,3.2],
   line:'A few embers seep out of the seam between the ring and the glass, at twelve points round it, each flickering open and shut; the rate follows the drive pressure. They drift aft and outward.'},
]

const byName=(table,name,what)=>{const v=table.find(x=>x.name===name);if(!v)throw Error(`Unknown ${what} ${name}. Known: ${table.map(x=>x.name).join(', ')}`);return v}

// ---- profile -----------------------------------------------------------------------------------------------------
const clamp01=x=>min(1,max(0,x))
// smoothstep and its derivative in x
const smooth=(a,b,x)=>{const s=clamp01((x-a)/(b-a));return [s*s*(3-2*s),x>a&&x<b?6*s*(1-s)/(b-a):0]}
function glass0(t) { // today's glass radius G and dG/dt
  const u=clamp01((t-T0)/SPAN)
  return [.433-.075*u-.264*u*u, t>T0&&t<T0+SPAN?-(.075+.528*u)/SPAN:0]
}
function shapeTerms(s,t) { // f and df/dt
  let f=0,df=0
  const x=(t-T0)/(BEND-T0)
  if(s.bulb&&x>0&&x<1) {
    const g=log(.5)/log(s.peak), xg=x**g, sn=sin(PI*xg)
    f+=s.bulb*sn*sn; df+=s.bulb*sin(2*PI*xg)*PI*g*x**(g-1)/(BEND-T0)
  }
  if(s.neck==='throat') {
    const [a,da]=smooth(1.97,BEND,t),[c,dc]=smooth(2.215,2.252,t)
    f-=s.pull*a*(1-c); df-=s.pull*(da*(1-c)-a*dc)
  } else if(s.neck==='hull') {
    const [a0,a1,c0,c1]=s.span??[1.08,1.20,1.40,1.56]
    const [a,da]=smooth(a0,a1,t),[c,dc]=smooth(c0,c1,t)
    f-=s.pull*a*(1-c); df-=s.pull*(da*(1-c)-a*dc)
  } else if(s.neck!=='none')throw Error(`neck must be none, throat or hull, got ${s.neck}`)
  return [f,df]
}
// D(t) and dD/dt: the radial offset of every surface at station t.
function delta(s,t) {
  const [g,dg]=glass0(t), [f,df]=shapeTerms(s,t)
  return [g*f, dg*f+g*df]
}
const radius=(s,t)=>glass0(t)[0]+delta(s,t)[0]
// The mesh warp of one point at radius r, station t. Points beyond r .70 fade out of the warp by r .85.
function warpRadius(s,r,t) {
  const [d]=delta(s,t)
  if(d===0)return r
  const g=glass0(t)[0], k=r<=g?r*(1+d/g):r+d
  const [w]=smooth(.70,.85,r)
  return r+(k-r)*(1-w)
}
const hinge=s=>.472+delta(s,T0)[0] // the hinge circle is outside the glass line: it shifts by D(1.354)
const warpPoint=(s,p,t)=>{const r=hypot(p[0],p[1]);if(r<1e-12)return p.slice();const k=warpRadius(s,r,t)/r;return [p[0]*k,p[1]*k,p[2]]}

// ---- feed geometry (rest coordinates, then warped) ------------------------------------------------------------------
const polar=(az,r,t)=>[r*cos(az),r*sin(az),-t]
// Capsule list (world, warped): [a, b, radius, glowing end] for the mesh and the bore overlay; mouths for the swarm.
function feedGeometry(shape,tube) {
  if(tube.kind==='none')return {caps:[],mouths:[],dirs:[],chains:[]}
  const W=(p)=>warpPoint(shape,p,-p[2])
  const chains=[] // polylines for the mesh: {points, r, tip, glass: [i, j] sight-glass span or null}
  const mouths=[], dirs=[], paths=[] // paths: three points an ember runs along (plate entry .. mouth)
  if(tube.kind==='tubes') {
    for(const tb of tube.tubes) {
      const pts=tb.path.map(([r,t])=>W(polar(tb.az,r,t)))
      chains.push({points:pts,r:tb.r,tip:true,glass:tb.glass})
      const m=pts.at(-1), p=pts.at(-2), d=m.map((x,k)=>x-p[k]), n=hypot(...d)
      mouths.push(m); dirs.push(d.map(x=>x/n)); paths.push(pts.slice(-3))
    }
  } else if(tube.kind==='ports') {
    for(let i=0;i<tube.pipes;i++) {
      const az=FEEDLINE.az+i*PITCH
      // Born just inside the ring at the glass root, pushed aft and in.
      const pts=[[.45,1.335],[.40,1.365],[.36,1.42]].map(([r,t])=>W(polar(az,r,t)))
      const d=pts[2].map((x,k)=>x-pts[1][k]), n=hypot(...d)
      mouths.push(pts[1]); dirs.push(d.map(x=>x/n)); paths.push(pts)
    }
  } else if(tube.kind==='ring') {
    const R=tube.ring, N=R.nozzles
    const ring=Array.from({length:49},(_,i)=>W(polar(2*PI*i/48,R.r,R.t)))
    chains.push({points:ring,r:R.pipe,tip:false,closed:true,glass:null})
    for(let k=0;k<R.risers;k++){const az=2*PI*k/R.risers+LINE // return lines 0+, 2+, 4+, 6+
      chains.push({points:[[.437,1.29],[.40,1.345],[.31,1.372],[.27,1.39],[R.r,R.t]].map(([r,t])=>W(polar(az,r,t))),r:R.pipe*.8,tip:false,glass:[2,3]})}
    for(let i=0;i<N;i++) {
      const az=2*PI*i/N, a=W(polar(az,R.r,R.t)), b=W(polar(az,R.r+R.reach[0],R.t+R.reach[1]))
      chains.push({points:[a,b],r:R.nozzle,tip:true,glass:null})
      const d=b.map((x,k)=>x-a[k]), n=hypot(...d)
      mouths.push(b); dirs.push(d.map(x=>x/n)); paths.push([W(polar(az,R.r+.03,1.365)),a,b])
    }
  } else throw Error(`Unknown tube kind ${tube.kind}`)
  const caps=[]
  for(const c of chains)for(let i=1;i<c.points.length;i++)
    if(!(c.glass&&i-1===c.glass[0]))caps.push([c.points[i-1],c.points[i],c.r,c.tip&&i===c.points.length-1?1:0])
  return {caps,mouths,dirs,chains,paths}
}
// The outside feed pipes: per pipe an axial run at r .505 over the coupling ring (8 stations from t 1.00 to 1.29), the
// sight-glass spans in t, and the entry into the ring. `shape` warps them (today: rest).
const PIPE_T=Array.from({length:8},(_,j)=>1.00+.29*j/7)
function pipeGeometry(shape,tube) {
  if(tube.kind!=='ports')return null
  const W=(p)=>warpPoint(shape,p,-p[2]), L=FEEDLINE, len=L.t[1]-L.t[0]
  const pipes=Array.from({length:tube.pipes},(_,i)=>{
    const az=L.az+i*PITCH
    if(shape.cartridge){
      // One straight pressure vessel from the drum into a formed return.
      // Stations 0..4 are collinear, so even the brass seats stand normal
      // to the bore. Leave the last three for the transition into the hoop.
      const start=warpRadius(shape,L.r,1)+.006
      const run=PIPE_T.map((t,j)=>polar(az,j<=4?start+(L.r-start)*j/4:L.r,t))
      return {az,run,entry:[run[7],polar(az,.492,1.305),polar(az,.47,1.316)]}
    }
    return {az,run:PIPE_T.map(t=>W(polar(az,L.r,t))),entry:[[L.r,1.29],[.492,1.305],[.47,1.316]].map(([r,t])=>W(polar(az,r,t)))}
  })
  if(shape.cartridge)return {pipes,spans:[[1.0416,1.1361],[0,0],[0,0]],radius:.0215}
  return {pipes,spans:L.spans.map(([a,b])=>[L.t[0]+a*len,L.t[0]+b*len]),radius:L.pipe,rest:{r:L.r,t:L.t}}
}

// ---- WGSL ------------------------------------------------------------------------------------------------------
const f=x=>{if(!Number.isFinite(x))throw Error('non-finite constant');const s=String(+x.toFixed(6));return s.includes('.')||s.includes('e')?s:s+'.'}
const v3=p=>`vec3f(${p.map(f).join(',')})`
// The block every forked shader sees (appended to view.wgsl and to swarm.wgsl). Today with no tubes and no vent
// leaves every forked site off and the hinge at the literal .472, so those shaders compile to the film's.
function block({shape,tube,vent,counts}) {
  const shaped=shape.neck!=='none'||shape.bulb!==0
  const L=[`// GENERATED by engine/render.cjs: shape ${shape.name}, tubes ${tube.name}, vent ${vent.name}.`]
  L.push(`const SHAPED=${shaped};`)
  L.push(`const ENGINE_HINGE=${shaped?f(hinge(shape)):'.472'};`)
  L.push(`const ENGINE_HULL_VERTICES=${counts.vertices}u;`, `const ENGINE_GEAR_START=${counts.glass}u;`)
  // D(t), dD/dt as in shape.js delta()
  L.push(`fn engineSmooth(a:f32,b:f32,x:f32)->vec2f {
    let s=saturate((x-a)/(b-a));
    return vec2f(s*s*(3.-2.*s),select(0.,6.*s*(1.-s)/(b-a),x>a && x<b));
}
fn engineDelta(t:f32)->vec2f {
    let u=saturate((t-1.354)/.845);
    let g=vec2f(.433-.075*u-.264*u*u,select(0.,-(.075+.528*u)/.845,t>1.354 && t<2.199));
    var q=vec2f(0.);`)
  if(shape.bulb) {
    const g=log(.5)/log(shape.peak)
    L.push(`    let x=(t-1.354)/${f(BEND-T0)};
    if x>0. && x<1. {
        let xg=pow(x,${f(g)});
        let sn=sin(3.14159265*xg);
        q+=${f(shape.bulb)}*vec2f(sn*sn,sin(6.2831853*xg)*3.14159265*${f(g)}*pow(x,${f(g-1)})/${f(BEND-T0)});
    }`)
  }
  if(shape.neck!=='none') {
    const [a0,a1,c0,c1]=shape.neck==='throat'?[1.97,BEND,2.215,2.252]:shape.span??[1.08,1.20,1.40,1.56]
    L.push(`    let na=engineSmooth(${f(a0)},${f(a1)},t);
    let nc=engineSmooth(${f(c0)},${f(c1)},t);
    q-=${f(shape.pull)}*vec2f(na.x*(1.-nc.x),na.y*(1.-nc.x)-na.x*nc.y);`)
  }
  L.push(`    return vec2f(g.x*q.x,g.y*q.x+g.x*q.y);
}`)
  // Feed tubes: mouths and directions for the swarm, capsules for the bore overlay.
  const fg=feedGeometry(shape,tube)
  L.push(`const FEED_ON=${tube.kind!=='none'};`, `const FEED_TIME=${f(tube.feed??1)};`, `const FEED_PUSH=${f(tube.push??0)};`,
    `const FEED_CAPS=${fg.caps.length}u;`)
  if(fg.mouths.length) {
    L.push(fg.caps.length?`var<private> FEED_CAP:array<vec4f,${2*fg.caps.length}>=array<vec4f,${2*fg.caps.length}>(${fg.caps.map(([a,b,r,tip])=>`vec4f(${a.map(f)},${f(r)}),vec4f(${b.map(f)},${f(tip)})`).join(',')});`:`var<private> FEED_CAP:array<vec4f,2>=array<vec4f,2>(vec4f(0.),vec4f(0.));`)
    L.push(`var<private> FEED_MOUTH:array<vec4f,${fg.mouths.length}>=array<vec4f,${fg.mouths.length}>(${fg.mouths.map(m=>`vec4f(${m.map(f)},0.)`).join(',')});`)
    L.push(`var<private> FEED_DIR:array<vec4f,${fg.dirs.length}>=array<vec4f,${fg.dirs.length}>(${fg.dirs.map(m=>`vec4f(${m.map(f)},0.)`).join(',')});`)
    L.push(`var<private> FEED_PATH:array<vec4f,${3*fg.paths.length}>=array<vec4f,${3*fg.paths.length}>(${fg.paths.flat().map(m=>`vec4f(${m.map(f)},0.)`).join(',')});`)
    // Which tube serves an ember: its birth sector (8 slot axes), its birth id for two tubes per sector, or the
    // nearest of the ring's nozzles.
    const pick=tube.kind==='ports'?`u32((i32(round((azimuth-${f(FEEDLINE.az)})/.785398163))%8+8)%8)`
      :tube.kind==='ring'?`u32((i32(round(azimuth/${f(2*PI/tube.ring.nozzles)}))%${tube.ring.nozzles}+${tube.ring.nozzles})%${tube.ring.nozzles})`
      :tube.tubes.length===4?`(u32((i32(round(azimuth/.785398163))%8+8)%8)>>1u)`
      :tube.tubes.length===16?`(2u*u32((i32(round(azimuth/.785398163))%8+8)%8)+(id&1u))`
      :(()=>{throw Error('tube count must be 4 or 16')})()
    L.push(`fn feedTube(azimuth:f32,id:u32)->u32 {return ${pick};}`)
  } else L.push(`var<private> FEED_CAP:array<vec4f,2>=array<vec4f,2>(vec4f(0.),vec4f(0.));`,
    `var<private> FEED_MOUTH:array<vec4f,1>=array<vec4f,1>(vec4f(0.));`,`var<private> FEED_DIR:array<vec4f,1>=array<vec4f,1>(vec4f(0.));`,`var<private> FEED_PATH:array<vec4f,3>=array<vec4f,3>(vec4f(0.),vec4f(0.),vec4f(0.));`,
    `fn feedTube(azimuth:f32,id:u32)->u32 {return 0u;}`)
  // The ring leak: the seam radius at its station, warped like the ring.
  const on=vent.name!=='none'
  L.push(`const VENT_ON=${on};`)
  if(on) {
    L.push(`const VENT_T=${f(vent.t)};`, `const VENT_R=${f(warpRadius(shape,vent.r,vent.t))};`, `const VENT_PORTS=${vent.ports}u;`,
      `const VENT_SHARE=${f(vent.share)};`, `const VENT_STATION=${f(vent.station)};`, `const VENT_FLICKER=${f(vent.flicker)};`, `const VENT_AFT=${f(vent.aft)};`,
      `const VENT_SPEED=vec2f(${f(vent.speed[0])},${f(vent.speed[1])});`, `const VENT_DRAG=vec2f(${f(vent.drag[0])},${f(vent.drag[1])});`,
      `const VENT_LIFE=vec2f(${f(vent.life[0])},${f(vent.life[1])});`)
  } else L.push(`const VENT_T=0.;`,`const VENT_R=0.;`,`const VENT_PORTS=1u;`,`const VENT_SHARE=0.;`,`const VENT_STATION=0.;`,`const VENT_FLICKER=0.;`,
    `const VENT_AFT=0.;`,`const VENT_SPEED=vec2f(0.);`,`const VENT_DRAG=vec2f(1.);`,`const VENT_LIFE=vec2f(1.);`)
  // The outside pipes' embers (shaders/pipe-embers.wgsl).
  const pg=pipeGeometry(shape,tube)
  L.push(`const PIPES_ON=${!!pg};`,`const PIPE_GLASS=${!!shape.cartridge};`)
  if(pg) {
    L.push(`const PIPE_N=${pg.pipes.length}u;`, `const PIPE_COUNT=${tube.count}u;`, `const PIPE_SPEED=${f(tube.speed)};`, `const PIPE_RADIUS=${f(pg.radius)};`,
      `var<private> PIPE_PTS:array<vec4f,${8*pg.pipes.length}>=array<vec4f,${8*pg.pipes.length}>(${pg.pipes.flatMap(p=>p.run).map(m=>`vec4f(${m.map(f)},0.)`).join(',')});`,
      `const PIPE_SPANS=array<vec2f,3>(${pg.spans.map(([a,b])=>`vec2f(${f(a)},${f(b)})`).join(',')});`)
  }
  return L.join('\n')+'\n'
}

// ---- numbers for PREDICTIONS ---------------------------------------------------------------------------------------
// Closed and opening arms against the glass: the innermost arm surface sits D + .006 outside the glass line
// (rest), swings about the hinge circle by .79 x opening. Returns the least clearance to the glass over the bulb.
function armClearance(s) {
  const H=hinge(s); let worst=Infinity, at=null
  for(let o=0;o<=1.0001;o+=.05) {
    const a=.79*o, c=cos(a), sn=sin(a)
    for(let t=1.37;t<=2.15;t+=.005) {
      const x=radius(s,t)+.006
      const r=H+(x-H)*c+(t-T0)*sn, tt=T0-(x-H)*sn+(t-T0)*c
      if(tt<T0||tt>2.127)continue
      const gap=r-radius(s,tt)
      if(gap<worst){worst=gap;at={opening:+o.toFixed(2),t:+t.toFixed(3)}}
    }
  }
  return {clearance:worst,at}
}
function numbers(s) {
  let vol0=0,vol=0,peak=[0,0],peak0=0
  for(let t=T0;t<=2.127;t+=.001){const r0=glass0(t)[0],r=radius(s,t);vol0+=r0*r0;vol+=r*r;if(r-r0>peak[0])peak=[r-r0,t];peak0=max(peak0,r0)}
  const max_r=(()=>{let m=0,at=0;for(let t=T0;t<=2.127;t+=.001){const r=radius(s,t);if(r>m){m=r;at=t}}return [m,at]})()
  const neck=s.neck==='hull'?{station:1.30,ring:[.491,warpRadius(s,.491,1.355)],glassRoot:[.433,radius(s,T0)]}
    :{station:2.14,collar:[.150,warpRadius(s,.150,2.115)],fluted:[.146,warpRadius(s,.146,2.144)],glassEnd:[.143,radius(s,2.127)]}
  return {name:s.name,hinge:hinge(s),swell:{dr:peak[0],t:peak[1],pct:100*peak[0]/glass0(peak[1])[0]},widest:max_r,
    volumePct:100*(vol/vol0-1),neck,choke:(s.neck==='throat'?max_r[0]/warpRadius(s,.150,2.115):max_r[0]/warpRadius(s,.491,1.355)),
    arms:armClearance(s)}
}

module.exports={SHAPES,TUBES,VENTS,FEEDLINE,byName,glass0,delta,radius,warpRadius,warpPoint,hinge,feedGeometry,pipeGeometry,block,numbers,T0,PITCH}

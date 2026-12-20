// The cockpit set: an authentic Firefly/Serenity dual-chair flight deck built
// for the wide-R camera (the film cuts into it, so the hull itself is hidden
// via cabin-mesh.wgsl Lens[33].y). Keeps the ship's own center console,
// pedestal, screens and Wash's dinosaurs copied triangle-for-triangle from the
// baked hull (`keep` boxes, extras.cjs), and surrounds them with:
//   - Dual sculpted pilot (+X, Wash) and co-pilot (-X) bucket seats with
//     rolled leather bolsters, quilted backs, brushed steel rear shells,
//     headrest posts and 4-point harness straps
//   - Wide unobstructed panoramic center windscreen (NO center vertical bar)
//     framed by Serenity's angled structural A-pillars and wrap-around side
//     quarter panes beneath a riveted overhead brow switch console
//   - Full wrap-around padded glareshield, outboard angled CRT monitor hoods,
//     twin pilot/co-pilot control yokes, and warm industrial ribbed bulkheads.
const {PI,cos,sin,tan}=Math

const steel=[96,104,108,152], chrome=[158,154,146,131], dark=[30,34,38,153]
const wall=[62,74,78,153], olive=[68,72,62,153], rubber=[28,27,26,126]
const brass=[174,124,66,154], copper=[152,86,48,154]
const leather=[68,42,30,125], pad=[40,28,24,22], harness=[156,108,48,56]
const quartz=[28,34,38,146]
const lampLit=rgb=>[...rgb,0,3]

// Hull regions whose triangles are copied into the set unchanged: the center
// console with its screens, pedestal and Wash's dinosaurs (clamped below
// y=0.428 so no stray upper canopy shards float above the windscreen sill).
const keep=[
  [[-.15,.29,1.9],[.15,.428,2.08]],
]
// Exclude the ship's original seats inside `keep`; the set builds its own
// detailed dual pilot & co-pilot chairs positioned cleanly for the wide-R shot.
const seats={boxes:[[[.02,.28,1.84],[.135,.56,1.975]],[[-.135,.28,1.84],[-.02,.56,1.975]]],
  codes:[24,22,125,151,126,124,127,0,12,115]}

const sill={y:.425,z:2.085}       // windscreen lower sill right behind console
const floor=.29, back=1.64, wallX=.275

const proportions={
  // Wide: panoramic Serenity bridge windscreen (owner-locked wide-R framing).
  wide:{half:.225,center:.132,top:.685,rake:.20,wrap:.065},
  // Tall: slightly taller/more upright variant if ever requested.
  tall:{half:.195,center:.115,top:.73,rake:.12,wrap:.075},
}

// Sculpted Serenity bucket pilot seat centered at (cx, z0) facing +Z.
// Includes steel floor pedestal, quilted leather seat & curved back, rolled
// side bolsters, brushed steel rear shell & rib spine (hero detail from
// over-the-shoulder wide-R), twin headrest posts, tapered headrest, armrests,
// and shoulder harness straps.
function pilotChair(h, cx, z0) {
  // Floor pedestal & swivel base
  h.box(cx, floor+.022, z0+.025, .062, .044, .068, dark)
  h.beam([cx, floor+.044, z0+.025], [cx, .332, z0+.028], .026, .026, steel)
  // Seat pan frame & cushion
  h.box(cx, .332, z0+.038, .092, .016, .092, dark)
  h.box(cx, .344, z0+.040, .084, .014, .084, pad)
  for(let i=0;i<3;i++)
    h.box(cx, .353, z0+.012+.026*i, .072, .007, .021, leather)
  // Swept curved seat back: u in [-1,1] wraps forward at the edges, v in [0,1] rises & reclines
  const backAt=(u,v,d)=>[cx+.044*u, .350+.102*v, z0-.014*v+.015*u*u+d]
  // Brushed dark-steel structural rear shell (visible from behind the seats!)
  h.grid(8, 3, (u,v)=>backAt(2*u-1, v, -.014), dark)
  h.grid(6, 3, (u,v)=>backAt(1.7*u-.85, .08+.84*v, -.018), steel)
  // Vertical spine ribs & bolted cross-brace on the rear shell
  for(const s of [-1,1])
    h.beam(backAt(s*.36,.08,-.019), backAt(s*.36,.92,-.019), .007, .007, dark)
  h.beam(backAt(-.68,.54,-.019), backAt(.68,.54,-.019), .008, .007, steel)
  h.beam(backAt(-.62,.86,-.019), backAt(.62,.86,-.019), .009, .008, dark)
  // Four quilted horizontal leather back cushions (front face)
  for(let i=0;i<4;i++)
    h.grid(6, 2, (u,v)=>backAt(1.62*u-.81, (i+.88*v)/4, .004*sin(PI*v)), leather)
  // Thick rolled side bolsters wrapping each flank of the chair
  for(const s of [-1,1]) {
    h.grid(5, 3, (u,v)=>backAt(s*(.84+.18*cos(PI*u)), v, .002+.017*sin(PI*u)), pad)
    // Shoulder harness straps over the top of the seat back
    h.grid(1, 2, (u,v)=>backAt(s*(.36+.14*u), .52+.46*v, .007), harness)
    h.box(cx+s*.019, .426, z0-.005, .009, .012, .005, brass)
    // Slim tubular armrests
    h.beam([cx+s*.050, .382, z0+.005], [cx+s*.050, .380, z0+.074], .009, .011, pad)
    h.beam([cx+s*.050, .344, z0+.014], [cx+s*.050, .380, z0+.014], .007, .007, steel)
  }
  // Twin chrome headrest posts rising cleanly from the top shoulder rail
  for(const s of [-1,1])
    h.beam([cx+s*.016, .448, z0-.013], [cx+s*.016, .468, z0-.015], .0045, .0045, chrome)
  // Tapered sculpted leather headrest with steel back plate (compact so it
  // frames the cockpit without blocking the horizon or throttle!)
  const hrAt=(u,v,d)=>[cx+(.030-.005*v)*u, .462+.030*v, z0-.014-.003*v+.006*u*u+d]
  h.grid(6, 2, (u,v)=>hrAt(2*u-1, v, -.009), dark)
  h.grid(6, 2, (u,v)=>hrAt(2*u-1, v, .005+.004*sin(PI*v)), leather)
}

// Compact pilot control yoke horn mounted ahead of each chair.
function controlYoke(h, cx) {
  h.beam([cx, floor+.02, 1.985], [cx, .392, 1.965], .012, .012, dark)
  h.box(cx, .392, 1.962, .054, .010, .012, steel)
  for(const s of [-1,1]) {
    h.beam([cx+s*.026, .392, 1.962], [cx+s*.032, .414, 1.958], .008, .009, rubber)
    h.box(cx+s*.032, .415, 1.958, .007, .004, .007, s>0?brass:dark)
  }
}

function cockpitSet(h, name='wide') {
  const p=proportions[name]
  if(!p)throw Error(`Unknown set proportions ${name}: ${Object.keys(proportions).join(', ')}`)
  const H=p.top-sill.y, topZ=sill.z+H*tan(p.rake)
  const zAt=y=>sill.z+(y-sill.y)*tan(p.rake)

  // ---- 1. Panoramic Serenity Windscreen (NO center vertical bar!) ----
  // Wide unobstructed center glass pane + two angled outer front panes + two
  // wrap-around side quarter panes sweeping back to the side bulkheads.
  const cBot=p.center, cTop=p.center*.86
  const oBot=p.half,   oTop=p.half*.92
  // Center panoramic pane
  h.grid(1,1,(u,v)=>{
    const y=sill.y+H*v, hw=cBot+(cTop-cBot)*v
    return [-hw+2*hw*u, y, zAt(y)]
  },quartz)
  // Left/right flanking panes + wrap-around quarter panes
  for(const s of [-1,1]) {
    h.grid(1,1,(u,v)=>{
      const y=sill.y+H*v, x0=cBot+(cTop-cBot)*v, x1=oBot+(oTop-oBot)*v
      return [s*(x0+(x1-x0)*u), y, zAt(y)-.018*u]
    },quartz)
    h.grid(1,1,(u,v)=>{
      const y=sill.y+H*v, x1=oBot+(oTop-oBot)*v
      return [s*(x1+(wallX-x1)*u), y, zAt(y)-.018-p.wrap*u]
    },quartz)
  }

  // Serenity's iconic angled trapezoidal A-pillars & outer corner frames
  for(const s of [-1,1]) {
    // Primary angled A-pillar flanking the wide center panoramic glass
    h.beam([s*cBot, sill.y, zAt(sill.y)-.005], [s*cTop, p.top, zAt(p.top)-.005], .012, .014, dark)
    h.beam([s*cBot, sill.y, zAt(sill.y)-.010], [s*cTop, p.top, zAt(p.top)-.010], .005, .004, steel)
    // Secondary angled corner mullion between front-side pane and wrap pane
    h.beam([s*oBot, sill.y, zAt(sill.y)-.022], [s*oTop, p.top, zAt(p.top)-.022], .011, .013, dark)
    // Rear bulkhead window frame post
    h.beam([s*wallX, sill.y, zAt(sill.y)-.018-p.wrap-.004], [s*wallX, p.top, zAt(p.top)-.018-p.wrap-.004], .016, .016, dark)
  }

  // Lower padded glareshield sill & faceted upper brow header
  h.beam([-cBot, sill.y-.004, sill.z-.006], [cBot, sill.y-.004, sill.z-.006], .015, .018, rubber)
  for(const s of [-1,1]) {
    h.beam([s*cBot, sill.y-.004, sill.z-.006], [s*oBot, sill.y-.004, sill.z-.024], .015, .018, rubber)
    h.beam([s*oBot, sill.y-.004, sill.z-.024], [s*wallX, sill.y-.004, sill.z-.024-p.wrap], .015, .018, rubber)
  }
  // Upper brow header & riveted brow coaming
  h.beam([-wallX, p.top+.004, topZ-.006], [wallX, p.top+.004, topZ-.006], .018, .018, dark)
  h.beam([-cTop, p.top-.008, topZ-.012], [cTop, p.top-.008, topZ-.012], .010, .014, steel)

  // ---- 2. Solid Lower Front Bulkhead & Wrap-Around Dual-Station Console ----
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u, floor+(sill.y-floor)*v, sill.z+.006], dark)
  // Full dark-rubberized glareshield top shelf (sits cleanly at y=0.385 right
  // under Wash's dinosaurs' feet so the whole dino diorama stands proud!).
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u, .385, 1.995+(sill.z+.005-1.995)*v], rubber)
  // Front sloped instrument fascia under the glareshield across both stations
  for(const s of [-1,1]) {
    // Wrap-around side wing dash connecting center console (|x|=.14) to side walls
    h.box(s*.205, .368, 2.025, .125, .078, .095, dark)
    h.grid(1,1,(u,v)=>[s*(.145+.12*u), .348+.056*v, 1.972+.038*v], olive)
    // Angled CRT / tactical radar monitor cowl for Pilot (+X) and Co-Pilot (-X)
    const mx=s*.182
    h.box(mx, .406, 2.032, .054, .042, .046, dark)
    h.box(mx, .406, 2.008, .044, .032, .004, steel)
    // Softly glowing muted scope CRT screen facing aft toward the seat
    h.box(mx, .406, 2.005, .036, .024, .002, lampLit(s>0?[62,155,172]:[186,124,48]))
    // Recessed aviation toggle/indicator row below each outboard CRT
    for(let i=0;i<5;i++) {
      const bx=s*(.156+.019*i)
      h.box(bx, .372, 1.988, .007, .005, .004, lampLit((i===0)?[210,72,42]:(i%2===0)?[215,152,54]:[74,195,148]))
      h.beam([bx, .360, 1.984], [bx, .356, 1.976], .0025, .0025, chrome)
    }
  }
  // Dual pilot & co-pilot control yokes
  controlYoke(h, .095)
  controlYoke(h, -.095)

  // ---- 3. Roof, Structural Ribs & Serenity Overhead Switch Bank ----
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u, p.top+.014, back+(topZ-back)*v], dark)
  for(const z of [1.74, 1.88, 2.01])
    h.beam([-wallX, p.top+.004, z], [wallX, p.top+.004, z], .014, .012, steel)
  // Angled central overhead switch panel + twin grab rails
  h.box(0, p.top-.022, 1.955, .17, .034, .095, dark)
  h.box(0, p.top-.040, 1.955, .155, .004, .085, olive)
  for(let i=0;i<7;i++) for(let j=0;j<2;j++)
    h.box(-.06+.02*i, p.top-.043, 1.928+.052*j, .007, .002, .007,
      lampLit((i+j)%5===0?[220,68,42]:(i+j)%3===0?[82,205,138]:[225,156,52]))
  for(const s of [-1,1])
    h.beam([s*.105, p.top-.034, 1.89], [s*.105, p.top-.034, 2.02], .005, .005, steel)

  // ---- 4. Lived-in Industrial Side Walls, Ribs & Hydraulic Conduits ----
  for(const s of [-1,1]) {
    h.grid(1,1,(u,v)=>[s*wallX, floor+(p.top-floor)*v, back+(sill.z-.018-p.wrap-back)*u], wall)
    h.grid(1,1,(u,v)=>[s*wallX, floor+(sill.y-floor)*v, (sill.z-.018-p.wrap)+(sill.z+.006-(sill.z-.018-p.wrap))*u], dark)
    // Vertical structural ribs along each cabin bulkhead
    for(const z of [1.74, 1.86, 1.96])
      h.beam([s*(wallX-.007), floor, z], [s*(wallX-.007), p.top, z], .012, .014, dark)
    // Riveted inspection plates
    for(const [z0,z1] of [[1.75,1.85],[1.87,1.955]])
      h.plate((u,v,d)=>[s*(wallX-.003-d), .48+.055*v, (z0+z1)/2+(z1-z0)/2*u], olive, .004)
    // Copper & brass hydraulic conduit runs along upper & lower wall
    for(const [y,r,m] of [[.57,.0055,copper],[.585,.0038,brass],[.355,.007,copper]])
      h.pipe([[s*(wallX-.012),y,back],[s*(wallX-.012),y,sill.z-.018-p.wrap-.01]], r, m, [0,1,0], 10)
    // Subtle warm recessed cabin work-strip overhead (replaces harsh cyan neon)
    h.box(s*(wallX-.007), .615, 1.89, .004, .012, .048, lampLit([210,164,104]))
    // Compact aviation breaker/annunciator panel (toned down vs giant neon tiles)
    h.box(s*(wallX-.010), .462, 1.965, .007, .052, .076, dark)
    for(let i=0;i<4;i++) for(let j=0;j<3;j++)
      h.box(s*(wallX-.014), .446+.015*j, 1.940+.017*i, .002, .0045, .0045,
        lampLit((i+j)%5===0?[205,65,40]:(i+j)%3===0?[78,192,160]:[215,152,55]))
  }

  // ---- 5. Rubberized Deck Floor & Center Aisle Runner ----
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u, floor, back+(sill.z-back)*v], rubber)
  h.box(0, floor+.002, 1.82, .072, .004, .32, dark)

  // ---- 6. Dual Sculpted Pilot (+X) & Co-Pilot (-X) Chairs ----
  pilotChair(h, .095, 1.855)   // Port / Screen-Left: Wash's pilot seat (behind dinosaurs!)
  pilotChair(h, -.095, 1.855)  // Starboard / Screen-Right: Co-pilot seat (foreground anchor in wide-R!)
}

if(typeof module!=='undefined')module.exports={cockpitSet,proportions,keep,seats}

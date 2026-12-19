// Ship parts this study adds, as named, reusable generators. Each is a mesh.js
// detail (the ship's own helpers and paint IDs), built into the `Extra` table
// by extras.cjs and drawn with the ship's surface shader in extras.loft, so
// they are lit, shadowed by the cabin rig and reflected like the rest.
//
// Groups: every vertex belongs to one group, which extras-surface.wgsl moves:
//   0 fixed, 1 the throttle lever (turns about x through Lens[16].xyz by
//   Lens[15].w), 2 a latch riding on the lever (turns about x through
//   Lens[22].xyz by Lens[22].w, after the lever's turn).
// Lamps: paint kind 3 with code 200+i is lamp i (0-7), whose level is
// Lens[20+i/4][i%4] (extras-surface.wgsl).
const {PI,cos,sin}=Math, tau=2*PI

// Ship paint IDs (see ../../orbital_burn/fitted-finish.wgsl): 127 nickel,
// 152 machined steel, 153 blackened, 154 brass/copper, 126 rubber, 156 lacquer.
const steel=[150,152,150,152], dark=[46,52,54,153], brass=[178,128,70,154], nickel=[182,176,147,127]
const rubber=[40,38,35,126], red=[150,32,22,156], ivory=[220,205,170,56], black=[24,26,27,153]
const lamp=(i,rgb)=>[...rgb,200+i,3]

// The pedestal's top (mesh.js: box(0,.422,1.957,.037,.008,.128)) at y .426,
// z 1.893..2.021. Every throttle pivots at `pivot`, upright at angle 0, and
// is pulled aft (negative angle): toward the pilot and down.
const pivot=[0,.418,1.965]
const along=(p,u,v,w)=>[p[0]+u,p[1]+v,p[2]+w]
// Lever-local point at angle 0: u across (x), v up the lever, w forward.
// Throttle parts are drawn at K times the numbers written below (1.4 in the
// ship's cabin; the cockpit set's hero throttle is larger: throttlesAt(K)).
function throttlesAt(K) {
const L=(u,v,w)=>along(pivot,K*u,K*v,K*w)
// An arc of the lever's swing at radius r, from angle a to b (0 up, + forward).
const swing=(x,r,t)=>[K*x,pivot[1]+K*r*cos(t),pivot[2]+K*r*sin(t)]
// The base every design shares: a dark housing on the pedestal with a slot,
// and the lamps (0 armed amber, 1-5 travel green, 6 launch red) on the
// pilot's side of the slot.
function housing(h,x0) {
  const z=pivot[2], k=K/1.4
  h.box(0,.4275,z,.03,.003/k,.04,dark)
  for(const s of [-1,1])h.box(s*.0062*k,.4295,z,.002,.0012/k,.036,steel)
  for(let i=0;i<7;i++)h.box(x0*k,.4297,z+(-.0165+.0055*i)*k,.0032,.001/k,.0032,lamp(i,i===0?[255,170,40]:i===6?[255,60,40]:[90,255,120]))
}

// Each throttle: base(h) fixed parts, lever(h) the moving parts (group 1),
// latch(h) group 2 if any; `length` pivot to grip centre, `grip` the grip's
// half width, `travel` [rest, armed, pulled] angles, `latchHinge` (lever
// local) and `latchOpen` when there is a latch, `line` what it is.
// Widths, heights and radii scale with the parts (k), positions through L and swing.
const k=K/1.4
const sc=h=>({...h,beam:(a,b,w,hh,m)=>h.beam(a,b,w*k,hh*k,m),pipe:(p,r,m,ref,n)=>h.pipe(p,r*k,m,ref,n),
  box:(x,y,z,w,hh,l,m)=>h.box(x,y,z,w*k,hh*k,l*k,m),socket:(at,r)=>h.socket(at,r*k)})
const designs={
  quadrant:{
    line:'Heavy T-handle in a gated brass quadrant: detent notches and engraved marks on both cheeks, a knurled grip with red end caps, lamps beside the slot.',
    length:.019*K, grip:.009*K, travel:[.45,.55,-1.1],
    base(h){
      housing(h,.0115)
      for(const s of [-1,1]){
        // Brass quadrant cheek: a low sector of the swing, notched rim
        // (detents) and engraved ticks, beside the slot.
        const x=s*.0062
        for(const d of [0,s*.0009])h.grid(14,1,(a,r)=>swing(x+d,.004+.0085*r,-1.4+2.05*a),brass)
        for(let k=0;k<=7;k++){
          const t=-1.4+2.05*k/7
          h.beam(swing(x+s*.0006,.0118,t),swing(x+s*.0006,.0132,t),.0011,.0011,brass)
          h.beam(swing(x+s*.001,.0075,t),swing(x+s*.001,.0105,t),.00025,.00025,black)
        }
        h.socket((u,v,d)=>[x+s*(.0009+d),pivot[1]+u,pivot[2]+v],.0016)
      }
    },
    lever(h){
      h.beam(L(0,0,0),L(0,.0175,0),.0026,.0022,steel)
      h.beam(L(0,.003,0),L(0,.008,0),.0032,.0032,nickel)
      // Knurled T grip along x: ridges as alternating rubber and steel bands.
      for(let k=0;k<8;k++)h.pipe([L(-.008+.002*k,.019,0),L(-.008+.002*(k+1),.019,0)],k%2?.0026:.0029,k%2?rubber:steel,[0,1,0],14)
      for(const s of [-1,1])h.pipe([L(s*.008,.019,0),L(s*.0095,.019,0)],.0021,red,[0,1,0],12)
    }
  },
  latch:{
    line:'Twin levers joined by one grip, under a red spring latch the thumb flips up before the pull; lamps beside the slot.',
    length:.018*K, grip:.008*K, travel:[.45,.55,-1.1], latchHinge:[0,.0208*K,-.0035*K], latchOpen:2.1,
    base(h){
      housing(h,-.0115)
      for(const s of [-1,1])h.box(s*.0085,.4315,pivot[2],.0026,.0045,.034,steel)
    },
    lever(h){
      for(const s of [-1,1])h.beam(L(s*.004,0,0),L(s*.004,.0175,0),.0018,.0018,steel)
      h.pipe([L(-.0075,.0185,0),L(.0075,.0185,0)],.0026,rubber,[0,1,0],14)
      for(const s of [-1,1])h.pipe([L(s*.0075,.0185,0),L(s*.0088,.0185,0)],.0029,nickel,[0,1,0],14)
    },
    latch(h){
      // A red flap lying back over the grip, hinged behind it.
      const H=(u,v,w)=>L(u,.0208+v,-.0035+w)
      h.beam(H(0,0,0),H(0,0,.0075),.008,.0011,red)
      h.box(...H(0,.0008,.0075),.005,.0013,.0013,ivory)
    }
  },
  dring:{
    line:'D-ring pull on a short curved rail between guard hoops; lamps beside the rail, one at each stop the carriage passes.',
    length:.018*K, grip:.0075*K, travel:[.45,.55,-1.1],
    base(h){
      housing(h,.0115)
      for(const s of [-1,1]){
        h.pipe(Array.from({length:13},(_,k)=>swing(s*.0048,.0135,-1.4+2.05*k/12)),.0009,nickel,[1,0,0],8)
        h.pipe(Array.from({length:13},(_,k)=>swing(s*.0085,.018,-1.45+2.1*k/12)),.0009,steel,[1,0,0],8)
      }
    },
    lever(h){
      h.beam(L(0,0,0),L(0,.013,0),.0028,.0022,steel)
      h.box(...L(0,.0135,0),.011,.0026,.0042,dark)
      // The D: a flat bar along x and a semicircle above it.
      h.pipe([L(-.0075,.0155,0),L(.0075,.0155,0)],.0015,nickel,[0,1,0],10)
      h.pipe(Array.from({length:13},(_,k)=>{const t=PI*k/12;return L(-.0075*cos(t),.0155+.0075*sin(t),0)}),.0019,rubber,[0,0,1],10)
    }
  }
}
for(const d of Object.values(designs))for(const f of ['base','lever','latch'])if(d[f]){const g=d[f];d[f]=h=>g(sc(h))}
return designs
}
const throttles=throttlesAt(1.4)

// The fireflies' feed line: one of the two axial copper lines on the drive
// collar (azimuth .333 rad about the drive axis, centre radius .505 from it,
// pipe radius .019), from z -1.014 (forward, the hull side) to z -1.331
// (aft, where it enters the collar in front of the bulb; it runs under the
// collar from about z -1.16, so the sight glasses sit forward of that). The engine is the
// aft (-z) end; the embers flow from `from` to `to`. Spans are fractions of
// the line, each a quartz sight glass with brass collars.
// One long sight glass (about three pipe diameters) on the exposed stretch.
// Spans are fractions of the line, at most three (pipe-embers.wgsl rows 27-28).
const feedLine={from:[.4815,.1526,-1.02],to:[.4815,.1526,-1.29],radius:.019,
  spans:[[.08,.43]]}
// A sight glass on an axial line (from/to share x and y): a clear quartz tube
// (thick wall: an outer and a sootier inner face) between two dark steel
// collars with a brass band and a clamp ring.
function sightGlasses(h,line=feedLine) {
  const [cx,cy]=line.from, z=t=>line.from[2]+(line.to[2]-line.from[2])*t
  const quartz=[30,36,40,146], soot=[60,52,44,146], collar=[70,74,76,153]
  for(const [a,b] of line.spans){
    const za=z(a),zb=z(b)
    // Thick-walled quartz: outer and inner faces, a sootier inner one.
    h.lathe(cx,cy,[[za,line.radius*.98],[zb,line.radius*.98]],quartz,28)
    h.lathe(cx,cy,[[zb,line.radius*.72],[za,line.radius*.72]],soot,28)
    // Brass collars with a rolled lip at each end, and a steel clamp band.
    for(const [e,s] of [[za,1],[zb,-1]]){
      h.lathe(cx,cy,[[e-s*.0005,line.radius*.95],[e-s*.0005,line.radius*1.25],[e+s*.007,line.radius*1.25],
        [e+s*.008,line.radius*1.12],[e+s*.009,line.radius*1.04]],collar,28)
      h.band(cx,cy,e+s*.0035,line.radius*1.27,.0015,brass,28)
      h.band(cx,cy,e+s*.012,line.radius*1.06,.0025,steel,28)
    }
  }
}

if(typeof module!=='undefined')module.exports={throttles,throttlesAt,sightGlasses,feedLine,pivot}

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

// Pivot beneath the starboard launch plinth (set.js). Both the hand
// and the moving groups use this origin through inserts.cjs.
const pivot=[-.041,.418,2.042]
const along=(p,u,v,w)=>[p[0]+u,p[1]+v,p[2]+w]
// Lever-local point at angle 0: u across (x), v up the lever, w forward.
// Throttle parts are drawn at K times the numbers written below (1.4 in the
// ship's cabin; the cockpit set's hero throttle is larger: throttlesAt(K)).
function throttlesAt(K) {
const L=(u,v,w)=>along(pivot,K*u,K*v,K*w)
// An arc of the lever's swing at radius r, from angle a to b (0 up, + forward).
const swing=(x,r,t)=>[pivot[0]+K*x,pivot[1]+K*r*cos(t),pivot[2]+K*r*sin(t)]
// The base every design shares: a dark housing on the pedestal with a slot,
// and the lamps (0 armed amber, 1-5 travel green, 6 launch red) on the
// pilot's side of the slot.
function housing(h,x0) {
  const [x,,z]=pivot, k=K/1.4
  h.box(x,.4275,z,.03,.003/k,.04,dark)
  for(const s of [-1,1])h.box(x+s*.0062*k,.4295,z,.002,.0012/k,.036,steel)
  for(let i=0;i<7;i++)h.box(x+x0*k,.4297,z+(-.0165+.0055*i)*k,.0032,.001/k,.0032,lamp(i,i===0?[255,170,40]:i===6?[255,60,40]:[90,255,120]))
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
        // Bridge both cheek skins so they have a solid silhouette at a rake.
        h.grid(14,1,(a,v)=>swing(x+s*.0009*v,.0125,-1.4+2.05*a),brass)
        for(const t of [-1.4,.65])h.grid(1,1,(u,v)=>swing(x+s*.0009*v,.004+.0085*u,t),brass)
        // Phosphor inset in the cheek, separate from the chase lamps.
        h.grid(12,1,(u,v)=>swing(x+s*.00093,.0107+.00058*v,-1.13+1.71*u),[176,84,24,0,3])
        h.socket((u,v,d)=>[pivot[0]+K*(x+s*.0009)+s*d,pivot[1]+.017+u,pivot[2]+v],.0016)
      }
    },
    lever(h){
      h.beam(L(0,0,0),L(0,.0175,0),.0026,.0022,steel)
      h.beam(L(0,.003,0),L(0,.008,0),.0032,.0032,nickel)
      // Knurled T grip along x: ridges as alternating rubber and steel bands.
      for(let k=0;k<8;k++)h.pipe([L(-.008+.002*k,.019,0),L(-.008+.002*(k+1),.019,0)],k%2?.0026:.0029,k%2?rubber:steel,[0,1,0],14)
      for(const s of [-1,1]){
        // Turn the end caps back over the open grip and seat the locator
        // ring between the red collar and its steel ferrule.
        const cap=[[.00799,.00214],[.0085,.00214],[.00854,.00198],[.00932,.00198],[.0096,.0017],[.0096,.00001]]
        for(const [a,b,m] of [[0,1,[184,65,22,0,3]],[1,4,red],[4,5,nickel]])
          h.grid(12,b-a,(u,v)=>{
            const [x,r]=cap[a+Math.round(v*(b-a))]
            return L(s*x,.019+r*cos(tau*u),r*sin(tau*u))
          },m,true)
      }
    }
  },
  latch:{
    line:'Twin levers joined by one grip, under a red spring latch the thumb flips up before the pull; lamps beside the slot.',
    length:.018*K, grip:.008*K, travel:[.45,.55,-1.1], latchHinge:[0,.0208*K,-.0035*K], latchOpen:2.1,
    base(h){
      housing(h,-.0115)
      for(const s of [-1,1])h.box(pivot[0]+s*.0085,.4315,pivot[2],.0026,.0045,.034,steel)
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
// One long sight glass (about three pipe diameters) centered over the paired
// return lines (collar.js a=.292, r=.505 -> [.4836, .1454]) on the exposed
// stretch between the forward and aft swaged unions.
// Spans are fractions of the line, at most three (pipe-embers.wgsl rows 27-28).
const feedLine={from:[.4836,.1454,-1.02],to:[.4836,.1454,-1.29],radius:.0215,
  spans:[[.08,.43]]}
// A sight glass on an axial line (from/to share x and y): a clear thick-walled
// quartz tube between closed dark-iron collars with aged bronze trim bands and
// an external mid-tube clamp strap bolted back into the drive collar.
function sightGlasses(h,line=feedLine) {
  const [cx,cy]=line.from, R=line.radius, z=t=>line.from[2]+(line.to[2]-line.from[2])*t
  const quartz=[30,36,40,146], soot=[54,46,38,146]
  const collar=[52,56,58,153], agedBronze=[148,96,52,154], clampSteel=[92,96,98,152]
  const radial=Math.hypot(cx,cy), rx=cx/radial, ry=cy/radial, tx=-ry, ty=rx
  for(const [a,b] of line.spans){
    const za=z(a),zb=z(b),zm=.5*(za+zb)
    // Clear thick-walled quartz: outer and inner faces.
    h.lathe(cx,cy,[[za,R*.98],[zb,R*.98]],quartz,32)
    h.lathe(cx,cy,[[zb,R*.82],[za,R*.82]],soot,32)
    // Closed dark-iron end collars with machined bevels, recessed dark bore
    // orifices, an aged bronze ring and a flush rear clamp collar.
    for(const [e,s] of [[za,1],[zb,-1]]){
      // Inner lip facing the glass, closing down to the recessed ember orifice.
      h.lathe(cx,cy,[[e-s*.001,R*.42],[e-s*.001,R*.84]],collar,32)
      h.lathe(cx,cy,[[e-s*.001,R*.42],[e+s*.005,R*.42]],black,24)
      h.lathe(cx,cy,[[e+s*.005,R*.42],[e+s*.005,.0005]],black,24)
      // Main stepped flange gripping the outside of the quartz tube.
      h.lathe(cx,cy,[[e-s*.002,R*.985],[e-s*.002,R*1.22]],collar,32)
      h.lathe(cx,cy,[[e-s*.002,R*1.22],[e-s*.0008,R*1.26],[e+s*.0072,R*1.26],[e+s*.0086,R*1.21]],collar,32)
      h.lathe(cx,cy,[[e+s*.0086,R*1.21],[e+s*.0086,R*1.12]],collar,32)
      h.lathe(cx,cy,[[e+s*.0086,R*1.12],[e+s*.013,R*1.12],[e+s*.0135,R*1.04]],collar,32)
      // Closed rear face sealing cleanly onto the paired copper return pipes.
      h.lathe(cx,cy,[[e+s*.0135,R*1.04],[e+s*.0135,R*.42]],collar,32)
      // Raised bevelled aged-bronze trim band around the collar barrel.
      h.lathe(cx,cy,[[e+s*.0022,R*1.258],[e+s*.0028,R*1.295],[e+s*.0052,R*1.295],[e+s*.0058,R*1.258]],agedBronze,32)
      // Flush machined steel clamp ring seated on the rear shoulder.
      h.lathe(cx,cy,[[e+s*.0092,R*1.118],[e+s*.0096,R*1.16],[e+s*.0122,R*1.16],[e+s*.0126,R*1.118]],clampSteel,32)
    }
    // External mid-tube support strap wrapping cleanly outside the glass
    // (never clipping the quartz wall), with a bronze bead and mounting foot.
    h.lathe(cx,cy,[[zm-.0046,R*.995],[zm-.0046,R*1.13]],collar,32)
    h.lathe(cx,cy,[[zm-.0046,R*1.13],[zm-.0038,R*1.155],[zm+.0038,R*1.155],[zm+.0046,R*1.13]],collar,32)
    h.lathe(cx,cy,[[zm+.0046,R*1.13],[zm+.0046,R*.995]],collar,32)
    h.lathe(cx,cy,[[zm-.0016,R*1.152],[zm-.0011,R*1.182],[zm+.0011,R*1.182],[zm+.0016,R*1.152]],agedBronze,32)
    // Solid dark-iron saddle foot anchoring the clamp strap back into the collar bed.
    h.beam([cx-rx*R*1.06,cy-ry*R*1.06,zm],[cx-rx*(R*1.06+.028),cy-ry*(R*1.06+.028),zm],.0095,.016,collar)
    for(const side of [-1,1]){
      h.beam([cx+tx*side*R*1.08-rx*.002,cy+ty*side*R*1.08-ry*.002,zm],
        [cx+tx*side*R*1.24-rx*.002,cy+ty*side*R*1.24-ry*.002,zm],.007,.007,collar)
    }
  }
}

if(typeof module!=='undefined')module.exports={throttles,throttlesAt,sightGlasses,feedLine,pivot}

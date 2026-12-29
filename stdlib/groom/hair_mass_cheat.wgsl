// SPDX-License-Identifier: Apache-2.0
// Sculpt in portrait millimetres. No camera or bindings here. The caller
// fits the crown directions to its support planes and supplies jaw anchors.
const HM_PI = 3.141592654;
const HM_COUNT = 144u;
const HM_STEPS = 36u;
const HM_RING = 8u;
const HM_ROWS = (HM_STEPS+1u)*3u;
const HM_CROWN = 0u;
const HM_DRAPE = 1u;
const HM_TENDRIL = 2u;
const HM_COIL = 3u;
const HM_JAW = 4u;
const HM_NAPE = 5u;
const HM_TAIL = 6u;
const HM_BUN = 7u;
const HM_TEMPLE = 8u;
const HM_DISABLED = 9u;

struct HM_Lock {
    kind: u32, style: u32, index: u32, lanes: u32,
    noise: vec3f, phase: f32, root: vec3f,
}
struct HM_Point {
    center: vec3f, outward: vec3f, radii: vec2f, twist: f32,
}
fn hm_lock(style: u32, id: u32, seed: vec3f) -> HM_Lock {
    var g = HM_Lock(HM_CROWN,style,id,24u,seed,seed.x*6.2831853,vec3f(0));
    switch style {
        case 2u: {
            if id>=138u { g.kind=HM_TENDRIL; g.index=id-138u; g.lanes=3u; }
            else if id>=126u { g.kind=HM_TEMPLE; g.index=id-126u; g.lanes=6u; }
            else if id>=72u { g.kind=HM_DRAPE; g.index=id-72u; g.lanes=18u; }
        }
        case 1u: { g.kind=HM_COIL; }
        case 3u: {
            if id>=108u { g.kind=HM_JAW; g.index=id-108u; g.lanes=18u; }
            else if id>=88u { g.kind=HM_TAIL; g.index=id-88u; g.lanes=20u; }
            else if id>=80u { g.kind=HM_NAPE; g.index=id-80u; g.lanes=8u; }
            else if id>=72u { g.kind=HM_TEMPLE; g.index=id-72u; g.lanes=4u; }
        }
        case 4u: {
            g.lanes=30u;
            if id>=114u { g.kind=HM_BUN; g.index=id-114u; g.lanes=15u; }
            else if id>=102u { g.kind=HM_NAPE; g.index=id-102u; g.lanes=12u; }
            else if id>=90u { g.kind=HM_TEMPLE; g.index=id-90u; g.lanes=6u; }
        }
        default: {
            g.lanes=32u;
            if id>=120u { g.kind=HM_JAW; g.index=id-120u; g.lanes=24u; }
            else if id>=96u { g.kind=HM_TEMPLE; g.index=id-96u; g.lanes=12u; }
        }
    }
    return g;
}
fn hm_unit(v: vec3f, fallback: vec3f) -> vec3f {
    return select(fallback,v*inverseSqrt(max(1e-10,dot(v,v))),dot(v,v)>1e-10);
}
fn hm_lane(g: HM_Lock) -> f32 {
    return 2.*(f32(g.index%g.lanes)+.24+.52*g.noise.y)/f32(g.lanes)-1.;
}
fn hm_envelope(g: HM_Lock, t: f32) -> f32 {
    // Keep enough width late in the fall for separate bundles to end at
    // different heights. Only the last ring must collapse geometrically.
    let tip = (1.-.64*smoothstep(.58+.16*g.noise.y,.96,t))*(1.-smoothstep(.90,1.,t));
    return (.23+.77*smoothstep(0.,.17,t))*tip*(.92+.08*sin(g.phase+12.*t));
}

// A rounded contact over a few millimetres prevents a kink at the
// transition between a hanging guide and a shoulder-supported guide.
fn hm_contact(z: f32, limit: f32) -> f32 {
    let gap = z-limit;
    return .5*(z+limit-sqrt(gap*gap+16.));
}

// Three overlapping falls. The outer fans turn out over the trapezius
// while the middle breaks into uneven, shorter points above the bust cut.
fn hm_drape(g: HM_Lock, t: f32) -> HM_Point {
    let layer = f32(g.index/g.lanes);
    let u = hm_lane(g);
    let side = sign(u);
    let a = abs(u);
    // Stagger the three falls so their gaps do not line up on the rim.
    let phi = u*(1.21+.07*layer)+.072*sin(11.*u+layer)+.048*sin(3.8*layer+5.*u);
    // One broad left fall carries its neighbours toward the shoulder.
    // Keep the three depth layers and the ear/shoulder limits below.
    let sweep = 1.-smoothstep(.12,.58,abs(u+.38));
    let wave = 9.*u+2.7*layer+mix(.55,.20,sweep)*g.phase;
    let start = 343.-18.*layer-12.*a+11.*g.noise.z;
    let end = 94.+22.*layer+39.*g.noise.x+12.*cos(7.*u);
    let y = mix(start,end,t);
    let open = smoothstep(.03,.69,t);
    let shoulder = 1.-smoothstep(128.,215.,y);
    let width = 71.+6.*layer+open*(12.+3.*layer)+10.*shoulder;
    // The occiput recedes 30 mm into the nape. Let the inner layer
    // follow the neck before each successive fall fans farther out.
    let depth = 83.+9.*layer+open*(6.-5.*a)-27.*(1.-smoothstep(216.,310.,y));
    let bend = .057*(y-143.)+wave;
    let roll = sin(bend)+.39*sin(1.7*bend+g.phase);
    var x = width*sin(phi)+(2.+5.*open)*roll-10.*sweep*sin(HM_PI*t);
    var z = 21.-depth*cos(phi)+open*(5.5*cos(bend)-10.*a);
    // Keep the superior helix open, then follow the rear edge of the
    // shoulder. The rear hull grows from z=-40 at y=180 to -82 at 110.
    let ear = smoothstep(46.,69.,abs(x))*smoothstep(214.,268.,y);
    z = hm_contact(z,mix(20.,-22.-4.*layer+3.*roll,ear));
    let edge = (8.+32.*smoothstep(133.,180.,y))*smoothstep(48.,115.,abs(x));
    let back = -84.+.52*(clamp(y,100.,204.)-100.)+edge;
    let contact = back-7.-8.*layer+3.8*cos(bend);
    z = mix(hm_contact(z,contact),z,smoothstep(190.,230.,y));
    x+=side*6.*shoulder*a;
    let n = normalize(vec3f(sin(phi),.04,-cos(phi)));
    let fold = sin(.68*bend+g.phase);
    let radii = vec2f(13.4-1.65*layer,5.0-.65*layer)*(.83+.34*g.noise.z)
              * vec2f(1.+.16*fold+sweep*(.31-.21*layer),1.-.14*fold);
    return HM_Point(vec3f(x,y,z),n,radii*hm_envelope(g,t),
        .22*sin(bend)+(.42+.68*g.noise.y)*sin(4.4*t+wave)*open);
}

// Low swept sections over the pinna. The fitted superior helix reaches
// y=300..313 mm and the Silvan point extends behind z=0. Rise before
// passing the ear, then overlap the occipital sweep behind it.
fn hm_temple(g: HM_Lock, t: f32) -> HM_Point {
    let side = select(-1.,1.,g.index>=g.lanes);
    let u = .5+.5*hm_lane(g);
    let crest = array<f32,5>(.066,.052,.111,.060,-.006)[g.style];
    let length_scale = select(1.,.69+.23*g.noise.x,g.style==0u);
    let az = 1.30-.13*u+t*length_scale*(.93+.29*g.noise.z+.18*u);
    let y0 = -.13+.38*u+.025*sin(g.phase);
    let wave = sin(g.phase*.46+4.6*t+3.*u);
    let break_up = select(.033,.061,g.style==4u)*wave;
    let y = mix(y0,crest+.34*u+break_up,smoothstep(0.,.255,t))
          - (.39+.18*g.noise.y)*smoothstep(.44+.11*u,1.,t);
    let d = normalize(vec3f(side*sin(az),y,cos(az)));
    // The convex support bridges up to 7 mm of temporal hollow.
    let lift = mix(-8.5,1.+1.9*u+1.15*wave,smoothstep(0.,.23,t));
    var width = 4.2+18./f32(g.lanes)+.85*wave;
    if g.style==3u { width*=1.27; }
    if g.style==4u { width*=.60+.45*g.noise.z; }
    return HM_Point(vec3f(lift,0,0),d,vec2f(width,1.65+.91*u)*hm_envelope(g,t),
                    .23*wave+.16*side*t);
}

fn hm_tendril(g: HM_Lock, t: f32) -> HM_Point {
    let side = select(-1.,1.,g.index>=g.lanes);
    let i = f32(g.index%g.lanes);
    let short_side = side>0.;
    let a = g.phase*.44+side*.83+t*(select(6.4,9.2,short_side)+3.4*g.noise.y);
    // The first third is carried by the crown and the release arc.
    let y = mix(321.+12.*i,135.+24.*i+29.*g.noise.z+10.*side,saturate(1.5*t-.5));
    let roll = 1.-smoothstep(112.,207.,y);
    // The temple wisp stays anterior to the pinna, then rolls forward
    // onto the clavicle instead of disappearing through the shoulder.
    let temple = smoothstep(224.,258.,y);
    let x = 72.+1.35*i-3.2*temple+select(4.6,2.7,short_side)*sin(a)+9.*roll;
    let z = 63.+18.*temple-3.4*i+6.*cos(a)+14.*roll;
    let width = mix(select(3.85,2.45,short_side),.66,i*.5)*(.83+.17*sin(4.*t+g.phase));
    return HM_Point(vec3f(side*x,y,z),normalize(vec3f(side,.06,.55)),
        width*vec2f(1,.39)*hm_envelope(g,t),.92*sin(a*.56)+.48*t);
}

// Signed longitude on the scaled skull. Use the same boundary for the
// first row of locks and the hairline root distribution.
// The widow's peak is shallow on the cropped style, deeper on the elf.
fn hm_hairline(az: f32, style: u32) -> f32 {
    let a = abs(az);
    let mid = array<f32,5>(.51,.53,.48,.52,.55)[style];
    let arch = array<f32,5>(.091,.042,.105,.046,.072)[style];
    let front = mid+arch*smoothstep(.015,.55,a)-.105*smoothstep(.57,1.01,a);
    let side = select(-.17,-.045,style==1u);
    let nape = mix(side,-.49,smoothstep(1.52,2.47,a));
    let kink = .015*sin(16.*az+.7)+.012*cos(8.*az-.5);
    let recession = select(0.,smoothstep(.22,.65,a)*(.026*sin(11.*az)+.014*sin(23.*az+.8)),style==0u);
    return mix(front+kink+recession,nape,smoothstep(.91,1.39,a));
}

fn hm_skull_arc(s: f32, phi: f32) -> vec3f {
    let theta = .58+3.09*s;
    let mid = vec3f(0,sin(theta),cos(theta));
    let edge = normalize(vec3f(1.-.33*s,
        -.16+.35*smoothstep(0.,.19,s)-.66*smoothstep(.28,1.,s),
        .25-.49*smoothstep(.02,.41,s)-.49*smoothstep(.32,1.,s)));
    return normalize(mid*cos(phi)+edge*abs(sin(phi))*vec3f(sign(phi),1,1));
}

// Cross sections run from the irregular part to the temporal margin.
// Longitude advances over the vertex and down the occiput. The third
// row compresses into the pin or tie only on the gathered styles.
fn hm_crown(g: HM_Lock, t: f32) -> HM_Point {
    let coil = g.kind==HM_COIL;
    let row = f32(g.index/g.lanes);
    let rows = select(3.,6.,coil);
    // Equal angles leave up to 35 mm between roots on the steep temple.
    // Halve the first-row jitter, pack the corners and relax over the crown.
    let lane = hm_lane(g)-select(0.,.52*(g.noise.y-.5)/f32(g.lanes),row==0.);
    let entry_lane = lane+.16*sin(HM_PI*lane);
    let side = sign(lane);
    let phase = 7.*lane+row*.91+g.phase*.34;
    let gathered = g.style>=3u;
    let extent = select(1.,.84,gathered);
    let start = select(row+.34*(g.noise.z-.5),0.,row==0.)*extent/rows;
    let finish = min(extent+.03*g.noise.x,start+extent*(1.38+.38*g.noise.y)/rows);
    let s = max(0.,mix(start,finish,t));
    // The last coil course runs out of skull in as little as 10 mm.
    // Reduce the orbit there so a tip cannot reverse along its own axis.
    let rear = select(0.,smoothstep(.72,.88,start),coil);
    let part = array<f32,5>(-.19,0.,-.047,0.,-.10)[g.style];
    let seam = part+.011*sin(18.*s)+.007*sin(35.*s+1.);
    let u = mix(entry_lane+(1.-abs(entry_lane))*seam,lane,smoothstep(.04,.56,s));
    let swing = array<f32,5>(.064,.017,.052,.081,.046)[g.style]*sin(6.3*t+phase)*sin(HM_PI*t);
    // The fair forelock crosses the part in a lifted wave. Keep the
    // temporal anchors fixed as the longer centre locks sweep across.
    let forelock = 1.-smoothstep(.04,.82,abs(lane+.16));
    let quiff = select(0.,forelock*sin(HM_PI*saturate(s/.62)),g.style==0u);
    let silvan = select(0.,.14*forelock*sin(HM_PI*saturate(s/.55)),g.style==2u);
    let phi = (u+swing*smoothstep(0.,.16,s)*(1.-.90*rear)+.24*quiff+silvan)*1.57;
    var d = hm_skull_arc(s,phi);
    let temple = smoothstep(.44,.96,abs(u));
    if s<.29 {
        // Evaluate the hairline once at the root longitude. Following
        // its steep temporal slope as the guide advances creates hooks.
        let seam0 = part+.007*sin(1.);
        let entry = hm_skull_arc(0.,(entry_lane+(1.-abs(entry_lane))*seam0)*1.57);
        let az = atan2(entry.x,entry.z);
        let y = hm_hairline(az,g.style)+.035*(g.noise.z-.5);
        let r = sqrt(1.-y*y);
        let fit = vec3f(r*sin(az),y,r*cos(az));
        d+=(fit-entry)*(1.-smoothstep(0.,.29,s));
    }
    // Skim above the ear, leaving the swept-back point visible in profile.
    d.y += temple*select(.055,-.104,coil)*smoothstep(.035,.17,s)*(1.-smoothstep(.26,.50,s));
    let gather = select(0.,smoothstep(.53,.89,s),gathered);
    let pin = vec3f(.14*lane,select(-.16,.11,g.style==3u)+.065*cos(3.*lane),-1);
    d = normalize(mix(d,pin,gather));
    // About 9–12 radians of turn over 36 intervals. The parent swells
    // and bends with the orbit, without twisting a flat ribbon into hooks.
    let curl = g.phase+t*(8.6+3.4*g.noise.y)+.29*sin(6.*t+phase);
    if coil {
        // The cluster winds around a shared curved axis. Its transported
        // elliptical section rotates above a staggered lower course.
        let theta = .58+3.09*s;
        let lateral = hm_unit(cross(d,vec3f(0,cos(theta),-sin(theta))),vec3f(1,0,0));
        // Zero lateral velocity at both ends keeps the orbit from
        // reversing a short section as it leaves the temporal hollow.
        let orbit = sin(HM_PI*t);
        d=normalize(d+(.016+.012*g.noise.x)*lateral*cos(curl)*orbit*orbit*(1.-.85*rear)*(1.-.52*temple));
    }
    var broad = array<f32,5>(10.2,6.1+1.3*g.noise.z,11.3+2.5*forelock,12.8,4.8+3.7*g.noise.z)[g.style];
    if g.style==4u && (row==0. || temple>.45) && g.noise.x<.46 {
        broad*=.60+.15*g.noise.y;
    }
    if g.style==3u { broad*=1.+.14*temple; }
    let height = array<f32,5>(5.3,5.1,4.9,6.1,3.25)[g.style];
    let wave = .5+.5*sin(7.*t+phase);
    let loft = array<f32,5>(6.8,7.,3.9,6.3,3.1)[g.style];
    let bulge = select(0.,(1.6+1.7*g.noise.z)*sin(curl)*(1.-.66*temple),coil);
    let roll = select(0.,(1.-temple)*(2.1+1.8*g.noise.x)*sin(7.*lane+6.*s+.42*phase)*sin(HM_PI*t),g.style==4u);
    let rise = (1.-temple*.66)*(loft*(.42+.80*wave)+height*.63+bulge+5.5*quiff+roll);
    // Side coils compress into the fade. A looser bridge above the temple
    // keeps the vertex clusters from reading as a row of identical beads.
    let fade = select(1.,1.-.12*temple,coil);
    let taper = hm_envelope(g,t)*mix(1.,.42,gather)*fade;
    let radii = vec2f(broad,height*(.78+.33*g.noise.y))*taper;
    // Let the first course slide along the scalp before it rises. A
    // near-normal departure exposes the circular end of a lock in profile.
    let entry_time = select(.18+.15*g.noise.x,.18,coil);
    let emergence = select(.17+.22*rear,entry_time,row==0.);
    let standing = mix(rise,5.3-2.3*temple,.85*rear);
    var lift = mix(-1.6,standing,smoothstep(0.,emergence,t))*(1.-.43*smoothstep(.72,1.,t));
    if row==0. && t<emergence {
        // The convex supports bridge the temporal hollows and the cleft
        // above the orc's brow. Sink only the entry into the fitted skin.
        let depth = array<f32,5>(7.5,2.3,4.,6.2,6.)[g.style];
        let ear = select(0.,.55*smoothstep(.92,1.,abs(u)),g.style==0u || g.style==3u);
        let cleft = select(0.,4.5*(1.-smoothstep(.09,.26,abs(u))),g.style==3u);
        lift-=(depth*smoothstep(.71,.88,abs(u))*(1.-ear)+cleft)*(1.-smoothstep(0.,emergence,t));
    }
    let twist = select(.29*sin(5.8*t+phase)+.17*side*t,.42*curl,coil);
    // x encodes stand-off until the caller intersects the fitted skull.
    return HM_Point(vec3f(lift,0,0),d,radii,twist);
}

fn hm_nape(g: HM_Lock, t: f32) -> HM_Point {
    let u = hm_lane(g);
    let d = normalize(mix(vec3f(.86*u,-.5+.19*abs(u),-.91+.41*abs(u)),
        vec3f(.13*u,select(-.075,.15,g.style==3u),-1),t)+vec3f(.086*sin(g.phase+4.*t),0,0));
    let lift = 4.*sin(HM_PI*t)-3.6*(1.-smoothstep(0.,.23,t));
    return HM_Point(vec3f(lift,0,0),d,vec2f(9,4.1)*hm_envelope(g,t),.36*sin(4.*t+g.phase));
}

fn hm_bun(g: HM_Lock, t: f32) -> HM_Point {
    let layer = f32(g.index/g.lanes);
    let start = hm_lane(g)*HM_PI;
    let a = start+t*(3.2+1.9*g.noise.z);
    let radial = vec3f(cos(a),.86*sin(a),-.18*sin(a));
    // A compressed throat, two nested turns and a tucked free end.
    let turn = sin(2.*a+.67*start);
    let swell = smoothstep(.0,.30,t);
    let tuck = smoothstep(.64+.14*g.noise.x,1.,t);
    let radius = mix(10.,10.+14.*layer+2.4*turn+5.*g.noise.y,swell)*(1.-.48*tuck);
    let z = -64.-swell*(21.+6.*cos(a+start)+8.*(1.-layer))+11.*tuck;
    let p = vec3f(2.,295,z)+radial*radius+vec3f(3.*sin(a),0,0);
    return HM_Point(p,normalize(radial+vec3f(0,0,-.75)),vec2f(7.,3.8)*hm_envelope(g,t),.51*turn);
}

fn hm_tail(g: HM_Lock, t: f32) -> HM_Point {
    let a = HM_PI*hm_lane(g)+t*(4.7+3.5*g.noise.x);
    let r = 8.+t*(10.+10.*g.noise.z)+3.*sin(11.*t+g.phase);
    let n = vec3f(cos(a),0,sin(a));
    let p = vec3f(8.*sin(6.*t),325.-(151.+54.*g.noise.y)*t,
        -82.-16.*smoothstep(0.,.32,t)-32.*smoothstep(.58,1.,t))+n*r;
    return HM_Point(p,n,vec2f(8.7,5.4)*hm_envelope(g,t),1.6*sin(a)+t);
}

// Jaw targets are (azimuth, height). Use the nearest eligible bound
// follicle, preserving the lip, scar and canine exclusion tests.
fn hm_jaw_target(g: HM_Lock) -> vec2f {
    // Limit root jitter to 18% of the spacing. The full lane jitter
    // returns in the free curve after the overlapping course.
    let lane = hm_lane(g)-.68*(g.noise.y-.5)/f32(g.lanes);
    let row = f32(g.index/g.lanes);
    let side = smoothstep(.12,1.,abs(lane));
    switch g.style {
        case 3u: {
            return vec2f(1.23*lane+.068*(row-.5),205.+row*7.+side*14.+5.*g.noise.y);
        }
        // Single overlapping course under the chin. Cheeks carry just
        // the fitted, short beard and stubble families.
        default: { return vec2f(.43*lane,206.+5.*side+5.*g.noise.z); }
    }
}

// Tangential distance toward the chin is positive on either side of the
// face. Carry the same turn through short guards and the swept mass.
fn hm_beard_flow(yaw: f32, y: f32) -> f32 {
    let corner = smoothstep(.25,1.13,abs(yaw));
    let jaw = 1.-smoothstep(211.,256.,y);
    return corner*mix(.15,.76,jaw)+.13*sin(8.*yaw+.084*y);
}

fn hm_jaw(g: HM_Lock, t: f32) -> HM_Point {
    let lane = hm_lane(g);
    let chin = 1.-smoothstep(.19,.91,abs(lane));
    let n = hm_unit(vec3f(g.root.x,0,g.root.z-34.),vec3f(0,0,1));
    let u = vec3f(n.z,0,-n.x);
    let yaw = atan2(n.x,n.z);
    let flow = -sign(lane)*hm_beard_flow(yaw,g.root.y);
    let wave = sin(g.phase+t*7.);
    let open = smoothstep(.0,.34,t);
    var fall: f32;
    var lift: f32;
    var across: f32;
    var twist: f32;
    var r: vec2f;
    switch g.style {
        case 3u: {
            // Three adjacent roots in each of two courses converge on
            // each fork. The six axes have unequal drops and splay angles.
            let column = g.index%g.lanes;
            let fork = column/3u;
            let branch = f32(column%3u)-1.;
            let layer = f32(g.index/g.lanes);
            let reach = array<f32,6>(33.,49.,68.,62.,53.,37.)[fork];
            let splay = array<f32,6>(12.,4.,-8.,11.,-6.,-13.)[fork];
            let turn = f32(fork)*2.4+5.6*t+.35*layer;
            fall = t*(reach+10.*(g.noise.z-.5)-4.*layer);
            // Broad flattened roots lap across the jaw. Keep both
            // courses in contact until the six free ends diverge.
            let split = smoothstep(.45,.93,t);
            across = mix(flow*3.*t,splay-7.5*branch+2.7*sin(turn),split);
            across += branch*(2.+4.*g.noise.y)*smoothstep(.56,1.,t);
            lift = (5.4+6.2*chin+3.2*layer+2.6*cos(turn))*(.5+.5*split);
            twist = .16*sin(turn)+split*(1.45+.38*branch)*sign(lane);
            r = mix(vec2f(11.4,3.35),vec2f(8.5,4.6),smoothstep(.35,.72,t))*(.89+.12*chin+.12*g.noise.y);
        }
        default: {
            fall = t*(8.+6.*chin+5.*g.noise.y);
            across = fall*flow*.46+open*(.62*wave+.89*chin*sin(6.*lane));
            lift = 1.35+1.67*chin+.65*wave;
            twist = .13*wave+.27*t*sign(lane);
            r = vec2f(3.2,1.45)*(.74+.23*chin+.14*g.noise.x);
        }
    }
    let p = g.root+vec3f(0,-fall,0)+n*mix(-1.35,lift,open)+u*across;
    return HM_Point(p,n,r*hm_envelope(g,t),twist);
}
fn hm_path(g: HM_Lock, t: f32) -> HM_Point {
    switch g.kind {
        case HM_DRAPE: { return hm_drape(g,t); }
        case HM_TENDRIL: { return hm_tendril(g,t); }
        case HM_TEMPLE: { return hm_temple(g,t); }
        case HM_NAPE: { return hm_nape(g,t); }
        case HM_BUN: { return hm_bun(g,t); }
        case HM_TAIL: { return hm_tail(g,t); }
        case HM_JAW: { return hm_jaw(g,t); }
        default: { return hm_crown(g,t); }
    }
}

// Parallel transport by the shortest rotation carrying a to b. Apply
// authored twist to a copy, never feed it back into the next frame.
fn hm_transport(u: vec3f, a: vec3f, b: vec3f) -> vec3f {
    let v = u-(a+b)*(dot(u,b)/max(1e-5,1.+dot(a,b)));
    return hm_unit(v-b*dot(b,v),u);
}
struct HM_Section { p: vec3f, u: vec3f, v: vec3f, ab: vec2f }
fn hm_child(g: HM_Lock, m: HM_Section, outward: vec3f, t: f32, end: f32) -> HM_Section {
    let taper = 1.-smoothstep(end-.19,end,t);
    let start = smoothstep(0.,.16,t);
    if g.kind==HM_COIL {
        // A lower, staggered cluster fills the trough between two turns.
        // Use the scalp frame here: rotating the offset with the parent
        // opens the same long skin channel on every half-turn.
        let axis = cross(m.u,m.v);
        let u = hm_unit(cross(outward,axis),m.u);
        let v = cross(axis,u);
        let roll = sin(g.phase+9.*t);
        let p = m.p+start*(u*m.ab.x*(1.15+.13*roll)-v*(m.ab.y*.43));
        return HM_Section(p,u,v,m.ab*vec2f(1.07,.65+.12*roll)*taper);
    }
    // Integrated ribs, separate locks, then thin early escapes. Child
    // centre lines diverge before their own tapered end, never at the root.
    let pick = fract(5.1*g.noise.x+7.3*g.noise.z);
    let tight = pick<.55;
    let escape = pick>=.85;
    let side = select(-1.,1.,g.noise.z>.5);
    let release = select(select(.30,.50,tight),.14,escape)+.10*g.noise.y;
    let split = smoothstep(select(release,.45,g.kind==HM_JAW),.92,t/end);
    let a = g.phase+(2.7+2.*g.noise.z)*t;
    let angle = .28*sin(a)+side*select(.70,.24,tight)*split;
    let span = .37+select(.62,.14,tight)*split;
    let shift = m.ab.x*side*span*m.u + m.ab.y*(.48+.30*cos(a))*m.v;
    let wide = (g.kind==HM_JAW && g.style==3u) || g.kind==HM_DRAPE;
    let free = select(select(2.8,6.2,wide),.5,tight);
    let p = m.p+shift*start+side*free*split*m.u;
    let scale = select(.36+.18*g.noise.y,.14+.09*g.noise.y,escape)*taper;
    return HM_Section(p,cos(angle)*m.u+sin(angle)*m.v,cos(angle)*m.v-sin(angle)*m.u,
        m.ab*vec2f(scale,scale*1.18));
}

// Periodic value noise in the material coordinate around a section. Force
// both sides of the last triangle to meet, even after a full turn of twist.
fn hm_flute(x: f32, repeats: u32, seed: u32) -> f32 {
    let p = fract(x)*f32(repeats);
    let i = (vec2u(u32(p))+vec2u(0,1))%vec2u(repeats);
    var h = (i+vec2u(seed))*vec2u(0x9e3779b9u);
    h=(h^(h>>vec2u(16u)))*vec2u(0x85ebca6bu);
    let v = vec2f(h>>vec2u(9u))*(2./8388608.)-1.;
    return mix(v.x,v.y,smoothstep(0.,1.,fract(p)));
}

struct HM_Fibers {
    normal: vec3f, tangent: vec3f, tone: f32, groove: f32, glint: f32, fringe: f32, variance: f32,
}
fn hm_fibers(n: vec3f, t: vec3f, coord: vec2f, seed: u32, mm: f32, circumference: f32, coil: bool) -> HM_Fibers {
    let s = coord.y;
    let turn = 6.2831853*coord.x;
    // The two flow displacements have a bounded slope around the seam.
    // Adjacent bands can converge, but never fold back on themselves.
    let wave = sin(turn*3.+8.*s)+.45*sin(turn*7.-16.*s);
    let x = coord.x+.008*wave+select(.006,.048,coil)*sin(12.*s+turn);
    let pitch = mm/max(1.,circumference);
    // At 48 mm circumference the two fine bands are 0.66 and
    // 0.27 mm apart. Transfer lost slope variance to the lobes once.
    let keep = 1.-smoothstep(vec4f(.48),vec4f(1.24),pitch*vec4f(11,29,73,179));
    let groove = hm_flute(x,11u,seed)*keep.x;
    let flock = hm_flute(x+.003*sin(24.*s+turn),29u,seed+1u)*keep.y;
    let streak = hm_flute(x,73u,seed+2u)*keep.z;
    let hair = hm_flute(x-.002*wave,179u,seed+3u)*keep.w;
    let variance = dot(1.-keep*keep,vec4f(.0007,.0006,.0005,.0004));
    let ridges = .42*flock+.74*streak+.56*hair;
    let cross_t = hm_unit(cross(n,t),vec3f(1,0,0));
    // Correlate the pitch with each tuft over several rings. Varying
    // only the surface normal leaves a continuous white hoop at T.H=0.
    let drift = sin(7.4*s+turn*2.+5.*groove);
    let tilt = .11*groove+.14*ridges;
    let ripple = select(.021,.115,coil)*sin(15.*s+turn*2.);
    let bend = .081*flock+.052*streak+.031*hair+.073*drift*keep.x;
    let axis = normalize(t+cross_t*(.066*ridges+ripple)+n*bend);
    let normal = normalize(n+tilt*cross_t-bend*axis);
    let trench = 1.-smoothstep(-.89,-.08,groove+.24*flock);
    let cavity = 1.-select(.43,.31,coil)*trench;
    let tone = clamp(1.+.19*groove+.53*ridges,.32,1.78);
    // Long glints break at different distances on adjacent bundles.
    // Modulation is periodic around the section and fixed to the groom.
    let breakup = hm_flute(1.31*s+.031*wave+.051*flock,5u,seed+4u);
    let flash = clamp(.78+.78*ridges+.21*flock,.07,1.72)*(.80+.42*breakup);
    // The fringe remains phase-locked to the lit flutes. The broad
    // component survives where the sub-mm streaks have filtered out.
    let fringe = clamp(.34*groove+.55*flock+.49*streak+.31*hair,-1.,1.);
    return HM_Fibers(normal,axis,tone,cavity,flash,fringe,variance);
}

// Shift the cuticle reflection and the broader pigmented internal return
// in opposite directions along the local tangent (Kajiya–Kay R / TRT).
fn hm_bands(h: HM_Fibers, v: vec3f, l: vec3f, tint: vec3f, rough: f32, silver: bool) -> vec3f {
    let half_dir = hm_unit(l+v,l);
    let d = dot(h.tangent,half_dir);
    // Project cuticle tilt into the half-vector plane. A constant shift
    // across the whole circumference produces a painted hoop on a tube.
    let nh = dot(h.normal,half_dir);
    let offset = vec2f(d)+vec2f(.080,-.168)*nh;
    let rates = vec2f(select(165.,92.,silver),42.)/rough;
    let spread = 1.+2.*rates*h.variance;
    let lobes = exp(-offset*offset*rates/spread)*inverseSqrt(spread);
    let exposure = smoothstep(-.36,.74,dot(h.normal,l));
    let sheen = .11+.89*saturate(nh);
    let reflection = vec3f(1.,.965,.91)*(.085*lobes.x*h.glint*select(1.,.65,silver));
    let internal = sqrt(max(tint,vec3f(0)))*(.165*lobes.y*mix(.58,1.,h.glint));
    return exposure*(tint*.71+(reflection+internal)*sheen);
}

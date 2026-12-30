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
            g.lanes=28u;
            if id>=114u { g.kind=HM_BUN; g.index=id-114u; g.lanes=15u; }
            else if id>=102u { g.kind=HM_NAPE; g.index=id-102u; g.lanes=12u; }
            else if id>=84u { g.kind=HM_TEMPLE; g.index=id-84u; g.lanes=9u; }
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
    // Distinct envelopes per hair family: rounded coil clusters, gradual jaw
    // emergence, feathered Elder temple wisps, broad continuous drape waves,
    // and wide overlapping crown roots with asymmetric late separation.
    let ripple = .92+.08*sin(g.phase+12.*t);
    let close = 1.-smoothstep(.90,1.,t);
    if g.kind==HM_COIL {
        let tip = (1.-.62*smoothstep(.50+.24*g.noise.y,.94,t))*close;
        return (.26+.74*smoothstep(0.,.22,t))*tip*ripple;
    }
    if g.kind==HM_JAW {
        let tip = (1.-.72*smoothstep(.54+.18*g.noise.y,.95,t))*close;
        return (.14+.86*smoothstep(0.,.26,t))*tip*ripple;
    }
    if g.kind==HM_TEMPLE && g.style==4u {
        let tip = (1.-.58*smoothstep(.44+.20*g.noise.y,.96,t))*close;
        return (.28+.72*smoothstep(0.,.22,t))*tip*ripple;
    }
    if g.kind==HM_DRAPE {
        let tip = (1.-.56*smoothstep(.64+.16*g.noise.y,.97,t))*close;
        return (.32+.68*smoothstep(0.,.16,t))*tip*ripple;
    }
    let tip = (1.-.64*smoothstep(.58+.16*g.noise.y,.96,t))*close;
    return (.32+.68*smoothstep(0.,.15,t))*tip*ripple;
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
    let end = 92.+24.*layer+46.*g.noise.x+16.*cos(7.*u)+12.*sin(13.*u+g.phase);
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
    let break_up = select(.033,.035,g.style==4u)*wave;
    let y = mix(y0,crest+.34*u+break_up,smoothstep(0.,.255,t))
          - (.39+.18*g.noise.y)*smoothstep(.44+.11*u,1.,t);
    let d = normalize(vec3f(side*sin(az),y,cos(az)));
    // The convex support bridges up to 7 mm of temporal hollow.
    let lift = mix(-8.5,1.+1.9*u+1.15*wave,smoothstep(0.,.23,t));
    var width = 4.2+18./f32(g.lanes)+.85*wave;
    if g.style==3u { width*=1.27; }
    if g.style==4u { width*=.72+.30*g.noise.z; }
    return HM_Point(vec3f(lift,0,0),d,vec2f(width,1.65+.91*u)*hm_envelope(g,t),
                    .23*wave+.16*side*t);
}

fn hm_tendril(g: HM_Lock, t: f32) -> HM_Point {
    let side = select(-1.,1.,g.index>=g.lanes);
    let i = f32(g.index%g.lanes);
    let short_side = side>0.;
    let a = g.phase*.44+side*.83+t*(select(4.8,6.6,short_side)+2.6*g.noise.y);
    // The first third is carried by the crown and the release arc.
    let y = mix(321.+12.*i,138.+32.*i+42.*g.noise.z+14.*side,saturate(1.5*t-.5));
    let roll = 1.-smoothstep(112.,207.,y);
    // Keep tendrils as delicate face-framing wisps (sub-mm radius) with varied
    // termination and broad natural waves instead of stiff 2 mm copper ropes.
    let temple = smoothstep(224.,258.,y);
    let x = 64.5+1.10*i-3.5*temple+select(3.6,2.4,short_side)*sin(a)+8.*roll;
    let z = 54.+14.*temple-3.0*i+4.8*cos(a)+12.*roll;
    let width = mix(select(.82,.64,short_side),.24,i*.5)*(.78+.22*sin(4.5*t+g.phase));
    return HM_Point(vec3f(side*x,y,z),normalize(vec3f(side,.06,.55)),
        width*vec2f(1,.36)*hm_envelope(g,t),.76*sin(a*.56)+.42*t);
}

// Signed longitude on the scaled skull. Use the same boundary for the
// first row of locks and the hairline root distribution.
// The widow's peak is shallow on the cropped style, deeper on the elf.
fn hm_hairline(az: f32, style: u32) -> f32 {
    let a = abs(az);
    let mid = array<f32,5>(.51,.53,.45,.52,.55)[style];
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
    // Keep central coil spacing completely packed so s1 has zero midline opening.
    let lane = hm_lane(g)-select(0.,.52*(g.noise.y-.5)/f32(g.lanes),row==0.);
    let entry_lane = lane+select(.16,0.,coil)*sin(HM_PI*lane);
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
    // Restrict opaque HM_COIL guides to the convex deep crown cap away from
    // the concave temporal hollows so pinched pads never poke out as detached
    // black temple islands; DG_FADE + DG_SCALP coils own the temple fade.
    let coil_span = select(1.,mix(.56,.70,smoothstep(.42,.85,s)),coil);
    let coil_edge = select(0.,smoothstep(.68,1.,abs(lane)),coil);
    let part = array<f32,5>(-.19,0.,-.047,0.,-.06)[g.style];
    let seam = part+.011*sin(18.*s)+.007*sin(35.*s+1.);
    let lane_u = lane*coil_span;
    let entry_u = entry_lane*select(1.,.56,coil);
    let u = mix(entry_u+(1.-abs(entry_u))*seam,lane_u,smoothstep(.04,.56,s));
    let swing = array<f32,5>(.064,.012,.052,.081,.046)[g.style]*sin(6.3*t+phase)*sin(HM_PI*t);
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
        let entry = hm_skull_arc(0.,(entry_u+(1.-abs(entry_u))*seam0)*1.57);
        let az = atan2(entry.x,entry.z);
        let stagger = select(.035,.046,g.style==0u);
        let y = hm_hairline(az,g.style)+stagger*(g.noise.z-.5);
        let r = sqrt(1.-y*y);
        let fit = vec3f(r*sin(az),y,r*cos(az));
        d+=(fit-entry)*(1.-smoothstep(0.,.29,s));
    }
    // Skim above the ear; keep HM_COIL strictly elevated on the deep crown.
    d.y += temple*select(.055,.028,coil)*smoothstep(.035,.17,s)*(1.-smoothstep(.26,.50,s));
    let gather = select(0.,smoothstep(.53,.89,s),gathered);
    let pin = vec3f(.14*lane,select(-.16,.11,g.style==3u)+.065*cos(3.*lane),-1);
    d = normalize(mix(d,pin,gather));
    // Plush continuous 4C Afro crown core for s1: packed on the deep convex
    // crown while tapering smoothly at the parietal crest into 3D fade coils.
    let coil_front = select(0.,1.,coil && row==0.);
    let coil_cluster = select(1.,.90+.18*sin(f32(g.index/3u)*2.3+row*1.7+.5*g.noise.z),coil);
    let curl = g.phase+t*(8.6+3.4*g.noise.y)+.29*sin(6.*t+phase);
    if coil {
        let theta = .58+3.09*s;
        let lateral = hm_unit(cross(d,vec3f(0,cos(theta),-sin(theta))),vec3f(1,0,0));
        let orbit = sin(HM_PI*t);
        let front_soft = mix(1.,.55,coil_front);
        d=normalize(d+(.005+.003*g.noise.x)*front_soft*lateral*cos(curl)*orbit*orbit*(1.-.85*rear)*(1.-.60*coil_edge));
    }
    let elder_part = select(0.,(1.-smoothstep(.02,.15,abs(entry_lane-part)))*(1.-smoothstep(.36,.68,s))*(.48+.52*sin(19.*s+g.phase)),g.style==4u);
    var broad = array<f32,5>(10.2,8.4+1.4*g.noise.z,13.6+2.6*forelock,12.8,8.0+2.0*g.noise.z)[g.style];
    if coil {
        broad*=coil_cluster*(1.-.22*coil_edge);
    }
    if g.style==0u && row==0. { broad*=.76+.34*g.noise.y; }
    if g.style==3u { broad*=1.+.14*temple; }
    if g.style==4u { broad*=1.-.42*elder_part; }
    let height_base = array<f32,5>(5.3,mix(5.2,3.8,coil_front)*(1.-.42*coil_edge),5.4,6.1,3.2*(1.-.38*elder_part))[g.style];
    let height = height_base*coil_cluster;
    let wave = .5+.5*sin(7.*t+phase);
    let loft = array<f32,5>(6.8,mix(6.4,4.6,coil_front)*(1.-.48*coil_edge),6.4,6.3,3.4*(1.-.40*elder_part))[g.style]*coil_cluster;
    let bulge = select(0.,(1.1+1.0*g.noise.z)*mix(1.,.52,coil_front)*sin(curl)*(1.-.68*coil_edge),coil);
    let elder_lift = select(0.,3.2*smoothstep(-.12,.36,lane)*(1.-smoothstep(.58,.94,lane))*sin(HM_PI*saturate(s/.75)),g.style==4u);
    let roll = select(0.,(1.-temple)*(1.8+1.4*g.noise.x)*sin(7.*lane+6.*s+.42*phase)*sin(HM_PI*t),g.style==4u);
    let rise = (1.-temple*.66)*(loft*(.42+.80*wave)+height*.63+bulge+5.5*quiff+roll+elder_lift);
    // Crown-cap edge feathers smoothly onto the convex parietal ridge with zero
    // inward sink into the concave temple skin.
    let fade = select(1.,1.-.28*coil_edge,coil);
    let taper = hm_envelope(g,t)*mix(1.,.42,gather)*fade;
    let radii = vec2f(broad,height*(.78+.33*g.noise.y))*taper;
    // Stagger first-course emergence on Fair hairline & coils for irregular clusters.
    let entry_time = select(.16+.28*g.noise.x,.16+.14*g.noise.x,coil);
    let emergence = select(.17+.22*rear,entry_time,row==0.);
    let standing = mix(rise,5.0-2.0*temple,.85*rear);
    var lift = mix(-1.4,standing,smoothstep(0.,emergence,t))*(1.-.43*smoothstep(.72,1.,t));
    if coil { lift = mix(lift,min(lift,1.4),coil_edge); }
    if row==0. && t<emergence {
        // The convex supports bridge the temporal hollows and the cleft
        // above the orc's brow. Sink only the entry into the fitted skin.
        let depth = array<f32,5>(7.5,2.3,4.,6.2,6.)[g.style];
        let ear = select(0.,.55*smoothstep(.92,1.,abs(u)),g.style==0u || g.style==3u);
        let cleft = select(0.,4.5*(1.-smoothstep(.09,.26,abs(u))),g.style==3u);
        lift-=(depth*smoothstep(.71,.88,abs(u))*(1.-ear)+cleft)*(1.-smoothstep(0.,emergence,t));
    }
    let twist = select(.29*sin(5.8*t+phase)+.17*side*t,mix(.42,.26,coil_front)*curl,coil);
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
            return vec2f(1.23*lane+.068*(row-.5),199.+row*11.+side*15.+8.*g.noise.y);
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
    let open = smoothstep(.0,select(.34,.52,g.style==3u),t);
    var fall: f32;
    var lift: f32;
    var across: f32;
    var twist: f32;
    var r: vec2f;
    switch g.style {
        case 3u: {
            // Three adjacent roots in each of two courses converge on each of
            // six distinctly separated forks with organic feathered cheek emergence.
            let column = g.index%g.lanes;
            let fork = column/3u;
            let branch = f32(column%3u)-1.;
            let layer = f32(g.index/g.lanes);
            let reach = array<f32,6>(29.,47.,76.,59.,43.,31.)[fork];
            let splay = array<f32,6>(15.,6.,-13.,16.,-9.,-17.)[fork];
            let turn = f32(fork)*2.4+5.2*t+.35*layer;
            fall = t*(reach+10.*(g.noise.z-.5)-4.*layer);
            // Diverge earlier so at least 4-6 distinct forks separate cleanly
            // while carrying a coherent mid-fork bend before terminal splay.
            let split = smoothstep(.26,.78,t);
            let mid_bend = 3.2*sin(f32(fork)*2.1+3.6*t)*smoothstep(.15,.65,t);
            across = mix(flow*2.6*t,splay-7.2*branch+mid_bend+2.2*sin(turn),split);
            across += branch*(2.6+4.6*g.noise.y)*smoothstep(.60,1.,t);
            lift = (4.2+5.2*chin+2.6*layer+2.2*cos(turn))*(.38+.62*split);
            twist = .16*sin(turn)+split*(1.45+.38*branch)*sign(lane);
            r = mix(vec2f(5.4,2.0),vec2f(6.8,3.9),smoothstep(.22,.68,t))*(.88+.12*chin+.12*g.noise.y);
        }
        default: {
            fall = t*(5.+4.*chin+3.*g.noise.y);
            across = fall*flow*.46+open*(.45*wave+.65*chin*sin(6.*lane));
            lift = .45+.55*chin+.25*wave;
            twist = .13*wave+.27*t*sign(lane);
            r = vec2f(.95,.38)*(.74+.23*chin+.14*g.noise.x);
        }
    }
    let root_bury = select(-1.35,-2.4,g.style==3u);
    let p = g.root+vec3f(0,-fall,0)+n*mix(root_bury,lift,open)+u*across;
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
        // Uniformly bridge every inter-lane trough with a spongy staggered coil
        // puff (never alternating sign, which ripped open a midline scalp canyon).
        let axis = cross(m.u,m.v);
        let u = hm_unit(cross(outward,axis),m.u);
        let v = cross(axis,u);
        let roll = sin(g.phase+11.*t);
        let p = m.p+start*(u*m.ab.x*(.54+.10*roll)+v*(m.ab.y*(.24+.22*roll)));
        return HM_Section(p,u,v,m.ab*vec2f(.86,.68+.14*roll)*taper);
    }
    if g.style==4u && g.kind==HM_TEMPLE {
        // Airy tapered secondary temple wisps so Elder temples retain visible
        // scalp transitions instead of opaque silver tape sheets.
        let side = select(-1.,1.,g.noise.z>.5);
        let p = m.p+start*(side*m.ab.x*.62*m.u - m.ab.y*.26*m.v);
        let scale = (.46+.16*g.noise.y)*taper;
        return HM_Section(p,m.u,m.v,m.ab*vec2f(scale,scale*.62));
    }
    // Integrated ribs, separate locks, then thin early escapes. Child
    // centre lines diverge before their own tapered end, never at the root.
    let pick = fract(5.1*g.noise.x+7.3*g.noise.z);
    let drape = g.kind==HM_DRAPE;
    let tight = pick<select(.55,.42,drape);
    let escape = pick>=select(.85,.72,drape);
    let side = select(-1.,1.,g.noise.z>.5);
    let release = select(select(.30,.50,tight),.12,escape)+.12*g.noise.y;
    let split = smoothstep(select(release,.45,g.kind==HM_JAW),.92,t/end);
    let a = g.phase+(2.7+2.*g.noise.z)*t;
    let angle = .28*sin(a)+side*select(.70,.24,tight)*split;
    let span = .37+select(.62,.14,tight)*split;
    let shift = m.ab.x*side*span*m.u + m.ab.y*(.48+.30*cos(a))*m.v;
    let wide = (g.kind==HM_JAW && g.style==3u) || drape;
    let free = select(select(2.8,select(6.2,7.8,drape),wide),.5,tight);
    let p = m.p+shift*start+side*free*split*m.u;
    let scale = select(.34+.16*g.noise.y,select(.14,.10,drape)+.08*g.noise.y,escape)*taper;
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
    let ripple = select(.021,.24,coil)*sin(select(15.,27.,coil)*s+turn*select(2.,3.,coil));
    let bend = .081*flock+.052*streak+.031*hair+.073*drift*keep.x;
    let axis = normalize(t+cross_t*(.066*ridges+ripple)+n*bend);
    let normal = normalize(n+tilt*cross_t-bend*axis);
    let trench = 1.-smoothstep(-.89,-.08,groove+.24*flock);
    let cavity = 1.-select(.43,.24,coil)*trench;
    let tone = clamp(1.+.19*groove+.53*ridges,.32,1.78);
    // Long glints break at different distances on adjacent bundles.
    // On 4C coils triple micro-kink breakup so crown reads as plush matte wool.
    let breakup_f = select(1.31,3.80,coil);
    let breakup = hm_flute(breakup_f*s+select(.031,.065,coil)*wave+select(.051,.095,coil)*flock,
                           select(5u,9u,coil),seed+4u);
    let flash = clamp(.78+.78*ridges+.21*flock,.07,1.72)*(.80+.42*breakup);
    // The fringe remains phase-locked to the lit flutes. The broad
    // component survives where the sub-mm streaks have filtered out.
    let fringe = clamp(.34*groove+.55*flock+.49*streak+.31*hair,-1.,1.);
    return HM_Fibers(normal,axis,tone,cavity,flash,fringe,variance);
}

// Shift the cuticle reflection and the broader pigmented internal return
// in opposite directions along the local tangent, plus backlit TT transmission
// consistent with the fiber optical model (R / TRT / TT).
fn hm_bands(h: HM_Fibers, v: vec3f, l: vec3f, tint: vec3f, rough: f32, silver: bool, coil: bool) -> vec3f {
    let half_dir = hm_unit(l+v,l);
    let d = dot(h.tangent,half_dir);
    // Project cuticle tilt into the half-vector plane. A constant shift
    // across the whole circumference produces a painted hoop on a tube.
    let nh = dot(h.normal,half_dir);
    let sv = clamp(dot(h.tangent,v),-.999,.999);
    let sl = clamp(dot(h.tangent,l),-.999,.999);
    let cv = sqrt(max(1e-4,1.-sv*sv));
    let cl = sqrt(max(1e-4,1.-sl*sl));
    let q = saturate(.5+.5*(dot(v,l)-sv*sl)/max(.08,cv*cl));
    let offset = vec2f(d)+vec2f(.080,-.168)*nh;
    let rates = vec2f(select(select(165.,58.,coil),68.,silver),42.)/rough;
    let spread = 1.+2.*rates*h.variance;
    let lobes = exp(-offset*offset*rates/spread)*inverseSqrt(spread);
    let exposure = smoothstep(-.36,.74,dot(h.normal,l));
    let sheen = (.14+.86*saturate(nh))*(.21+.79*q);
    let refl_mul = select(select(1.,.24,coil),.45,silver);
    let int_mul = select(1.,.72,coil);
    let reflection = vec3f(1.,.965,.91)*(.085*lobes.x*h.glint*refl_mul);
    let internal = sqrt(max(tint,vec3f(0)))*(.165*lobes.y*mix(.58,1.,h.glint)*int_mul);
    // Pigmented backlit TT transmission lobe: peaks when rim light passes
    // behind the lock along the silhouette without synthetic additive fill.
    let w_tt = .20+.22*rough+sqrt(max(0.,h.variance));
    let h_tt = .5*(sv+sl)/w_tt;
    let tt_lobe = (.083+.42*exp2(-h_tt*h_tt))*(1.-q)*(1.-q);
    let tt_col = pow(max(tint,vec3f(1e-4)),vec3f(.45+.39*(1.-cl)));
    let grazing = .18+.82*(1.-abs(dot(h.normal,v)));
    let transmission = tt_col*tt_lobe*grazing*cl*select(.34,.20,coil);
    return exposure*(tint*.71+(reflection+internal)*sheen)+transmission;
}

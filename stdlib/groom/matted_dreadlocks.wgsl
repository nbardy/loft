// SPDX-License-Identifier: Apache-2.0
//@import "curve.wgsl"
//@import "../noise/value3.wgsl"
// GNM portrait frame, millimetres. Dispatch dread_bake once on load with
// DREAD_LOCKS * DREAD_SIDES invocations. Draw DREAD_COUNT opaque vertices
// for both lights and the camera, then DREAD_FRIZZ_COUNT ribbon vertices
// over camera depth. Only the rolled masses cast directional shadows.
const DREAD_CROWN = 40u;
const DREAD_LOCKS = DREAD_CROWN+2u*12u;
const DREAD_SIDES = 12u;
const DREAD_STEPS = 64u;
const DREAD_COAT = 48u*32u*6u;
const DREAD_COUNT = DREAD_COAT+DREAD_LOCKS*DREAD_SIDES*DREAD_STEPS*6u;
const DREAD_FRIZZ_PER_LOCK = 32u;
const DREAD_FRIZZ_STEPS = 18u;
const DREAD_FRIZZ_COUNT = DREAD_LOCKS*DREAD_FRIZZ_PER_LOCK*DREAD_FRIZZ_STEPS*6u;
const DREAD_ROWS = DREAD_LOCKS*(DREAD_STEPS+1u)*DREAD_SIDES*3u;
const DREAD_TAU = 6.283185307;
const_assert DREAD_ROWS == 149760u;
const_assert DREAD_FRIZZ_COUNT == 221184u;

@group(2) @binding(0) var<storage,read_write> DreadOut: array<vec4f>;
@group(1) @binding(4) var<storage,read> DreadMesh: array<vec4f>;

struct DreadVertex {
    p: vec3f,
    n: vec3f,
    tangent: vec3f,
    fiber: vec4f, // circular chart xy, distance along the lock, seed
}

// Catmull–Rom point and its derivative with respect to segment fraction.
fn dread_cubic(a: vec3f, b: vec3f, c: vec3f, d: vec3f, u: f32) -> mat2x3f {
    let x = .5*(c-a);
    let y = a-2.5*b+2.*c-.5*d;
    let z = .5*(d-a)+1.5*(b-c);
    return mat2x3f(b+u*(x+u*(y+u*z)),x+u*(2.*y+3.*u*z));
}

alias DreadPath = array<vec3f,7>;

fn dread_sample(path: DreadPath, t: f32) -> vec3f {
    let f = 6.*t;
    let j = min(5u,u32(f));
    let u = f-f32(j);
    let b = path[j];
    let c = path[j+1u];
    let a = select(path[max(1u,j)-1u],2.*b-c,j==0u);
    let d = select(path[min(6u,j+2u)],2.*c-b,j==5u);
    // A uniform cubic B-spline rounds the turn behind the ear. Forcing
    // a thick sweep through every control point folded its inside edge.
    // Extrapolate only at the two ends to retain the scalp and hem.
    return (a+4.*b+c)/6.+u*(.5*(c-a)+u*(.5*(a-2.*b+c)+u*(3.*b-3.*c+d-a)/6.));
}

// Sweep the widow's peak into a gathered crest. Below the occiput the
// curtain widens with gravity and settles behind the collar. Embed roots
// below the scalp so an irregular hairline emerges from the skin.
fn dread_back(arc: f32) -> DreadPath {
    let s = sin(1.42*arc);
    let c = cos(1.42*arc);
    let top = exp(-6.7*arc*arc);
    return DreadPath(
        vec3f(67.*s,303.+66.*c,16.+75.*c+35.*s*s),
        vec3f(94.*s-3.*top,302.+117.*c,46.*c+38.*s*s),
        vec3f(99.*s*(1.-.24*top)-4.,293.+125.*c+17.*top,-47.*c-4.*s*s),
        vec3f(102.*s,259.+100.*c,-116.*c-17.*s*s),
        vec3f(119.*s+3.,220.+48.*c,-120.*c+9.*s*s),
        vec3f(146.*s+8.,151.+17.*c,-122.*c+40.*s*s),
        vec3f(178.*s+5.,43.,-138.*c+64.*s*s));
}

// The outer layer turns forward as it clears the ear. Neighbouring locks
// share the same broad bend, but cross on their way down the shoulder.
fn dread_shoulder(id: u32, seed: u32) -> DreadPath {
    let side = select(-1.,1.,id>=12u);
    let u = (f32(id%12u)+.65*rnd(seed+7u))/12.;
    let front = smoothstep(.09,.93,u);
    let toss = 2.*rnd(seed+73u)-1.;
    let end = 136.+63.*(1.-front)+13.*toss-8.*side;
    let length_mm = 36.+76.*rnd(seed+83u)+19.*side;
    return DreadPath(
        vec3f(side*(53.+16.*u),357.-45.*u,84.-23.*u),
        vec3f(side*(82.+8.*u),349.-48.*u,45.+4.*u),
        vec3f(side*(91.+9.*front),309.-26.*u,2.+39.*u),
        vec3f(side*(112.+7.*toss),251.-8.*u,7.+54.*front),
        vec3f(side*(158.-36.*front+9.*toss),193.+16.*toss,42.+43.*front),
        vec3f(side*(end-4.-10.*toss),142.+12.*toss,83.+28.*front),
        vec3f(side*end,length_mm,92.+44.*front));
}

fn dread_guide(id: u32, seed: u32) -> DreadPath {
    if id>=DREAD_CROWN { return dread_shoulder(id-DREAD_CROWN,seed); }
    let arc = 2.*(f32(id)+.13+.74*rnd(seed))/f32(DREAD_CROWN)-1.;
    var path = dread_back(arc);
    let lift = rnd(seed+13u)-.5;
    let pull = rnd(seed+41u)-.5;
    // Tuck roots deeper into the scalp asymmetrically so crown locks melt
    // organically out of the ash-grey hairline instead of scalloped caterpillars.
    path[0] += vec3f(9.*pull,18.*lift-8.,14.*lift-18.);
    path[1] += vec3f(14.*pull,7.*lift-5.,9.*lift-3.);
    path[2] += vec3f(-11.*lift,12.*lift,9.*pull);
    path[3] += vec3f(15.*lift,12.*pull,-13.*lift);
    path[4] += vec3f(21.*pull,13.*lift,21.*lift);
    path[5] += vec3f(12.*lift,18.*pull,25.*pull);
    path[6] += vec3f(31.*pull,91.*lift,28.*lift);
    return path;
}

fn dread_center(path: DreadPath, t: f32, phase: f32) -> vec3f {
    let sway = vec3f(sin(16.*t+phase),sin(12.*t-1.3*phase),cos(21.*t+phase));
    let kink = vec3f(cos(39.*t-phase),sin(35.*t+phase),sin(47.*t-2.*phase));
    // Keep tight curvature off the short root spans. The longer free
    // lengths can take a larger lateral excursion over the shoulder.
    let wind = smoothstep(.16,.66,t)*(1.-.83*smoothstep(.72,.96,t));
    return dread_sample(path,t)+(1.3+3.9*wind)*sway+(.12+.9*wind)*kink;
}

// Parallel transport by the shortest rotation between adjacent tangents.
// A cross product against a fixed axis would flip the frame in a side bend.
fn dread_transport(a: vec3f, from_t: vec3f, to_t: vec3f) -> vec3f {
    let k = dot(a,to_t)/max(.0001,1.+dot(from_t,to_t));
    return safely(a-k*(from_t+to_t),a);
}

struct DreadSection {
    point_mm: vec3f,
    across: vec3f,
    radial: vec3f,
    along_mm: f32,
}

fn dread_section(center: vec3f, tangent: vec3f, axis: vec3f, t: f32,
                 side: u32, along: f32, seed: u32, phase: f32) -> DreadSection {
    let b = cross(tangent,axis);
    let twist = (4.8*rnd(seed+53u)-2.4)*t+.35*sin(13.*t+phase);
    let angle = DREAD_TAU*f32(side)/f32(DREAD_SIDES)+phase+twist;
    let flat = .48+.25*rnd(seed+59u)+.08*sin(21.*t+phase);
    let radial = axis*cos(angle)+flat*b*sin(angle);
    let cross_deriv = flat*b*cos(angle)-axis*sin(angle);
    let a3 = 3.*angle+10.*t+phase;
    let a5 = 5.*angle-17.*t;
    let tip_calm = 1.-.72*smoothstep(.48,.92,t);
    let scallop = 1.+.135*sin(a3)+.032*tip_calm*cos(a5);
    let slope = .405*cos(a3)-.160*tip_calm*sin(a5);
    let lump = 1.+.155*sin(31.*t+phase)+.078*cos(57.*t-3.*phase);
    // 18 coarse guides clear the finer, compressed mat with this seed.
    let rank = rnd(seed+67u);
    let radius0 = select(3.2+4.8*rnd(seed+71u),8.+5.5*rnd(seed+97u),rank>.765);
    let radius = clamp(radius0*lump,2.5,14.);
    let root = .05+.95*smoothstep(.04,.28+.12*rnd(seed+79u),t);
    // Taper early and smoothly to a hidden recessed point tucked completely
    // inside 12 soft curved frayed hair wisps (zero origami splinter cones).
    let tip_start = .54+.16*rnd(seed+89u);
    let taper_lin = 1.-smoothstep(tip_start,1.,t);
    let taper = .02+.98*taper_lin*sqrt(max(0.,taper_lin));
    let r = radius*root*taper;
    return DreadSection(center+radial*(scallop*r),
        cross_deriv*scallop+radial*slope,radial,along);
}

fn dread_index(id: u32, row: u32, side: u32) -> u32 {
    return 3u*((id*(DREAD_STEPS+1u)+row)*DREAD_SIDES+side);
}

// One invocation per meridian. Carry the last two displaced sections
// forward to differentiate the entire sweep, including twist and taper.
// Adjacent triangles, both shadow maps and the frizz reuse these points.
@compute @workgroup_size(64)
fn dread_bake(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x/DREAD_SIDES;
    if id>=DREAD_LOCKS { return; }
    let side = gid.x%DREAD_SIDES;
    let seed = 713u+id*113u;
    let path = dread_guide(id,seed);
    let phase = DREAD_TAU*rnd(seed+47u);
    let dt = 1./f32(DREAD_STEPS);
    var p = dread_center(path,0.,phase);
    var after = dread_center(path,dt,phase);
    var tangent = safely(after-p,vec3f(0,-1,0));
    var axis = safely(cross(tangent,vec3f(0,0,1)),vec3f(1,0,0));
    var along = 0.;
    var cur = dread_section(p,tangent,axis,0.,side,along,seed,phase);
    var prev = cur;
    for (var j=0u; j<=DREAD_STEPS; j++) {
        var next = cur;
        if j<DREAD_STEPS {
            let before = p;
            p = after;
            after = dread_center(path,min(1.,f32(j+2u)*dt),phase);
            let t = safely(after-before,tangent);
            axis = dread_transport(axis,tangent,t);
            tangent = t;
            along += distance(p,before);
            next = dread_section(p,tangent,axis,f32(j+1u)*dt,side,along,seed,phase);
        }
        let flow = safely(next.point_mm-prev.point_mm,tangent);
        let n = safely(cross(cur.across,flow),cur.radial);
        let out = dread_index(id,j,side);
        let theta = DREAD_TAU*f32(side)/f32(DREAD_SIDES);
        DreadOut[out] = vec4f(cur.point_mm,cos(theta));
        DreadOut[out+1u] = vec4f(n*select(-1.,1.,dot(n,cur.radial)>0.),sin(theta));
        DreadOut[out+2u] = vec4f(flow,cur.along_mm);
        prev = cur;
        cur = next;
    }
}

// A recessed continuous mat blocks pinholes between the individual roots.
// Its negative seed selects the dark, optically dense interior response.
fn dread_undercoat(uv: vec2f) -> DreadVertex {
    let arc = 2.*uv.x-1.;
    let t = uv.y;
    let path = dread_back(arc);
    let p = dread_sample(path,t);
    let flow = safely(dread_sample(path,min(1.,t+.002))-dread_sample(path,max(0.,t-.002)),vec3f(0,-1,0));
    let side = dread_sample(dread_back(arc+.002),t)-dread_sample(dread_back(arc-.002),t);
    let n = safely(cross(side,flow),vec3f(0,1,0));
    return DreadVertex(p-4.2*n,n,flow,vec4f(arc,t,0,-1));
}

fn dread_vertex(i: u32) -> DreadVertex {
    let corner = array<vec2u,6>(vec2u(0),vec2u(1,0),vec2u(1),vec2u(1),vec2u(0,1),vec2u(0))[i%6u];
    if i<DREAD_COAT {
        let cell = i/6u;
        return dread_undercoat(vec2f(vec2u(cell%48u,cell/48u)+corner)/vec2f(48,32));
    }
    let cell = (i-DREAD_COAT)/6u;
    let id = cell/(DREAD_STEPS*DREAD_SIDES);
    let row = (cell/DREAD_SIDES)%DREAD_STEPS+corner.y;
    // Wrap the actual index, including chart xy. Adjacent sectors use
    // exactly the same bits on both sides of the longitudinal seam.
    let base = dread_index(id,row,(cell+corner.x)%DREAD_SIDES);
    let a = DreadMesh[base];
    let b = DreadMesh[base+1u];
    let c = DreadMesh[base+2u];
    return DreadVertex(a.xyz,b.xyz,c.xyz,vec4f(a.w,b.w,c.w,f32(id)));
}

struct DreadFinish {
    color: vec3f,
    tangent: vec3f,
    grease: f32,
    visibility: f32,
}

fn dread_finish(fiber: vec4f, n: vec3f, flow: vec3f, fp: f32) -> DreadFinish {
    if fiber.w<0. { return DreadFinish(vec3f(.022,.017,.014),flow,0.,.36); }
    let seed = u32(round(fiber.w))+739u;
    let phase = DREAD_TAU*rnd(seed);
    let arc = normalize(fiber.xy);
    let perp = vec2f(-arc.y,arc.x);
    let z = fiber.z;
    let shift = 1.26*sin(.084*z+phase)+.42*sin(.211*z-phase);
    let q = vec3f(9.*arc+shift*perp,z)+vec3f(14.*phase,23.*phase,17.*phase);
    // Dark greasy charcoal-umber horsehair dusted with restrained warm ash
    // tips & crisp longitudinal micro-strand tangent breakup (never blonde!).
    let cake = grain3(q*vec3f(.17,.17,.021));
    let bundle = grain3(q*vec3f(.74,.74,.064));
    let keep = 1.-smoothstep(.13,.62,fp);
    let keep_fine = 1.-smoothstep(.08,.34,fp);
    let streak = mix(.5,grain3(q*vec3f(3.35,3.35,.22)),keep);
    let strand = mix(.5,grain3(q*vec3f(8.2,8.2,.36)),keep_fine);
    let tip_bleach = smoothstep(130.,300.,z);
    let dirt = saturate(smoothstep(.44,.80,cake+.26*(bundle-.5)+.12*rnd(seed+11u))+.18*tip_bleach);
    let grease = (1.-.78*dirt)*smoothstep(.28,.70,bundle+.52*(streak-.5)+.20*(rnd(seed+17u)-.5));
    let base = mix(vec3f(.017,.014,.012),vec3f(.088,.074,.062),dirt);
    let contact = (.46+.54*smoothstep(.08,.68,bundle))*(.62+.38*smoothstep(0.,61.,z));
    let fiber_hi = .46+.82*streak+.52*(strand-.5);
    let bend = (.78*(bundle-.5)+.96*(streak-.5)+.54*(strand-.5))*cross(n,flow);
    let tangent = safely(flow+bend+n*(.30*(cake-.5)+.30*(streak-.5)+.20*(strand-.5)),flow);
    return DreadFinish(base*fiber_hi,tangent,grease,contact);
}

fn dread_light(f: DreadFinish, n: vec3f, v: vec3f, l: vec3f) -> vec3f {
    let h = safely(v+l,n);
    let along = dot(f.tangent,h);
    let broad = .030*exp(-20.*along*along);
    let film = .042*exp(-92.*(along+.083)*(along+.083));
    let sheen = (.20+.80*saturate(dot(n,h)))*(broad*(.26+.74*f.grease)+film*f.grease);
    let diffuse = f.color*(.14+.86*saturate(dot(n,l)));
    // Soft dusty golden-ash backlit glow along grazing lock edges.
    let back = smoothstep(.10,.86,-dot(v,l));
    let grazing = 1.-saturate(dot(n,v));
    let rim_edge = grazing*grazing*grazing;
    let transmit = vec3f(.145,.105,.068)*back*rim_edge*(.45+.55*(1.-.40*f.grease));
    return f.visibility*(diffuse+vec3f(.92,.85,.74)*sheen)+transmit*(.45+.55*f.visibility);
}

// 32 wild coarse horsehair wisps per lock (2048 total, same vertex count as C2):
// - 0..11: soft curved frayed tip wisps completely veiling lock endings
// - 12..21: low-lying dusty-ash crown/temple baby-hair curtains breaking hairline
// - 22..31: mid-shaft wild backlit mane halo flyaways
struct DreadTuft {
    p: vec3f,
    t: vec3f,
    radius: f32,
    edge: f32,
}

fn dread_tuft(i: u32) -> DreadTuft {
    let corner = i%6u;
    let end = select(0u,1u,corner==2u || corner>=4u);
    let edge = select(-1.,1.,corner==1u || corner==3u || corner==4u);
    let tuft = i/(6u*DREAD_FRIZZ_STEPS);
    let id = tuft/DREAD_FRIZZ_PER_LOCK;
    let local = tuft%DREAD_FRIZZ_PER_LOCK;
    let seed = 10093u+tuft*59u;
    let u = f32((i/6u)%DREAD_FRIZZ_STEPS+end)/f32(DREAD_FRIZZ_STEPS);
    let side = hash_u(seed)%DREAD_SIDES;
    let is_tip = local<12u;
    let is_crown = local>=12u && local<22u;

    var span = 12.+18.*rnd(seed+19u);
    var start = 2.+(59.-span)*rnd(seed+13u);
    if is_tip {
        start = 40.+14.*rnd(seed+13u);
        span = 22.+16.*rnd(seed+19u);
    } else if is_crown {
        start = .5+5.5*rnd(seed+13u);
        span = 11.+13.*rnd(seed+19u);
    }
    let station_raw = start+span*u;
    let station = min(station_raw,61.999);
    let over = max(0.,station_raw-61.999);
    let j = u32(station);
    let base = dread_index(id,j,side);
    let stride = 3u*DREAD_SIDES;
    let a = dread_index(id,max(j,1u)-1u,side);
    let f = fract(station);
    let path = dread_cubic(DreadMesh[a].xyz,DreadMesh[base].xyz,DreadMesh[base+stride].xyz,
                           DreadMesh[base+2u*stride].xyz,f);
    let n = safely(mix(DreadMesh[base+1u].xyz,DreadMesh[base+stride+1u].xyz,f),vec3f(0,1,0));
    let dir0 = safely(path[1],vec3f(0,-1,0));
    let across = cross(n,dir0);
    let phase = DREAD_TAU*rnd(seed+23u);

    // Smooth low-frequency sinusoidal curves (no kinks across 18 steps, no stiff broom needles).
    let bow = select(sin(3.14159265*u),smoothstep(0.,.22,u)*(.38+.62*u),is_tip);
    let dbow = select(3.14159265*cos(3.14159265*u),select(.62,1.9,u<.22),is_tip);
    let curl_base = select(select(3.8+9.2*rnd(seed+31u),1.0+3.2*rnd(seed+31u),is_crown),
                           2.2+6.4*rnd(seed+31u),is_tip);
    let splay = (rnd(seed+29u)-.5)*2.;
    let lateral = select(select(5.2*splay,4.8*splay,is_crown),7.2*splay,is_tip);
    let w_amp = select(select(2.6,1.8,is_crown),2.9,is_tip);
    let delta = n*(curl_base+w_amp*sin(5.2*u+phase))
              + across*(lateral+w_amp*1.15*cos(4.6*u-phase));
    let speed = n*(w_amp*5.2*cos(5.2*u+phase))-across*(w_amp*1.15*4.6*sin(4.6*u-phase));
    let p_base = path[0]+over*path[1]+vec3f(0.,-.16*over*over,0.);
    let dp_base = span*(path[1]+vec3f(0.,-.32*over,0.));
    let t = dp_base+bow*speed+dbow*delta;
    let width = select(
        select(.036+.056*rnd(seed+37u),.048+.062*rnd(seed+37u),is_crown),
        .082+.086*rnd(seed+41u),
        is_tip || local%5u==2u
    );
    let tip_env = smoothstep(0.,.14,u)*(1.-.86*smoothstep(.34,1.,u));
    let crown_env = smoothstep(0.,.16,u)*(1.-.78*smoothstep(.32,1.,u));
    let radius = width*select(select(.26+.74*bow,crown_env,is_crown),tip_env,is_tip);
    return DreadTuft(p_base-.38*n+bow*delta,safely(t,vec3f(0,-1,0)),radius,edge);
}

fn dread_scatter(t: vec3f, v: vec3f, l: vec3f) -> vec3f {
    let along = dot(t,safely(l+v,l));
    let back = smoothstep(.04,.84,-dot(v,l));
    let shine = exp(-24.*along*along);
    // Warm dusty golden-ash backlit mane halo, clamped to prevent neon laser strands.
    let s = vec3f(.032,.026,.021)+vec3f(.74,.64,.50)*(.065*shine+back*(.38+.54*shine));
    return min(s,vec3f(.95));
}

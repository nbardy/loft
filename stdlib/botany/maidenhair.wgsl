// Two-sided triangular foliage. Metres, +Y up, outward unit normal. Use
// size .38–.9 m for the spread of a clump on a wall, t in seconds.
// Kind 10 uses maidenhair_leaf below. For kind 11 use black-brown stems
// with linear albedo (.018,.012,.008), zero transmission, roughness .39.
// The caller supplies the UnderstoryLeaf type from understory.wgsl.
struct MaidenhairVertex {
    p: vec3f, n: vec3f, uv: vec2f, kind: f32, age: f32, tone: f32,
}
const mh_vertices = 9216u;
const mh_tau = 6.28318530718;
const mh_up = vec3f(0,1,0);

fn mh_random(seed: u32) -> f32 {
    var x = seed*747796405u+2891336453u;
    x = ((x>>((x>>28u)+4u))^x)*277803737u;
    return f32(((x>>22u)^x)>>8u)/16777216.;
}

fn mh_unit(v: vec3f, axis: vec3f) -> vec3f {
    let d = dot(v,v);
    return select(axis,v*inverseSqrt(max(d,1.e-12)),d>1.e-10);
}

// Project a preferred heading onto the support. Near the pole use the
// cardinal axis least likely to align with it.
fn mh_project(v: vec3f, n: vec3f) -> vec3f {
    let h = v-n*dot(n,v);
    if dot(h,h)>.0001 { return normalize(h); }
    let r = select(mh_up,vec3f(1,0,0),abs(n.y)>.83);
    return normalize(r-n*dot(r,n));
}

struct mh_Path {
    root: vec3f, reach: vec3f, curve: vec3f, radius: f32,
}
struct mh_Node {
    p: vec3f, d: vec3f, side: vec3f, top: vec3f, radius: f32,
}
struct mh_Frond {
    path: mh_Path, support: vec3f, face: vec3f, span: f32,
    age: f32, tone: f32, wind: f32, seed: u32,
}

fn mh_node(path: mh_Path, face: vec3f, s: f32) -> mh_Node {
    let p = path.root+s*(path.reach+s*path.curve);
    let d = mh_unit(path.reach+2.*s*path.curve,face);
    let top = mh_project(face,d);
    return mh_Node(p,d,cross(top,d),top,path.radius*(1.-.55*s));
}

fn mh_tube(path: mh_Path, f: mh_Frond, i: u32, spans: u32) -> MaidenhairVertex {
    let k = i%6u;
    let j = (i/6u)%3u+u32(k==1u || k==2u || k==4u);
    let s = f32(i/18u+u32(k==2u || k>=4u))/f32(spans);
    let ring = mh_node(path,f.face,s);
    let a = array<vec2f,3>(vec2f(1,0),vec2f(-.5,.8660254),vec2f(-.5,-.8660254))[j%3u];
    let n = ring.side*a.x+ring.top*a.y;
    return MaidenhairVertex(ring.p+n*ring.radius,n,vec2f(f32(j)/3.,s),11.,f.age,f.tone);
}

// One vertex or the midpoint of the opposite edge of a drawn stem ring.
// Using the same node in every wind pose keeps the fine stalks connected.
fn mh_attach(ring: mh_Node, hand: f32) -> vec3f {
    return ring.p+ring.side*(ring.radius*select(-.5,1.,hand>0.));
}

fn mh_frond(rank: u32, seed: u32, p: vec3f, n: vec3f, size: f32, t: f32) -> mh_Frond {
    let k = seed+8191u*(rank+1u);
    let a = (f32(rank)+.131+.746*mh_random(k))/8.;
    let span = size*(.656+.317*mh_random(k+1u))*(.782+.218*smoothstep(.021,.38,a));
    let az = 2.39996323*f32(rank)+mh_tau*mh_random(seed+37u)+.458*(mh_random(k+2u)-.5);
    let phase = 1.19*t+dot(p,vec3f(.72,-.17,1.03));
    let wind = .72*sin(phase)+.28*sin(2.081*phase+az);
    let vertical = mh_project(mh_up,n);
    let across = cross(vertical,n);
    let ground = smoothstep(.32,.92,n.y);
    // On a wall new tips climb towards the opening. Longer old strands
    // trail down the face. On level ground the same crown spreads radially.
    let hanging = vertical*(.818-.879*a)+across*(.868*sin(az)+.141*(mh_random(k+3u)-.5));
    let rising = (vertical*cos(az)+across*sin(az))*(.411+.502*a);
    let reach = mix(hanging,rising,ground);
    let sag = mix(vertical*(.218+.562*a),n*(.14+.215*a),ground);
    let bow = (.335*mh_random(k+4u)-.167)*across;
    let start = n*(.46+.34*ground)+.73*reach+bow;
    let bend = .27*reach-.214*n-sag-bow+wind*(.043*across+.021*n);
    let path = mh_Path(p,span*start,span*bend,.00337*span);
    let face = normalize(n+mh_up*(.44+.487*mh_random(k+5u)));
    let tone = .52*mh_random(seed+59u)+.48*mh_random(k+6u);
    return mh_Frond(path,n,face,span,a,tone,wind,k);
}

fn mh_branch(f: mh_Frond, branch: u32, k: u32) -> mh_Path {
    let last = branch==2u;
    let j = select(3u+2u*branch+u32(mh_random(k)>.48),8u,last);
    let ring = mh_node(f.path,f.face,f32(j)/8.);
    let hand = select(-1.,1.,(branch+f.seed)%2u==0u);
    let base = mh_attach(ring,hand);
    let lateral = select(.96,.18,last)*ring.side*hand;
    let axis = mh_unit(lateral+ring.d*select(.33,.92,last)+.183*f.support+.148*mh_up,ring.d);
    let bend = .09*f.support-(.11+.109*f.age)*mh_up
             + (.33*(mh_random(k+1u)-.5)+.071*f.wind)*ring.side;
    let span = f.span*(.245+.147*mh_random(k+2u))*select(1.,.78,last);
    return mh_Path(base,span*axis,span*bend,.00174*f.span);
}

// Three inner wedges become ten rim intervals. The outer ring includes
// both sides of each indentation, so its silhouette survives a backlight.
fn mh_fan_uv(i: u32) -> vec2f {
    let j = array<u32,48>(
        0,1,2, 0,2,3, 0,3,4,
        1,5,6, 1,6,7, 1,7,2, 2,7,8,
        2,8,9, 2,9,10, 2,10,3, 3,10,11, 3,11,12,
        3,12,13, 3,13,14, 3,14,4, 4,14,15
    )[i];
    if j==0u { return vec2f(.5,0); }
    if j<=4u { return vec2f(array<f32,4>(0.,.3,.7,1.)[j-1u],.41); }
    return vec2f(f32(j-5u)*.1,1.);
}

fn mh_leaflet(f: mh_Frond, branch: mh_Path, seed: u32, i: u32) -> MaidenhairVertex {
    let index = i/66u;
    let k = seed+33u+59u*index;
    let s = f32(index+1u)*.25;
    let node = mh_node(branch,f.face,s);
    let hand = select(-1.,1.,(index+seed)%2u==0u);
    let reach = node.d*(.35+.47*s) + node.side*hand*select(.92,.236,index==3u);
    let heading = mh_project(reach,f.face);
    let flutter = .122*f.wind*sin(5.84*s+mh_tau*mh_random(k));
    let tilt = .44*(mh_random(k+1u)-.5)+flutter;
    let axis = normalize(heading+tilt*f.face);
    let length_m = f.span*(.025+.047*mh_random(k+2u));
    let stalk = mh_Path(mh_attach(node,hand),length_m*(axis+.21*node.top),
                        length_m*(.138*f.face-.224*mh_up),.00117*f.span);
    let j = i%66u;
    if j<18u { return mh_tube(stalk,f,j,1u); }

    let tip = mh_node(stalk,f.face,1.);
    let foot = mh_attach(tip,1.);
    let roll = .963*(mh_random(k+3u)-.5)+.17*f.wind;
    let side = normalize(cross(f.face,axis));
    let wing = side*cos(roll)+cross(axis,side)*sin(roll);
    let normal = cross(axis,wing);
    let uv = mh_fan_uv(j-18u);
    let edge = u32(round(uv.x*10.));
    let lip = array<f32,11>(.663,.892,.918,.791,1.,.649,.971,.774,.905,.843,.602)[edge];
    let contour = lip*(.927+.134*mh_random(k+14u+edge));
    let radius = select(uv.y,contour,uv.y>.9);
    let spread = .869+.246*mh_random(k+4u);
    let angle = (2.*uv.x-1.)*spread+.161*(mh_random(k+5u)-.5);
    let q = vec2f(sin(angle),cos(angle))*radius;
    let age = .762*f.age+.238*(1.-s);
    let curl = .106+.222*age+.173*mh_random(k+6u);
    let twist = .547*(mh_random(k+7u)-.5)+flutter;
    // Curl the fan and pleat its rim. Differentiate the pleat in polar
    // coordinates, with radius squared making its slope vanish at the foot.
    let wave = 3.64*mh_tau*uv.x+.303*roll;
    let fold = .024*cos(wave);
    let h = .129*q.x*q.x+twist*q.x*q.y-curl*q.y*q.y+fold*radius*radius;
    let grad = vec2f(.258*q.x,-2.*curl*q.y)+twist*q.yx+2.*fold*q
             + vec2f(-q.y,q.x)*(.024*sin(wave)*3.64*mh_tau/(2.*spread));
    let span = f.span*(.073+.052*mh_random(k+8u))*(.89+.147*s);
    let p = foot+span*(axis*q.y+wing*q.x+normal*h);
    let n = normalize(normal-wing*grad.x-axis*grad.y);
    let tone = .57*f.tone+.43*mh_random(k+9u);
    return MaidenhairVertex(p,n,uv,10.,age,tone);
}

// Eight fronds each carry three branches of four fans. Per frond,
// 8×18 vertices on the spine plus 3×(4×18 + 4×66) on the branches.
fn maidenhair_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32,
                     t: f32) -> MaidenhairVertex {
    let f = mh_frond(i/1152u,seed,root,n,size,t);
    let j = i%1152u;
    if j<144u { return mh_tube(f.path,f,j,8u); }
    let index = (j-144u)/336u;
    let k = f.seed+183u+491u*index;
    let branch = mh_branch(f,index,k);
    let local = (j-144u)%336u;
    if local<72u { return mh_tube(branch,f,local,4u); }
    return mh_leaflet(f,branch,k,local-72u);
}

// A periodic triangular vein integrated over its projected footprint.
fn mh_ridge(phase: f32, r: f32, fw: f32) -> f32 {
    let w = clamp(fw,.001,1.);
    let u = vec2f(fract(phase+.5)-.5)+w*vec2f(-.5,.5);
    let j = floor(u+vec2f(.5));
    let x = clamp((u-j)/r,vec2f(-1),vec2f(1));
    let area = r*(j+x*(vec2f(1.)-.5*abs(x)));
    return saturate((area.y-area.x)/w);
}

// Pass fwidth(uv) for du. Two veins divide twice on their way from the
// petiole to the scalloped rim. The oldest leaflets carry dark spore
// cases just inside the folded outer lip on the underside.
fn maidenhair_leaf(uv: vec2f, age: f32, tone: f32, du: vec2f, underside: bool) -> UnderstoryLeaf {
    let s = uv.y;
    let u = 2.*uv.x-.5+.047*sin(7.*s+5.*tone);
    let split = smoothstep(.04,.56,s);
    let fork = smoothstep(.49,.93,s);
    let w = 2.*du.x+1.41*du.y;
    let x = u-.25*split;
    let y = u+.25*split;
    let r = .068-.048*s;
    let a = max(mh_ridge(x-.125*fork,r,w),mh_ridge(x+.125*fork,r,w));
    let b = max(mh_ridge(y-.125*fork,r,w),mh_ridge(y+.125*fork,r,w));
    let vein = mix(.087,max(a,b),1.-smoothstep(.12,.51,w));
    let ripe = smoothstep(.64,.87,age)*smoothstep(.42,.72,tone);
    let spore = ripe*(1.-smoothstep(.04,.21,du.y))*mh_ridge(4.*uv.x-.5,.288,4.*du.x)
                *(1.-smoothstep(.027,.112,abs(s-.89)));
    let young = 1.-smoothstep(.075,.53,age);
    let green = mix(vec3f(.048,.132,.033),vec3f(.148,.286,.069),tone);
    let blade = mix(green,vec3f(.221,.365,.086),young)*(.766+.337*s+.263*vein);
    let dry = smoothstep(1.12,1.36,age+.36*s+.257*tone);
    let leaf = mix(blade,vec3f(.261,.141,.028),dry);
    let albedo = mix(leaf,vec3f(.133,.052,.017),spore*f32(underside));
    let tau = vec3f(.126,.237,.051)*(.84+.22*s)*(1.-.52*vein)*(1.-.55*spore)*(1.-.43*dry);
    let rough = .347+.132*age+.159*dry+.113*spore*f32(underside);
    return UnderstoryLeaf(albedo,tau,rough,vein);
}

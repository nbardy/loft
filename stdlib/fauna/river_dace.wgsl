// A shoaling dace. Two-sided triangles, local +Z toward the snout, +Y up.
// The rest length includes the forked tail. Pass total length in metres
// (typically .08–.18) and a continuous phase in radians, one beat per turn.
// Apply the same rigid rotation to p and n before world-space lighting.
// 23 body, 24 fins, 25 eyes. Pigment coordinates are constant per triangle.
const DACE_VERTICES = 3456u;
const rd_tau = 6.28318530718;
struct DaceVertex {
    p: vec3f, n: vec3f, uv: vec2f, kind: f32, age: f32, tone: f32,
}
// slope is the dimensionless height gradient along the positive U,V
// tangents, after accounting for the unequal physical lengths of the axes.
struct DaceSurface {
    albedo: vec3f, transmission: vec3f, rough: f32, slope: vec2f,
}

fn rd_random(seed: u32) -> f32 {
    var x = seed*747796405u+2891336453u;
    x = ((x>>((x>>28u)+4u))^x)*277803737u;
    return f32(((x>>22u)^x)>>8u)/16777216.;
}

fn rd_grid(i: u32, cols: u32, rows: u32) -> vec2f {
    let j = i%6u;
    let cell = i/6u;
    let u = cell%cols+u32(j==1u || j==2u || j==4u);
    let v = cell/cols+u32(j==2u || j>=4u);
    return vec2f(f32(u)/f32(cols),f32(v)/f32(rows));
}

struct rd_Fish {
    scale: vec3f, phase: f32, wave: f32, stroke: f32, age: f32, tone: f32,
}

// s is arc length from the snout, in units of total length. Return
// lateral position and its two s derivatives. The cubic envelope leaves
// the head nearly still and puts most of the bend in the last third.
fn rd_wave(f: rd_Fish, s: f32) -> vec3f {
    let k = f.wave;
    let a = .005+f.stroke*s*s*s;
    let da = 3.*f.stroke*s*s;
    let q = f.phase-k*s;
    let sn = sin(q);
    let cs = cos(q);
    return vec3f(a*sn,da*sn-k*a*cs,(6.*f.stroke*s-k*k*a)*sn-2.*k*da*cs);
}

fn rd_axial(dx: f32) -> f32 { return sqrt(max(0.,1.-dx*dx)); }

// Integrate the axial component of the unit tangent by five-point
// Gauss–Legendre quadrature. Translating each station sideways without
// shortening its projection would stretch the tail on every stroke.
fn rd_distance(f: rd_Fish, s: f32) -> f32 {
    let a = rd_axial(rd_wave(f,.04691008*s).y)+rd_axial(rd_wave(f,.95308992*s).y);
    let b = rd_axial(rd_wave(f,.23076534*s).y)+rd_axial(rd_wave(f,.76923466*s).y);
    return s*(.11846344*a+.23931434*b+.28444444*rd_axial(rd_wave(f,.5*s).y));
}

// Coordinates before bending are lateral offset, height and arc length.
// The s scale of an offset curve is 1 - curvature * lateral offset.
// Apply its reciprocal to the normal, including on fins and corneas.
fn rd_emit(f: rd_Fish, p: vec3f, n: vec3f, uv: vec2f, kind: f32) -> DaceVertex {
    let motion = rd_wave(f,p.z);
    let g = rd_axial(motion.y);
    let side = vec3f(g,0,motion.y);
    let tangent = vec3f(motion.y,0,-g);
    let up = vec3f(0,1,0);
    let c = vec3f(motion.x,0,.5-rd_distance(f,p.z));
    let x = p.x*f.scale.x;
    let q = c+side*x+up*(p.y*f.scale.y);
    let stretch = 1.-x*motion.z/g;
    let normal = side*(n.x/f.scale.x)+up*(n.y/f.scale.y)+tangent*(n.z/stretch);
    return DaceVertex(q*f.scale.z,normalize(normal),uv,kind,f.age,f.tone);
}

// Snout, operculum, deep shoulder, narrow caudal peduncle and tail socket.
// Each section stores arc length, half width, half depth and midline Y.
fn rd_section(i: u32) -> vec4f {
    return array<vec4f,20>(
        vec4f(.000,.000,.000,.009), vec4f(.009,.019,.016,.008),
        vec4f(.028,.031,.028,.007), vec4f(.054,.038,.041,.008),
        vec4f(.086,.044,.055,.008), vec4f(.121,.048,.068,.006),
        vec4f(.161,.052,.077,.003), vec4f(.191,.058,.083,.002),
        vec4f(.214,.054,.085,.001), vec4f(.262,.057,.091,-.002),
        vec4f(.328,.059,.092,-.001), vec4f(.395,.058,.089,.001),
        vec4f(.466,.052,.082,.004), vec4f(.537,.043,.069,.005),
        vec4f(.610,.033,.056,.004), vec4f(.678,.023,.042,.002),
        vec4f(.727,.016,.034,.000), vec4f(.765,.013,.032,-.001),
        vec4f(.798,.011,.035,-.001), vec4f(.827,.000,.000,.000)
    )[i];
}

fn rd_sweep(s: f32) -> f32 {
    return .023*smoothstep(.121,.191,s)*(1.-smoothstep(.191,.309,s));
}

fn rd_body(f: rd_Fish, i: u32) -> DaceVertex {
    var ring: u32;
    var v: f32;
    if i<48u || i>=1680u {
        let rear = i>=1680u;
        let j = i%48u;
        let u = f32(j/3u);
        let pole = j%3u==select(0u,2u,rear);
        ring = select(1u-u32(pole),18u+u32(pole),rear);
        v = (u+select(f32(j%3u==1u),.5,pole))/16.;
    } else {
        let grid = rd_grid(i-48u,16u,17u);
        ring = 1u+u32(round(17.*grid.y));
        v = grid.x;
    }
    // Both cap fans use the same deformed section and emission path as
    // the strips. Only the normal needs a limit at a zero-radius pole.
    let q = rd_section(ring);
    let fore = rd_section(max(1u,ring)-1u);
    let aft = rd_section(min(19u,ring+1u));
    let delta = aft-fore;
    let slope = delta.yzw/delta.x;
    let angle = rd_tau*fract(v);
    let x = sin(angle);
    let y = cos(angle);
    // Pinch the two lips together. The rear of the gill cover sweeps
    // forward toward both the belly and the dorsal ridge. Encode the
    // displacement in U so the painted operculum follows the same curve.
    let lip = .103*(1.-smoothstep(.009,.063,q.x))*exp(-16.*y*y);
    let side = x*(1.+.11*y-lip);
    let arch = rd_sweep(q.x);
    let bend = (rd_sweep(aft.x)-rd_sweep(fore.x))/delta.x;
    let edge = y-.126;
    let s = q.x-arch*edge*edge;
    let p = vec3f(q.y*side,q.w+q.z*y,s);
    let ds = vec3f(slope.x*side,slope.z+slope.y*y,1.-bend*edge*edge);
    let dx = y*(1.+.11*y-lip)-x*x*(.11+32.*y*lip);
    let da = vec3f(q.y*dx,-q.z*x,2.*arch*x*edge);
    let axis = vec3f(0,0,select(-1.,1.,ring==19u));
    let normal = select(cross(ds,da),axis,ring==0u || ring==19u);
    return rd_emit(f,p,normal,vec2f(s,v),23.);
}

// Twelve sectors and three rings per eye. Interpolate the head profile
// beneath each corneal sample. The rim sinks under the surrounding scales.
fn rd_eye(f: rd_Fish, i: u32) -> DaceVertex {
    let hand = select(-1.,1.,i>=180u);
    let j = i%180u;
    var ring: u32;
    var sector: f32;
    if j<36u {
        ring = u32(j%3u!=0u);
        sector = f32(j/3u)+f32(j%3u==2u);
    } else {
        let grid = rd_grid(j-36u,2u,12u);
        ring = 1u+u32(round(grid.x*2.));
        sector = round(grid.y*12.);
    }
    let a = hand*rd_tau*fract(sector/12.);
    let r = array<f32,4>(0.,.48,.807,1.)[ring];
    let q = r*vec2f(cos(a),sin(a));
    let radius = .024;
    let s = .094+radius*q.x;
    let y = .024+radius*q.y;
    let section = select(3u,4u,s>=.086);
    let first = rd_section(section);
    let diff = rd_section(section+1u)-first;
    let slope = diff.yzw/diff.x;
    let skin = first.yzw+(s-first.x)*slope;
    let h = (y-skin.z)/skin.y;
    let half_span = sqrt(max(.001,1.-h*h));
    let w = (1.+.11*h)*half_span;
    let dw = .11*half_span-(1.+.11*h)*h/half_span;
    // A shallow cornea seated inside a steeper limbus leaves a full
    // annulus of visible iris before the outer ring enters the head.
    let x = w*skin.x+.0107-r*r*(.0108+.0018*r*r);
    let dy = dw*skin.x/skin.y;
    let ds = w*slope.x-dy*(slope.z+h*slope.y);
    let rise = (.0216+.0072*r*r)/radius;
    let n = vec3f(hand,rise*q.y-dy,rise*q.x-ds);
    return rd_emit(f,vec3f(x*hand,y,s),n,vec2f(.5)+.5*q,25.);
}

// A fork with unequal lobes. The rear margin, stiff outer rays and
// flexible membrane all bend with the same spine as the peduncle.
fn rd_tail(f: rd_Fish, i: u32) -> DaceVertex {
    let uv = rd_grid(i,12u,6u);
    let a = 2.*uv.x-1.;
    let t = uv.y;
    let r = sqrt(a*a+.0016);
    let r4 = r*r*r*r;
    let reach = .113+.129*r-.028*r4*r*r;
    let spread = .026+.104*t*(1.14-.14*t);
    let swing = .016*sin(f.phase-5.87);
    let fold = .0026*cos(6.*rd_tau*uv.x);
    let x = t*t*(swing+fold);
    let p = vec3f(x,a*spread+.004*a*a*t-.001,.772+t*reach);
    let da = vec3f(-.0026*t*t*3.*rd_tau*sin(6.*rd_tau*uv.x),
                   spread+.008*a*t,t*a*(.129/r-.168*r4));
    let dt = vec3f(2.*t*(swing+fold),.104*a*(1.14-.28*t)+.004*a*a,reach);
    return rd_emit(f,p,cross(dt,da),uv,24.);
}

// A short root line opens into a cambered fan. Its two curvatures
// control the free margin and the billow between root and margin.
struct rd_Fan {
    base: vec3f, seam: vec3f, tip: vec3f, edge: vec3f,
    curve: vec3f, billow: vec3f,
}

fn rd_membrane(f: rd_Fish, fan: rd_Fan, uv: vec2f) -> DaceVertex {
    let u = uv.x;
    let t = uv.y;
    let root = fan.base+u*fan.seam;
    let rim = fan.tip+u*fan.edge+4.*u*(1.-u)*fan.curve;
    // Unequal distal rays scallop the edge without moving any root.
    let a = 16.83*u+5.17*f.tone;
    let notch = .027*sin(a)+.012*cos(2.219*a);
    let reach = t+t*t*notch;
    let shift = 16.83*t*t*(.027*cos(a)-.026628*sin(2.219*a));
    let p = mix(root,rim,reach)+4.*t*(1.-t)*fan.billow;
    let du = mix(fan.seam,fan.edge+4.*(1.-2.*u)*fan.curve,reach)+shift*(rim-root);
    let dt = (1.+2.*t*notch)*(rim-root)+4.*(1.-2.*t)*fan.billow;
    return rd_emit(f,p,cross(dt,du),uv,24.);
}

fn rd_dorsal(f: rd_Fish, i: u32) -> DaceVertex {
    let x = .012*sin(f.phase-2.63);
    let fin = rd_Fan(vec3f(0,.085,.35),vec3f(0,-.023,.216),
                     vec3f(x,.164,.414),vec3f(-.47*x,-.087,.171),
                     vec3f(-.004,-.011,.012),vec3f(.006,-.001,-.007));
    return rd_membrane(f,fin,rd_grid(i,8u,4u));
}

fn rd_anal(f: rd_Fish, i: u32) -> DaceVertex {
    let x = .009*sin(f.phase-3.83);
    let fin = rd_Fan(vec3f(0,-.046,.578),vec3f(0,.017,.115),
                     vec3f(x,-.107,.642),vec3f(.004,.052,.106),
                     vec3f(-.006,.009,.011),vec3f(-.002,.001,-.005));
    return rd_membrane(f,fin,rd_grid(i,7u,4u));
}

fn rd_pectoral(f: rd_Fish, i: u32) -> DaceVertex {
    let h = select(-1.,1.,i>=168u);
    let scull = .024*sin(f.phase+.63*h);
    let tip = vec3f(h*(.126-.32*scull),-.026+scull,.254+.51*scull);
    let fin = rd_Fan(vec3f(.045*h,-.021,.188),vec3f(-.008*h,-.021,.038),
                     tip,vec3f(-.052*h,-.02,.11),
                     vec3f(.012*h,.007,.012),vec3f(-.004*h,.009,.002));
    return rd_membrane(f,fin,rd_grid(i%168u,7u,4u));
}

fn rd_pelvic(f: rd_Fish, i: u32) -> DaceVertex {
    let h = select(-1.,1.,i>=120u);
    let scull = .009*sin(f.phase-1.73+.44*h);
    let fin = rd_Fan(vec3f(.016*h,-.067,.401),vec3f(-.003*h,.006,.032),
                     vec3f(.078*h,-.108+scull,.46),vec3f(-.041*h,.016,.106),
                     vec3f(.006*h,-.003,.014),vec3f(.002*h,.006,.002));
    return rd_membrane(f,fin,rd_grid(i%120u,5u,4u));
}

// 1728 hull, 360 eyes, 432 fork, 192 dorsal, 168 anal,
// two 168-vertex pectorals and two 120-vertex pelvic fins.
fn river_dace_vertex(i: u32, seed: u32, length_m: f32, phase: f32) -> DaceVertex {
    let age = .087+.861*rd_random(seed);
    let tone = rd_random(seed+1u);
    let scale = vec3f(.937+.137*rd_random(seed+2u),.926+.142*age,length_m);
    let f = rd_Fish(scale,phase,5.36+.62*rd_random(seed+3u),
                    .101+.014*rd_random(seed+4u),age,tone);
    if i<1728u { return rd_body(f,i); }
    if i<2088u { return rd_eye(f,i-1728u); }
    if i<2520u { return rd_tail(f,i-2088u); }
    if i<2712u { return rd_dorsal(f,i-2520u); }
    if i<2880u { return rd_anal(f,i-2712u); }
    if i<3216u { return rd_pectoral(f,i-2880u); }
    return rd_pelvic(f,i-3216u);
}

// Integrated triangular ridge, including the mean past one cycle per
// pixel. This keeps fine scale rims and fin rays stable in a distant shoal.
fn rd_band(phase: f32, radius: f32, footprint: f32) -> f32 {
    let w = clamp(footprint,.00043,1.);
    let ends = vec2f(fract(phase+.5)-.5)+w*vec2f(-.5,.5);
    let cell = floor(ends+vec2f(.5));
    let q = clamp((ends-cell)/radius,vec2f(-1.),vec2f(1.));
    let integral = radius*(cell+q*(vec2f(1.)-.5*abs(q)));
    return saturate((integral.y-integral.x)/w);
}

// Footprint-filtered isolated mark. Match the variance of a box to the
// Gaussian and preserve integrated colour when the line is unresolved.
fn rd_mark(d: f32, width: f32, fp: f32) -> f32 {
    let v = width*width+fp*fp/6.;
    return width*inverseSqrt(v)*exp(-d*d/v);
}

fn rd_key(cell: vec2f, tone: f32) -> u32 {
    let j = bitcast<vec2u>(vec2i(cell));
    return j.x*292907u+j.y*205019u+u32(65535.*tone);
}

// Randomly sized pigment cells. A large footprint sees their mean
// density. Keep the coarse and fine populations independent.
fn rd_dots(q: vec2f, footprint: vec2f, tone: f32) -> f32 {
    let fw = max(footprint.x,footprint.y);
    if fw>=1. { return 0.; }
    let k = rd_key(floor(q),tone);
    let offset = vec2f(.226)+.548*vec2f(rd_random(k),rd_random(k+1u));
    let r = .066+.121*rd_random(k+2u);
    let delta = fract(q)-offset;
    let v = vec2f(r*r)+footprint*footprint/6.;
    let area = r*r*inverseSqrt(v.x*v.y);
    let blot = area*exp(-dot(delta/v,delta));
    return (blot-.054)*(1.-smoothstep(.29,1.,fw));
}

struct rd_Scales { shade: f32, tilt: vec2f, pore: f32, rough: f32 }

// Each cycloid scale covers the next along the body. The covering disk
// in one row is the first centre whose rear arc reaches the point. Row
// centres are staggered half a pitch, so only the neighbouring row's
// disk half a pitch farther forward can cover that candidate.
fn rd_scales(uv: vec2f, du: vec2f, age: f32, tone: f32) -> rd_Scales {
    let pitch = vec2f(44.+5.*age,24.);
    let fw = du*pitch;
    let fp = max(fw.x,fw.y);
    let presence = smoothstep(.177,.231,uv.x)*(1.-smoothstep(.688,.806,uv.x))
                   *(1.-smoothstep(.24,.89,fp));
    if presence<=0. { return rd_Scales(1.,vec2f(0.),0.,0.); }
    let a = rd_tau*uv.y;
    let warp = vec2f(.214*sin(2.*a+.79)+.073*cos(5.*a+13.4*uv.x),
                     .394*sin(6.49*uv.x+.26)*sin(a)+.063*sin(23.78*uv.x+3.*a));
    let p = pitch*uv+warp;
    let row = floor(p.y+.5);
    let y = p.y-row;
    let other = y-select(-1.,1.,y>=0.);
    let reach = sqrt(1.-y*y/(.741*.741));
    let x = reach-fract(reach-p.x+.5*row);
    let scale = vec2f(1.,1./.741);
    let neighbour = scale*vec2f(x+.5,other);
    let covered = dot(neighbour,neighbour)<1.;
    let q = select(vec2f(x,y),vec2f(x+.5,other),covered);
    let ring = q*scale;
    let r = length(ring);
    let dr = ring*scale/max(.047,r);
    let prev = min(length((q+vec2f(1,0))*scale),
                   length(vec2f(q.x+.5,(1.-abs(q.y))/.741)))-1.;
    // The leading edge in shadow and the raised, trailing silver lip
    // are on different disks. At each overlap their normals differ.
    let width = dot(abs(dr),fw);
    let lip = rd_mark(r-.929,.052,width);
    let seam = rd_mark(prev,.076,1.14*fp);
    let k = rd_key(round(2.*(p-q)),tone);
    let tilt = vec2f(rd_random(k),rd_random(k+1u))-vec2f(.5);
    let growth = rd_band(r*6.31+.252*tilt.x,.141,6.31*width)-.141;
    let mottling = .15*tilt.x+.13*growth;
    let shade = 1.+presence*(mottling+.203*lip-.272*seam);
    let slope = (.024-.096*lip)*dr+vec2f(.018,-.063*q.y)+.074*tilt;
    let pore = rd_mark(q.x-.66,.079,fw.x)*rd_mark(q.y,.097,fw.y);
    return rd_Scales(shade,presence*slope,pore*presence,presence*(.073*seam-.059*lip));
}

// A paired gill cover, orbital rim, nostril and short mouth crease.
// Distances on the head are in fractions of body length. U increases
// toward the tail and V runs around the circumference from the dorsal seam.
fn rd_head(uv: vec2f, du: vec2f, h: f32, dots: f32, skin: DaceSurface) -> DaceSurface {
    let s = uv.x;
    let down = sin(rd_tau*uv.y);
    let half_depth = min(.083,.014+.458*s);
    let y = .009-.012*s-.13*s*s+half_depth*h;
    let width = rd_tau*du.y;
    let pixel = du.x+half_depth*width;
    let flank = 1.-smoothstep(.65,.97,abs(h));
    let g = s-.193+.023*(h-.126)*(h-.126);
    let gfp = du.x+.046*abs(h-.126)*width;
    let cover = flank*rd_mark(g,.0026,gfp);
    let rim = flank*rd_mark(g+.0058,.0029,gfp);
    let flap = s-.146+.061*(h-.091)*(h-.091);
    let crease = rd_mark(flap,.0018,du.x+.122*abs(h-.091)*width)*
                 smoothstep(-.864,-.42,h)*(1.-smoothstep(.123,.54,h));
    let blush = rd_mark(g+.024,.037,gfp)*rd_mark(h+.133,.512,width);
    let cheek = mix(skin.albedo,vec3f(.438,.321,.236),.36*blush);
    let metal = mix(cheek,vec3f(.371,.484,.421),.484*rim+.19*crease);
    let gill = mix(metal,vec3f(.073,.029,.017),.71*cover);
    let orbit = length(vec2f(s-.094,y-.024))-.023;
    let lid = rd_mark(orbit-.0023,.00165,pixel);
    let socket = rd_mark(orbit,.00241,pixel);
    let snout = length(vec2f(s-.043,1.69*(y-.021)));
    let nostril = rd_mark(snout,.0031,pixel);
    let nare = rd_mark(snout-.004,.001,pixel);
    let edge = y-.008+.133*s-.0019*sin(54.*s);
    let lips = 1.-smoothstep(.051,.079,s);
    let crease_y = rd_mark(edge,.00114,pixel)*lips;
    let jaw = rd_mark(edge+.00227,.00143,pixel)*lips;
    let light = 1.+.38*lid+.334*nare+.468*jaw;
    let detail = gill*light*(1.-.617*socket)*(1.-.836*nostril)*(1.-.811*crease_y);
    let speckle = mix(detail,vec3f(.021,.034,.019),.182*max(0.,dots));
    let pigment = mix(speckle,skin.albedo,smoothstep(.19,.23,s));
    let slope = vec2f(.066*cover-.078*rim-.054*crease,down*(.078*crease_y-.069*jaw));
    return DaceSurface(pigment,vec3f(0.),skin.rough+.097*cover-.044*rim,skin.slope+slope);
}

fn rd_flank(uv: vec2f, age: f32, tone: f32, du: vec2f, ndv: f32) -> DaceSurface {
    let s = uv.x;
    let v = uv.y;
    // All longitudes meet at the snout. Carry the jaw across the fan
    // without a star of alternating dorsal and ventral pigment there.
    let h = cos(rd_tau*v)*saturate(s/.009);
    let across = rd_tau*du.y;
    let broad = 1.-smoothstep(.57,1.,abs(h));
    let grazing = 1.-saturate(ndv);
    let angle = 2.49*grazing+2.34*tone+1.73*h;
    let large = vec2f(111.,54.);
    let small = vec2f(318.,143.);
    let cells = rd_dots(uv*large,du*large,tone);
    let dust = rd_dots(uv*small,du*small,age);
    let dots = .57*cells+.43*dust;
    let scatter = rd_band(11.3*s+.259*h+tone,.314,11.3*du.x+.259*across)-.314;
    let wash = rd_band(5.78*s-.569*h+age,.462,5.78*du.x+.569*across)-.462;
    // Countershading extends onto the upper flank. Olive melanophores
    // mask the silver layer on the back and thin toward the belly.
    let silver = mix(vec3f(.187,.258,.224),vec3f(.331,.374,.311),tone);
    let shift = vec3f(.032*cos(angle),.026*sin(angle),-.036*cos(angle));
    let sheen = shift+grazing*vec3f(.014,.036,.058);
    let dorsal = mix(vec3f(.013,.028,.014),vec3f(.052,.081,.024),tone);
    let coat = smoothstep(.132,.714,h+.081*wash+.082*scatter+.153*dots);
    let back = dorsal*(1.+.356*wash-.193*scatter);
    let body = mix(silver,back,coat);
    let below = 1.-smoothstep(-.896,-.069,h);
    let belly = mix(body,vec3f(.386,.429,.358),below);

    let plates = rd_scales(uv,du,age,tone);
    let mottled = belly*(1.-(.746-.404*below)*dots);
    let line = h+.067+.137*sin(6.76*s-.93);
    let width = across+.93*du.x;
    let side = broad*smoothstep(.144,.265,s);
    let band = side*rd_band(.307*line,.057,.307*width);
    let stripe = side*rd_band(.307*(line-.186),.023,.307*width);
    let blotch = broad*rd_band(s-.763,.041,du.x)*rd_band(.3*line,.124,.3*width);
    let dark = mix(mottled,vec3f(.014,.024,.021),max(.69*band,.891*blotch));
    let flash = mix(dark,vec3f(.464,.393,.178),.654*stripe);
    // A reflecting platelet sits above the pigment. Its colour changes
    // with viewing angle even when the underlying cell is dark.
    let foil = (1.-coat)*(1.-below)*(.893-.63*band-.31*stripe)*(1.-.86*blotch);
    let pigment = (flash*plates.shade+foil*sheen)*(1.-.69*plates.pore*band);
    let fp = 49.*du.x+23.*du.y;
    let rough = .251+.129*coat+.058*age+.077*smoothstep(.164,.919,fp);
    let skin = DaceSurface(pigment,vec3f(0.),rough+plates.rough,plates.tilt);
    if s<.23 { return rd_head(uv,du,h,dots,skin); }
    return skin;
}

fn rd_fin_skin(uv: vec2f, age: f32, tone: f32, du: vec2f) -> DaceSurface {
    let t = uv.y;
    let phase = 12.*uv.x+.116*t;
    let span = 12.*du.x+.116*du.y;
    let split = smoothstep(.543,.933,t);
    let a = rd_band(phase-.173*split,.203,span+.68*du.y);
    let b = rd_band(phase+.173*split,.203,span+.68*du.y);
    let ray = .5*(a+b);
    let joint = rd_band(18.*t+.276*uv.x,.198,18.*du.y+.276*du.x);
    let spots = rd_dots(uv*vec2f(54.,41.),du*vec2f(54.,41.),tone);
    let rim = rd_mark(t-.964,.019,du.y);
    let tip = smoothstep(.887,1.,t);
    let base = mix(vec3f(.049,.064,.034),vec3f(.164,.088,.026),tone);
    let tissue = base*(.649+.266*t)*(1.-.59*spots);
    let bone = mix(vec3f(.189,.181,.094),vec3f(.301,.189,.057),tone);
    let web = mix(tissue,bone,ray*(.833-.344*joint));
    let membrane = mix(web,vec3f(.331,.278,.147),.294*rim)*(1.-.481*tip);
    let transmitted = vec3f(.217,.181,.083)*(.62+.376*t)*(1.-.529*ray);
    let roll = sin(rd_tau*phase)*cos(rd_tau*.173*split);
    let slope = vec2f(-.094*roll,.049*rim)*(1.-smoothstep(.14,.73,span));
    return DaceSurface(membrane,transmitted,.363+.071*age-.079*ray,slope);
}

fn rd_iris(uv: vec2f, tone: f32, du: vec2f) -> DaceSurface {
    let q = 2.*uv-vec2f(1.);
    let r = length(q);
    let w = max(.009,length(du));
    let pupil = 1.-smoothstep(.493-w,.493+w,r);
    let rim = smoothstep(.796-w,.796+w,r);
    let gold = mix(vec3f(.269,.169,.041),vec3f(.459,.318,.107),tone);
    let theta = atan2(q.y,select(q.x,.00001,r<.00001))/rd_tau;
    let cycles = 42.*w/max(1.,rd_tau*r);
    let fibre = rd_band(21.*theta+.263*r,.219,cycles);
    let fleck = rd_band(13.*theta+.73*tone,.336,.619*cycles);
    let inner = 1.-smoothstep(.638,.736,r);
    let rays = gold*(1.+inner*(.592*fibre-.364*fleck));
    let border = rd_mark(r-.559,.024,2.*w);
    let ring = mix(rays,vec3f(.638,.481,.193),.627*border);
    let iris = mix(ring,vec3f(.019,.028,.017),.959*rim);
    let pigment = mix(iris,vec3f(.003,.006,.006),pupil);
    let mean = .381*gold+vec3f(.008,.011,.008);
    let body = mix(pigment,mean,smoothstep(.33,1.08,w));
    return DaceSurface(body,vec3f(0.),.151+.109*rim,vec2f(0.));
}

// Pass the UV footprint before material branching and abs(dot(n,view))
// for ndv. Albedo and transmission are fractions of linear incident light.
fn river_dace_surface(uv: vec2f, kind: u32, age: f32, tone: f32,
                      du: vec2f, ndv: f32) -> DaceSurface {
    switch kind {
        case 23u: { return rd_flank(uv,age,tone,du,ndv); }
        case 24u: { return rd_fin_skin(uv,age,tone,du); }
        default: { return rd_iris(uv,tone,du); }
    }
}

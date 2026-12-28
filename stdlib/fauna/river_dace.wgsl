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
struct DaceSurface { albedo: vec3f, transmission: vec3f, rough: f32 }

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
        vec4f(.000,.000,.000,.009), vec4f(.011,.019,.016,.009),
        vec4f(.029,.030,.027,.009), vec4f(.054,.038,.041,.008),
        vec4f(.086,.044,.055,.008), vec4f(.121,.048,.068,.006),
        vec4f(.161,.052,.077,.003), vec4f(.191,.056,.082,.002),
        vec4f(.214,.054,.085,.001), vec4f(.262,.057,.091,-.002),
        vec4f(.328,.059,.092,-.001), vec4f(.395,.058,.089,.001),
        vec4f(.466,.052,.082,.004), vec4f(.537,.043,.069,.005),
        vec4f(.610,.033,.056,.004), vec4f(.678,.023,.042,.002),
        vec4f(.727,.016,.034,.000), vec4f(.765,.013,.032,-.001),
        vec4f(.798,.011,.035,-.001), vec4f(.827,.000,.000,.000)
    )[i];
}

fn rd_body(f: rd_Fish, i: u32) -> DaceVertex {
    var ring: u32;
    var v: f32;
    if i<48u || i>=1680u {
        let rear = i>=1680u;
        let j = i%48u;
        let u = f32(j/3u);
        if j%3u==select(0u,2u,rear) {
            let p = rd_section(select(0u,19u,rear));
            let n = vec3f(0,0,select(-1.,1.,rear));
            return rd_emit(f,vec3f(0,p.w,p.x),n,vec2f(p.x,(u+.5)/16.),23.);
        }
        ring = select(1u,18u,rear);
        v = (u+f32(j%3u==1u))/16.;
    } else {
        let grid = rd_grid(i-48u,16u,17u);
        ring = 1u+u32(round(17.*grid.y));
        v = grid.x;
    }
    let q = rd_section(ring);
    let delta = rd_section(ring+1u)-rd_section(ring-1u);
    let slope = delta.yzw/delta.x;
    let angle = rd_tau*fract(v);
    let x = sin(angle);
    let y = cos(angle);
    let side = x*(1.+.11*y);
    let p = vec3f(q.y*side,q.w+q.z*y,q.x);
    let ds = vec3f(slope.x*side,slope.z+slope.y*y,1.);
    let da = vec3f(q.y*(y+.11*(y*y-x*x)),-q.z*x,0.);
    return rd_emit(f,p,cross(ds,da),vec2f(q.x,v),23.);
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
    let x = w*skin.x+.0107-.0142*r*r;
    let dy = dw*skin.x/skin.y;
    let ds = w*slope.x-dy*(slope.z+h*slope.y);
    let n = vec3f(hand,.0284*q.y/radius-dy,.0284*q.x/radius-ds);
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
    let p = mix(root,rim,t)+4.*t*(1.-t)*fan.billow;
    let du = mix(fan.seam,fan.edge+4.*(1.-2.*u)*fan.curve,t);
    let dt = rim-root+4.*(1.-2.*t)*fan.billow;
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

fn rd_flank(uv: vec2f, age: f32, tone: f32, du: vec2f, ndv: f32) -> DaceSurface {
    let s = uv.x;
    let v = uv.y;
    let h = cos(rd_tau*v);
    let across = rd_tau*du.y;
    let broad = 1.-smoothstep(.57,1.,abs(h));
    let grazing = 1.-saturate(ndv);
    let angle = 2.49*grazing+2.34*tone+1.73*h;
    // A muted green-to-blue shift in the reflecting layer of the scales.
    let silver = mix(vec3f(.156,.237,.191),vec3f(.259,.307,.215),tone);
    let shift = vec3f(.032*cos(angle),.026*sin(angle),-.036*cos(angle));
    let back = mix(vec3f(.026,.054,.039),vec3f(.081,.114,.043),tone);
    let bars = rd_band(8.6*s+.216*h+tone,.36,8.6*du.x+.216*across);
    let dorsal = back*(.947+.195*bars);
    let flank = silver+shift+grazing*vec3f(.014,.036,.058);
    let body = mix(flank,dorsal,smoothstep(.107,.849,h));
    let belly = mix(body,vec3f(.329,.358,.278),1.-smoothstep(-.874,-.076,h));

    // The curved lateral line runs back to a dark caudal blotch. A
    // pale stripe sits just above it. Their contrast fades under minification.
    let line = h+.067+.137*sin(6.76*s-.93);
    let width = across+.93*du.x;
    let side = broad*smoothstep(.123,.256,s);
    let band = side*rd_band(.307*line,.057,.307*width);
    let stripe = side*rd_band(.307*(line-.186),.023,.307*width);
    let blotch = broad*rd_band(s-.763,.041,du.x)*rd_band(.3*line,.124,.3*width);
    let dark = mix(belly,vec3f(.014,.024,.021),max(.865*band,.89*blotch));
    let flash = mix(dark,vec3f(.427,.368,.151),.754*stripe);

    let count = 46.+5.*age;
    let arc = count*s+.241*cos(12.*rd_tau*v);
    let fp = count*du.x+18.2*du.y;
    let rim = rd_band(arc,.145,fp)-rd_band(arc+.189,.145,fp);
    let overlap = smoothstep(.182,.243,s)*(1.-smoothstep(.709,.811,s));
    let scales = flash*(1.+.204*overlap*rim);
    let gill = rd_band(s-.193+.028*h*h-.009*h,.008,du.x+.066*across)*broad;
    let mouth = rd_band(.298*(h+.331*s),.021,.298*(across+.331*du.x))
                *(1.-smoothstep(.039,.081,s));
    let pigment = scales*(1.-.54*gill)*(1.-.692*mouth);
    let rough = .244+.104*(1.-broad)+.063*age+.059*smoothstep(.183,.981,fp);
    return DaceSurface(pigment,vec3f(0.),rough);
}

fn rd_fin_skin(uv: vec2f, age: f32, tone: f32, du: vec2f) -> DaceSurface {
    let t = uv.y;
    let ray = rd_band(12.*uv.x+.116*t,.203,12.*du.x+.116*du.y);
    let rim = smoothstep(.859,1.,t);
    let base = mix(vec3f(.055,.076,.038),vec3f(.158,.081,.027),tone);
    let membrane = base*(.719+.262*t+.474*ray)*(1.-.46*rim);
    let transmitted = vec3f(.217,.181,.083)*(.62+.376*t)*(1.-.529*ray);
    return DaceSurface(membrane,transmitted,.333+.071*age+.056*ray);
}

fn rd_iris(uv: vec2f, tone: f32, du: vec2f) -> DaceSurface {
    let q = 2.*uv-vec2f(1.);
    let r = length(q);
    let w = max(.009,length(du));
    let pupil = 1.-smoothstep(.521-w,.521+w,r);
    let rim = smoothstep(.783-w,.783+w,r);
    let gold = mix(vec3f(.269,.169,.041),vec3f(.459,.318,.107),tone);
    let iris = mix(gold,vec3f(.028,.036,.021),.88*rim);
    let pigment = mix(iris,vec3f(.003,.006,.006),pupil);
    let mean = .327*gold+vec3f(.008,.011,.008);
    let body = mix(pigment,mean,smoothstep(.33,1.08,w));
    return DaceSurface(body,vec3f(0.),.157+.087*rim);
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

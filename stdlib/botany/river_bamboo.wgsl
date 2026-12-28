// One two-sided bamboo culm, in metres, +Y up. Import understory.wgsl
// first. base is at the soil. lean is the XZ displacement of the tip in
// still air. Suggested height 3.5–6.5 m and |lean| below half the height.
// The buried heel, collars, sheaths and branch sockets all follow one
// bending axis. Pass the same t (seconds) in every geometry pass.
// Kinds 19 culm or twig, 20 leaf, 21 sheath. Preserve at least 21 tag
// bits when using (kind+1)*65536 plus two 8-bit pigment coordinates.
const BMB_VERTICES = 13824u;

struct bmb_Cane {
    base: vec3f, lean: vec3f, bow: vec3f, heel: vec3f, wind: vec3f,
    height: f32, radius: f32, turn: f32, age: f32, tone: f32,
    phase: f32, seed: u32,
}

fn bmb_heading(a: f32) -> vec3f { return vec3f(cos(a),0,sin(a)); }

fn bmb_cane(k: u32, base: vec3f, lean: vec2f, height: f32, t: f32) -> bmb_Cane {
    let turn = us_tau*us_random(k);
    let phase = 1.113*t+dot(base.xz,vec2f(.711,-.383));
    let sway = .746*sin(phase)+.254*sin(2.193*phase+turn);
    let wind = height*.016*sway*vec3f(.88,0,-.476);
    let offset = vec3f(lean.x,0,lean.y);
    let bow = height*.093*bmb_heading(turn+.56)-.21*offset;
    let heel = height*(.073+.139*us_random(k+1u))*bmb_heading(4.21*turn);
    let radius = .0031+height*(.00317+.00232*us_random(k+2u));
    return bmb_Cane(base,offset,bow,heel,wind,height,radius,turn,
                    us_random(k+3u),us_random(k+4u),phase,k);
}

struct bmb_Frame { p: vec3f, d: vec3f, x: vec3f, z: vec3f, r: f32 }

// Shorter basal and apical internodes. Jitter a joint once and interpolate
// the offset on either side so the order of the six collar rings is fixed.
fn bmb_frame(c: bmb_Cane, node: u32, v: f32) -> bmb_Frame {
    let q = (f32(node)+v)/16.;
    let k = c.seed+157u+node;
    let jitter = mix(us_random(k),us_random(k+1u),v)-.5;
    let u = 4.*q*(1.-q);
    let s = q-.274*sin(us_tau*q)/us_tau+.009*u*jitter;
    let y = (s-.011)/.989;
    let a = 1.-y;
    let a5 = a*a*a*a*a;
    let main = c.height*us_up+c.lean;
    let elbow = .141*c.radius*u*mix(1.,-1.,v)*select(-1.,1.,node%2u==0u);
    let p = c.base+y*(main+c.bow*a+c.heel*(a5*a)+c.wind*y)+elbow*bmb_heading(c.turn);
    let d = normalize(main+c.bow*(1.-2.*y)+c.heel*(a5*(1.-7.*y))+2.*y*c.wind);
    let x = normalize(vec3f(1,0,0)-d*d.x);
    let r = c.radius*(1.-.382*s-.543*s*s*s+.183*a5*a5);
    return bmb_Frame(p,d,x,cross(d,x),r);
}

// Asymmetric raised lip, a narrow shoulder above it and a gentle waist.
// The final ring of each segment is the first ring of the next, including
// the radial normal. Only the internode chart and pigment reset there.
fn bmb_culm(c: bmb_Cane, i: u32) -> UnderstoryVertex {
    let cap = i>=5760u;
    var j: u32;
    var column: u32;
    var internode: u32;
    var uv: vec2f;
    if cap {
        let upper = i>=5790u;
        j = select(0u,96u,upper);
        internode = select(0u,15u,upper);
        column = (i%30u)/3u+u32(i%3u==select(1u,2u,upper));
        uv = vec2f(.5);
    } else {
        let cell = i/6u;
        let corner = vec2u(us_corner(i));
        j = cell/10u+corner.y;
        internode = cell/60u;
        column = cell%10u+corner.x;
        let v = array<f32,7>(0.,.024,.066,.495,.921,.973,1.)[j-6u*internode];
        uv = vec2f(f32(column)*.1,v);
    }
    let ring = j%6u;
    let f = bmb_frame(c,j/6u,select(uv.y,0.,ring==0u));
    let theta = c.turn+us_tau*(f32(column%10u)*.1);
    let radial = f.x*cos(theta)+f.z*sin(theta);
    let width = array<f32,6>(1.089,1.137,1.023,.985,1.002,1.036)[ring];
    let slope = array<f32,6>(1.958,-.322,-1.415,-.036,.291,1.367)[ring];
    let oval = 2.*theta+c.turn;
    let r = f.r*width*(1.+.027*cos(oval));
    let seam = f.r*.11*sin(3.*theta+.241*f32(j));
    var p = f.p+r*radial+seam*f.d;
    let taper = 16.*slope*f.r/c.height;
    var n = normalize(radial+.054*sin(oval)*cross(f.d,radial)-taper*f.d);
    if cap {
        n = select(-f.d,f.d,j>0u);
        if i%3u==0u { p = f.p; }
        else { uv += .32*us_dir(theta); }
    }
    let tone = .842*c.tone+.158*us_random(c.seed+71u+internode);
    let age = .814*c.age+.186*(1.-f32(internode)/15.);
    return UnderstoryVertex(p,n,uv,19.,age,tone);
}

// One low sheath and a younger one higher on the culm. Some plants
// retain the whole papery hood. Others carry only a torn basal cuff.
// The angular span closes as the drying tongue peels outward.
fn bmb_sheath(c: bmb_Cane, i: u32) -> UnderstoryVertex {
    let rank = i/384u;
    let k = c.seed+310u+rank*79u;
    let node = 1u+4u*rank+u32(4.*us_random(k));
    let f = bmb_frame(c,node,0.);
    let cell = (i%384u)/6u;
    let uv = (vec2f(vec2u(cell%8u,cell/8u))+us_corner(i))*.125;
    let age = .364*c.age+.386*us_random(k+1u)+.233*(1.-f32(rank));
    let intact = smoothstep(.36,.85,us_random(k+2u)-.21*c.age);
    let span = c.height*(.0048+.006*us_random(k+3u)+.039*intact);
    let tear = .29*us_random(k+17u+u32(round(8.*uv.x)))*(1.-intact);
    let s = uv.y*(1.-tear*uv.y*uv.y);
    let x = (2.*uv.x-1.)*(1.-s*s*(.33+.641*s*s));
    let spread = 1.736+.862*us_random(k+4u);
    let turn = .481*(us_random(k+5u)-.5);
    let theta = c.turn+us_tau*us_random(k+6u)+spread*x+turn*s;
    let out = cos(theta)*f.x+sin(theta)*f.z;
    let side = cross(f.d,out);
    let peel = span*(.097+.57*age);
    let curl = .069+.414*age;
    let r = f.r*(1.033+.141*s)+peel*s*s*s;
    let h = span*s*(1.-.206*x*x-curl*s*s);
    let p = f.p+h*f.d+r*out;
    // Differentiate at fixed angular coordinate. The width derivative
    // is parallel to dx and therefore cancels in the cross product.
    let dx = r*spread*side-.412*span*s*x*f.d;
    let ds = (f.r*.141+3.*peel*s*s)*out+r*turn*side+
             span*(1.-.206*x*x-3.*curl*s*s)*f.d;
    return UnderstoryVertex(p,normalize(cross(dx,ds)),uv,21.,age,us_random(k+7u));
}

struct bmb_Twig {
    p: vec3f, chord: vec3f, bow: vec3f, r: f32,
    age: f32, tone: f32, seed: u32,
}
fn bmb_at(b: bmb_Twig, s: f32) -> vec3f {
    return b.p+s*(b.chord+(1.-s)*b.bow);
}

fn bmb_primary(c: bmb_Cane, rank: u32) -> bmb_Twig {
    let k = c.seed+1807u+rank*701u;
    let u = us_random(k);
    var node = 6u+rank*2u+u32(2.*u);
    if rank==0u { node = 4u+u32(4.*u); }
    if rank==5u { node = 16u; }
    let f = bmb_frame(c,node,0.);
    let high = f32(rank)/5.;
    // Buds alternate on the two sides of a slightly twisting culm.
    let a = c.turn+f32(node)*3.004+.486*(us_random(k+1u)-.5);
    let out = f.x*cos(a)+f.z*sin(a);
    let aim = normalize(vec3f(out.x,0,out.z));
    let side = cross(us_up,aim);
    let swing = .103*sin(1.72*c.phase+1.63*a);
    let rise = .247+.562*us_random(k+2u)+.53*high*high;
    let reach = c.height*(.083+.078*us_random(k+3u))*(1.-.38*high*high);
    let axis = normalize(aim+rise*us_up+side*(swing+.31*(us_random(k+4u)-.5)));
    let bow = .298*(us_random(k+5u)-.5)*side+(.679-.461*high+swing)*us_up;
    let age = .47*c.age+.34*(1.-high)+.19*us_random(k+6u);
    let tone = .48*c.tone+.52*us_random(k+7u);
    let r = min(.174*f.r+.00097,.0101*reach);
    return bmb_Twig(f.p+.76*f.r*out,axis*reach,bow*reach,r,age,tone,k);
}

fn bmb_fork(c: bmb_Cane, b: bmb_Twig, rank: u32) -> bmb_Twig {
    let k = b.seed+137u*rank;
    let hand = select(-1.,1.,(rank+b.seed)%2u==0u);
    let s = f32(rank*2u+u32(us_random(k)<.47))/7.;
    let forward = normalize(vec3f(b.chord.x,0,b.chord.z));
    let side = cross(us_up,forward)*hand;
    let tilt = .14+.665*us_random(k+1u);
    let axis = normalize(.79*forward+side*(.553+.58*us_random(k+2u))+tilt*us_up);
    let reach = length(b.chord)*(.359+.279*us_random(k+3u));
    let gust = .119*sin(2.153*c.phase+4.*us_random(k+4u));
    let bow = .209*side+(.132+.58*us_random(k+5u)+gust)*us_up;
    return bmb_Twig(bmb_at(b,s),axis*reach,bow*reach,b.r*.517,b.age,b.tone,k);
}

fn bmb_twig(b: bmb_Twig, i: u32, steps: u32) -> UnderstoryVertex {
    let cell = i/6u;
    let uv = (vec2f(vec2u(cell%3u,cell/3u))+us_corner(i))/vec2f(3.,f32(steps));
    let s = uv.y;
    let v = b.chord+(1.-2.*s)*b.bow;
    let axis = normalize(v);
    let x = normalize(cross(us_up,axis));
    let a = us_dir(us_tau*fract(uv.x));
    let out = a.x*x+a.y*cross(axis,x);
    let p = bmb_at(b,s)+out*b.r*(1.-.753*s);
    let n = normalize(out+axis*(.753*b.r/length(v)));
    // Use the clear strip between culm collars for the fine twigs.
    return UnderstoryVertex(p,n,vec2f(uv.x,.207+.596*s),19.,b.age,b.tone);
}

fn bmb_blade(c: bmb_Cane, b: bmb_Twig, i: u32, steps: u32) -> UnderstoryVertex {
    let rank = i/60u;
    let k = b.seed+11u+21u*rank;
    let joint = f32(steps-4u+rank)/f32(steps);
    let v = b.chord+(1.-2.*joint)*b.bow;
    let along = normalize(vec3f(v.x,0,v.z));
    let hand = select(-1.,1.,(b.seed+rank)%2u==0u);
    let spread = hand*(.744+.542*us_random(k))*select(1.,.128,rank==4u);
    let pitch = .45*normalize(v).y+.56*(us_random(k+1u)-.38);
    let axis = normalize(along+spread*cross(us_up,along)+pitch*us_up);
    let gust = sin(2.72*c.phase-5.31*joint+2.84*us_random(k+2u));
    let roll = 1.077*(us_random(k+3u)-.5)+.212*gust;
    let side = normalize(cross(axis,us_up));
    let wing = side*cos(roll)+cross(axis,side)*sin(roll);
    let normal = cross(wing,axis);
    let cell = (i%60u)/6u;
    let uv = (vec2f(vec2u(cell%2u,cell/2u))+us_corner(i))/vec2f(2.,5.);
    let s = uv.y;
    let age = .674*b.age+.214*us_random(k+4u)+.112*(1.-joint);
    let tone = .686*b.tone+.314*us_random(k+5u);
    let span = (.087+.127*us_random(k+6u))*(.79+.043*c.height);
    let w = .059+.036*us_random(k+7u);
    let x = (2.*uv.x-1.)*w*(.012+(1.-s)*(.065+5.12*s*(1.-.549*s)));
    let fold = .211+.273*us_random(k+8u);
    let twist = .85*(us_random(k+9u)-.5)+.173*gust;
    let ridge = sqrt(x*x+.000063);
    let h = twist*x*s-fold*(ridge-.00794);
    let arch = .303+.244*us_random(k+10u);
    let drop = .107+.287*age+.082*gust;
    let lift = arch*s*(1.-s)-drop*s*s;
    let sky = us_up-axis*axis.y;
    let p = bmb_at(b,joint)+span*(axis*s+sky*lift+wing*x+normal*h);
    let dx = wing+normal*(twist*s-fold*x/ridge);
    let ds = axis+sky*(arch*(1.-2.*s)-2.*drop*s)+normal*(twist*x);
    let n = normalize(cross(dx,ds));
    return UnderstoryVertex(p,n,uv,20.,age,tone);
}

// Six branching sprays. The main twig has seven spans and each fork
// has five. Their last five rings each bear an alternating blade.
fn bmb_spray(c: bmb_Cane, i: u32) -> UnderstoryVertex {
    let main = bmb_primary(c,i/1206u);
    let j = i%1206u;
    if j<126u { return bmb_twig(main,j,7u); }
    if j<426u { return bmb_blade(c,main,j-126u,7u); }
    let b = bmb_fork(c,main,1u+(j-426u)/390u);
    let local = (j-426u)%390u;
    if local<90u { return bmb_twig(b,local,5u); }
    return bmb_blade(c,b,local-90u,5u);
}

// 16×360 culm vertices + 60 end caps + 2×384 sheaths + 6×1206 sprays.
fn river_bamboo_vertex(i: u32, seed: u32, base: vec3f, lean: vec2f, height: f32,
                       t: f32) -> UnderstoryVertex {
    let c = bmb_cane(seed,base,lean,height,t);
    if i<5820u { return bmb_culm(c,i); }
    if i<6588u { return bmb_sheath(c,i-5820u); }
    return bmb_spray(c,i-6588u);
}

// Thin pale wax just below the node, a narrow brown sheath scar and a
// lighter raised shoulder above it. Integrate each band in its own
// projected footprint. The cylindrical UV seam closes at integer cycles.
fn bmb_skin(uv: vec2f, age: f32, tone: f32, du: vec2f) -> UnderstoryLeaf {
    let u = uv.x;
    let v = uv.y;
    let waviness = .073*sin(4.1*v+7.*tone);
    let grain = us_stripe(41.*u+waviness+tone,.201,41.*du.x+.3*du.y);
    let vein = us_stripe(13.*u+.114*v+3.*tone,.186,13.*du.x+.114*du.y);
    let wash = us_stripe(3.*u-.32*v+age,.46,3.*du.x+.32*du.y);
    let shoulder = us_stripe(v-.024,.037,du.y);
    let scar = us_stripe(v+.009,.023,du.y);
    let chalk = us_stripe(v+.102,.132,du.y)*(.55+.45*wash);
    let green = mix(vec3f(.027,.076,.026),vec3f(.116,.182,.041),tone);
    let straw = smoothstep(.569,.966,age+.084*wash);
    let cane = mix(green,vec3f(.206,.137,.046),.841*straw);
    let streak = cane*(.864+.176*wash+.136*grain+.159*vein);
    let bloom = mix(streak,vec3f(.234,.278,.176),chalk*(.331-.193*age));
    let rim = mix(bloom,vec3f(.214,.202,.089),.69*shoulder);
    let body = mix(rim,vec3f(.043,.026,.009),.742*scar);
    let rough = .347+.097*age+.158*chalk+.108*scar+.044*grain;
    return UnderstoryLeaf(body,vec3f(0.),rough,vein);
}

fn bmb_green(uv: vec2f, age: f32, tone: f32, du: vec2f, back: bool) -> UnderstoryLeaf {
    let x = uv.x-.5;
    let s = uv.y;
    let rib = us_stripe(x,.061-.035*s,du.x);
    let thread = us_stripe(7.*x+.157*s,.154,7.*du.x+.157*du.y);
    let crossvein = us_stripe(26.*s-.31*abs(x),.125,26.*du.y+.31*du.x);
    let vein = rib+(1.-rib)*(.316*thread+.141*crossvein);
    let fresh = 1.-smoothstep(.104,.416,age);
    let dry = smoothstep(1.117,1.289,age+.313*s+.203*abs(x)+.071*thread);
    let blade = mix(vec3f(.025,.084,.017),vec3f(.109,.208,.051),tone);
    let green = mix(blade,vec3f(.164,.282,.057),fresh);
    let pigment = green*(.811+.215*s+.398*vein);
    let underside = mix(pigment,vec3f(.137,.205,.084),.292*f32(back));
    let body = mix(underside,vec3f(.286,.168,.042),dry);
    let through = vec3f(.071,.154,.025)*(.82+.281*s)*(1.-.56*vein)*(1.-.422*dry);
    return UnderstoryLeaf(body,through,.36+.127*age+.102*dry+.051*f32(back),vein);
}

fn bmb_paper(uv: vec2f, age: f32, tone: f32, du: vec2f, back: bool) -> UnderstoryLeaf {
    let s = uv.y;
    let fibre = us_stripe(21.*uv.x+.23*s+.46*tone,.213,21.*du.x+.23*du.y);
    let seam = us_stripe(6.*uv.x-.213*s+tone,.264,6.*du.x+.213*du.y);
    let edge = smoothstep(.77,1.,max(s,abs(uv.x*2.-1.)));
    let husk = mix(vec3f(.149,.086,.034),vec3f(.357,.227,.097),tone);
    let drying = smoothstep(.163,.584,age+.217*s);
    let skin = mix(vec3f(.112,.149,.046),husk,drying);
    let body = skin*(.816+.304*s+.273*fibre-.221*seam-.139*edge+.091*f32(back));
    let through = vec3f(.142,.071,.022)*(.431+.536*s)*(1.-.472*fibre);
    return UnderstoryLeaf(body,through,.496+.161*drying+.068*edge,fibre);
}

// Provide du = fwidth(uv) before switching on the flat kind. Both
// coefficients are fractions of linear incident light on each side.
fn river_bamboo_leaf(uv: vec2f, kind: u32, age: f32, tone: f32,
                     du: vec2f, underside: bool) -> UnderstoryLeaf {
    switch kind {
        case 19u: { return bmb_skin(uv,age,tone,du); }
        case 20u: { return bmb_green(uv,age,tone,du,underside); }
        default: { return bmb_paper(uv,age,tone,du,underside); }
    }
}

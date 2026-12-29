// Import understory.wgsl first. Two-sided triangle lists, +Y up. Size is
// nominal crown-to-tip reach in metres, including the petiole. Time in seconds.
// Families 0, 1 and 2 produce nest fern, taro and fan palm respectively.
// Kind is 6, 7 or 8 on the lamina and 9 on the shared stalks.
const EPIPHYTE_VERTICES = 3456u;

struct ep_Shoot {
    root: vec3f, radial: vec3f, outward: vec3f, span: f32, wall: f32,
    age: f32, tone: f32, breeze: f32, pitch_limit: f32, key: u32,
}
struct ep_Frame { p: vec3f, along: vec3f, across: vec3f, normal: vec3f }
struct ep_Stem { span: f32, pitch: f32, bend: f32, drift: f32, radius: f32 }

fn ep_shoot(rank: u32, count: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32) -> ep_Shoot {
    let k = seed + 1357u*(rank+1u);
    let a = (f32(rank)+.12+.76*us_random(k))/f32(count);
    let maturity = us_random(seed+17u)-.5;
    let age = clamp(a + 1.43*maturity*a*(1.-a),.025,.995);
    let wall = 1.-smoothstep(.29,.93,n.y);
    // Compress the spiral into the exposed half-space on a cliff. All
    // headings share the same frame, including the base of a young scroll.
    let outward = normalize(select(vec3f(0,0,1),vec3f(n.x,0,n.z),dot(n.xz,n.xz)>.0001));
    // Reserve the raw seed for the caller's horizontal root coordinate.
    let turns = us_random(seed+211u) + (us_spiral*f32(rank)+.48*(us_random(k+1u)-.5))/us_tau;
    let az = us_dir((fract(turns)-.5)*us_tau*(1.-.62*wall));
    let radial = outward*az.x + cross(us_up,outward)*az.y;
    // Under an overhang, a vertical young stalk would start inside the
    // rock. Limit its initial pitch by the tangent plane in this heading.
    let limit = select(1.547,atan2(max(.01,dot(n,radial)),max(.001,-n.y))-.055,n.y<0.);
    let span = size*(.58+.39*smoothstep(.018,.33,age))*(.852+.243*us_random(k+2u));
    let tone = .56*us_random(seed+3u)+.44*us_random(k+3u);
    let wind = .94*t + dot(root,vec3f(.91,.16,1.31));
    let breeze = .65*sin(wind) + .35*sin(2.3*wind+us_tau*us_random(k+4u));
    return ep_Shoot(root,radial,outward,span,wall,age,tone,breeze,limit,k);
}

fn ep_frame(p: vec3f, d: vec3f, w: vec3f, roll: f32) -> ep_Frame {
    let r = us_dir(roll);
    let axis = us_on_plane(w,d);
    let side = axis*r.x + cross(d,axis)*r.y;
    return ep_Frame(p,d,side,cross(d,side));
}

fn ep_spine(f: ep_Shoot, stalk: ep_Stem, s: f32, coil: f32, roll: f32) -> ep_Frame {
    let side = cross(us_up,f.radial);
    let start = min(stalk.pitch,f.pitch_limit);
    let q = us_arc(min(s,.75),start,stalk.bend)
            + us_arc(max(0.,s-.75),start-.75*stalk.bend,stalk.bend+coil);
    let slope = us_dir(start-stalk.bend*s-coil*max(0.,s-.75));
    let p = f.root + stalk.span*(q.x*f.radial + q.y*us_up + side*stalk.drift*s*s);
    let d = normalize(slope.x*f.radial + slope.y*us_up + side*(2.*s*stalk.drift));
    return ep_frame(p,d,side,roll);
}

fn ep_petiole(f: ep_Shoot, stalk: ep_Stem, i: u32, sides: u32) -> UnderstoryVertex {
    let c = us_corner(i);
    let s = (f32(i/(sides*6u))+c.y)/f32(24u/sides);
    let u = (f32((i/6u)%sides)+c.x)/f32(sides);
    let m = ep_spine(f,stalk,s,0.,0.);
    let r = us_dir(us_tau*fract(u));
    let normal = m.across*r.x + m.normal*r.y;
    let radius = stalk.radius*(1.-.58*s+.21*smoothstep(.82,1.,s));
    return UnderstoryVertex(m.p+radius*normal,normal,vec2f(u,s),9.,f.age,f.tone);
}

fn ep_blade_frame(f: ep_Shoot, stalk: ep_Stem, tilt: f32) -> ep_Frame {
    let root = ep_spine(f,stalk,1.,0.,0.).p;
    let heading = normalize(mix(f.radial,f.outward,.48*f.wall));
    let pitch = us_dir(tilt+.26*(us_random(f.key+8u)-.5)+.049*f.breeze);
    let roll = .79*(us_random(f.key+9u)-.5) + .08*f.breeze;
    return ep_frame(root,heading*pitch.x+us_up*pitch.y,cross(us_up,heading),roll);
}

// Bird's nest fern. Twelve corrugated straps, each with four strips and
// twelve longitudinal intervals. A wave that reaches one margin first
// turns the highlight before it reaches the opposite edge.
fn ep_nest(f: ep_Shoot, i: u32) -> UnderstoryVertex {
    let k = f.key;
    let young = 1.-smoothstep(.018,.245,f.age);
    let c = us_corner(5u-i%6u);
    let j = i/24u+u32(c.y);
    let uv = vec2f((f32((i/6u)%4u)+c.x)*.25,f32(j)/12.);
    let s = uv.y;
    let x = 2.*uv.x-1.;
    let stem = ep_Stem(f.span,1.49-.45*f.age-.23*f.wall+.24*(us_random(k+5u)-.5),
        .31+1.36*f.age+.37*us_random(k+6u),.134*(us_random(k+7u)-.5)+.041*f.breeze,0.);
    let roll = (.31+.51*s)*sin(3.24*s+us_tau*us_random(k+8u)) + .12*f.breeze*s*s;
    let m = ep_spine(f,stem,s,young*(5.3+5.6*us_random(k+9u)),roll);
    let profile = array<f32,13>(.044,.21,.436,.624,.809,.91,.984,1.,.884,.763,.597,.322,.017)[j];
    let wave = us_dir(s*(15.+6.7*us_random(k+10u)) + us_tau*f.tone + .92*x + .33*f.breeze);
    let bite = j==3u+u32(8.*us_random(k+11u)) && abs(x)>.9 &&
               x*(us_random(k+12u)-.5)>0. && us_random(k+13u)<.08+.66*f.age;
    // Preserve the outer strip during a tear, with a narrower mouth than
    // the distance from the margin to the first interior station.
    let rim = 1.+x*x*(.125*wave.x-select(0.,.32,bite));
    let width = (.087+.055*us_random(k+14u))*profile*(1.-.55*young*s);
    let fold = .12+.58*young+.12*(1.-s);
    let lip = .205+.21*wave.y;
    let rise = fold*abs(x)+lip*x*x-.322*x*x*x*x;
    let p = m.p + f.span*width*rim*(m.across*x+m.normal*rise);
    let dx = fold*sign(x)+2.*lip*x-1.288*x*x*x;
    let ds = width*(3.76*wave.x*x*x-.12*abs(x));
    let n = normalize(m.normal-m.across*dx-m.along*ds);
    return UnderstoryVertex(p,n,uv,6.,f.age,f.tone);
}

// A taro petiole enters through the shield, in front of the deep cleft.
// Double the sector count twice outwards. Eight hub triangles, 24 and 48
// transition triangles, 64 at the rim and 48 on the stalk make 192 per leaf.
fn ep_shield_node(i: u32) -> vec2u {
    if i<24u {
        return vec2u(4u*((i/3u+u32(i%3u==2u))%8u),u32(i%3u!=0u));
    }
    if i<240u {
        let second = i>=96u;
        let q = i-select(24u,96u,second);
        let step_u = select(2u,1u,second);
        let du = array<u32,9>(0,0,1,0,1,2,2,1,2)[q%9u];
        let dv = array<u32,9>(0,1,1,0,1,0,0,1,1)[q%9u];
        return vec2u(((2u*(q/9u)+du)*step_u)%32u,1u+u32(second)+dv);
    }
    let c = vec2u(us_corner(5u-i%6u));
    return vec2u(((i-240u)/6u+c.x)%32u,3u+c.y);
}

fn ep_taro(f: ep_Shoot, i: u32) -> UnderstoryVertex {
    let k = f.key;
    let stem = ep_Stem(f.span*(.555+.116*us_random(k+5u)),1.49-.24*f.age-.44*f.wall,
        .16+.67*f.age+.11*us_random(k+6u),.083*(us_random(k+7u)-.5)+.052*f.breeze,.014*f.span);
    if i<144u { return ep_petiole(f,stem,i,3u); }
    let m = ep_blade_frame(f,stem,.50-.89*f.age-.59*f.wall);
    let ij = ep_shield_node(i-144u);
    let j = min(ij.x,32u-ij.x);
    let s = array<f32,5>(0.,.22,.496,.793,1.)[ij.y];
    let rim = array<vec2f,17>(vec2f(0,.871),vec2f(.047,.724),vec2f(.119,.635),
        vec2f(.192,.575),vec2f(.255,.507),vec2f(.323,.416),vec2f(.379,.312),
        vec2f(.409,.196),vec2f(.435,.069),vec2f(.439,-.057),vec2f(.401,-.178),
        vec2f(.361,-.255),vec2f(.289,-.315),vec2f(.205,-.349),vec2f(.137,-.337),
        vec2f(.064,-.281),vec2f(0,-.106))[j];
    let direction = vec2f(select(1.,-1.,ij.x>16u)*rim.x,rim.y);
    let salt = k+91u+41u*ij.x;
    let bite = select(0.,.142,ij.y==4u && j>1u && j<16u && us_random(salt)<.05*f.age);
    let shrink = .967+.066*us_random(salt+1u)-bite;
    let q = s*direction*shrink + vec2f(.039,0.)*s*(1.-s)*sin(us_tau*f.tone);
    let roll = .44*(us_random(k+10u)-.5)+.17*f.breeze;
    let incline = .172+.218*f.age;
    let dip = exp(-26.*dot(q,q));
    let twist = roll*q.x*q.y;
    let edge = s*s*min(1.,3.*length(q))*(.071*(us_random(salt+2u)-.5) - .043*f.age);
    // Lift the shoulders around the recessed vein junction. Differentiate
    // the broad saddle to keep one smooth normal at the hub of all sectors.
    let h = .069*(1.-dip)-.216*q.x*q.x-(incline+.16*q.y)*q.y*q.y+twist+edge;
    let grad = 3.588*dip*q+vec2f(-.432*q.x,-(2.*incline+.48*q.y)*q.y)
               + roll*q.yx + q*(3.*edge/max(.005,dot(q,q)));
    let n = normalize(m.normal-m.across*grad.x-m.along*grad.y);
    let span = f.span*(.508+.155*us_random(k+11u));
    let p = m.p+span*(m.across*q.x+m.along*q.y+m.normal*h);
    let uv = vec2f(.5,.296)+vec2f(1.,.782)*q;
    return UnderstoryVertex(p,n,uv,7.,f.age,f.tone);
}

// Three fans. A four-sided stalk with six spans carries fourteen pleats,
// each with two wings and six intervals. Keep the inner pleats joined in
// world space. Vary the length, spread and curl only beyond each split.
fn ep_palm(f: ep_Shoot, i: u32) -> UnderstoryVertex {
    let k = f.key;
    let stem = ep_Stem(f.span*(.392+.106*us_random(k+5u)),1.43-.24*f.age-.47*f.wall,
        .28+.56*f.age+.13*us_random(k+6u),.138*(us_random(k+7u)-.5)+.044*f.breeze,.017*f.span);
    if i<144u { return ep_petiole(f,stem,i,4u); }
    let m = ep_blade_frame(f,stem,.86-1.04*f.age-.64*f.wall);
    let q = i-144u;
    let finger = q/72u;
    let salt = k+17u+37u*finger;
    let c = us_corner(5u-q%6u);
    let x = f32((q/6u)%2u)+c.x-1.;
    let j = (q/12u)%6u+u32(c.y);
    let s = array<f32,7>(0.,.194,.34,.521,.726,.884,1.)[j];
    let split = smoothstep(.281+.245*us_random(salt),.925,s);
    let aperture = 2.18+.78*f.age-.39*f.wall+.31*(us_random(k+10u)-.5);
    let width = mix(1.-split*(.13+.18*us_random(salt+1u)),.056,smoothstep(.838,1.,s));
    let az = (f32(finger)+.5+.5*x*width)/14.-.5;
    let angle = aperture*az + split*.034*(us_random(salt+2u)-.5);
    let axis = us_dir(angle);
    let along = m.along*axis.x + m.across*axis.y;
    let across = m.across*axis.x - m.along*axis.y;
    let broken = select(0.,.151,us_random(salt+3u)<.16*f.age);
    let loss = .117*us_random(salt+4u)+broken;
    let radius = s*(1.-.749*az*az)*(1.-loss*split);
    let crease = .64-.29*f.age;
    let rib = (1.-abs(x))*crease*aperture/28.;
    let twist = .218*(us_random(k+11u)-.5)+.076*f.breeze;
    let sag = .091+.271*f.age+.079*us_random(k+12u);
    let curl = (us_random(salt+5u)-.5)*.134*split*split;
    let height = radius*(rib+twist*az-sag*radius*(.46+.54*radius)+curl);
    let span = f.span*(.57+.101*us_random(k+13u));
    let p = m.p+span*(along*radius+m.normal*height);
    let slope = rib+twist*az-sag*radius*(.92+1.62*radius)+3.*curl;
    let n = normalize(m.normal-slope*along+(crease*x-twist/aperture)*across);
    let uv = vec2f(.5+.5*x,s);
    return UnderstoryVertex(p,n,uv,8.,f.age,.932*f.tone+.068*us_random(salt+6u));
}

fn epiphyte_vertex(i: u32, family: u32, seed: u32, root: vec3f, n: vec3f, size: f32,
                   t: f32) -> UnderstoryVertex {
    switch family {
        case 0u: { return ep_nest(ep_shoot(i/288u,12u,seed,root,n,size,t),i%288u); }
        case 1u: { return ep_taro(ep_shoot(i/576u,6u,seed,root,n,size,t),i%576u); }
        default: { return ep_palm(ep_shoot(i/1152u,3u,seed,root,n,size,t),i%1152u); }
    }
}

// Linear diffuse fractions. A vein can catch front light and occlude rear
// light on the same blade. Keep both colours independent of exposure.
fn ep_lamina(color: vec3f, vein: f32, dry: f32, depth_mm: f32, rough: f32,
             unresolved: f32) -> UnderstoryLeaf {
    let straw = vec3f(.279,.153,.041)*(.88+.47*vein);
    let albedo = mix(color,straw,dry);
    let sigma = mix(vec3f(7.35,4.08,11.56),vec3f(4.28,7.22,12.04),dry);
    let transmission = .54*exp(-sigma*(depth_mm+.315*vein+.097*dry));
    let surface = rough+.182*dry+.038*vein;
    let roughness = sqrt(sqrt(surface*surface*surface*surface+.013*unresolved));
    return UnderstoryLeaf(albedo,transmission,roughness,vein);
}

fn ep_nest_leaf(uv: vec2f, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    let x = uv.x*2.-1.;
    let r = abs(x);
    let s = uv.y;
    let rank = 23.+14.*tone;
    let side = s-.113*r*(1.-.47*s);
    let phase = rank*side+.34*x+.142*sin(12.*s+3.*tone);
    let cycles = (2.*rank+4.)*fp;
    let lateral = us_stripe(phase,.085,cycles);
    let forks = us_stripe(phase-.38*smoothstep(.21,.90,r),.062,cycles+8.*fp);
    let mid = us_stripe(.5*x,.052-.031*s,fp/.22);
    let vein = mid + (1.-mid)*(.47*lateral+.27*forks);
    let wash = us_stripe(3.51*s+.31*x+3.*tone,.46,6.4*fp);
    let dry = smoothstep(1.17,1.41,age+.39*s+.18*r+.064*wash+.12*(tone-.5));
    let mature = mix(vec3f(.015,.061,.018),vec3f(.087,.214,.033),tone);
    let green = mix(vec3f(.157,.298,.044),mature,smoothstep(.04,.58,age));
    let blade = green*(.77+.19*s+.16*wash+.27*vein);
    let rib = mix(vec3f(.054,.029,.012),vec3f(.272,.316,.076),smoothstep(.14,.90,s));
    return ep_lamina(mix(blade,rib,.88*mid),vein,dry,.265-.08*s+.063*age,
                     .293+.119*age,smoothstep(.14,.98,cycles));
}

fn ep_taro_leaf(uv: vec2f, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    // Recover the plane of the shield before it cupped. Every radial vein
    // starts at the petiole. Oblique branches continue along the midrib.
    let q = (uv-vec2f(.5,.296))/vec2f(1.,.782);
    let r = length(q);
    let x = abs(q.x);
    let angle = atan2(x+.00001,q.y);
    let phase = angle*(11./us_tau)+q.x*.412+.14*sin(7.*r+tone*4.);
    let spoke = us_stripe(phase,.066,9.*fp/max(.019,r));
    let y = q.y-.60*x+.18*x*x;
    let lateral = us_stripe(8.53*y+.12*sin(10.*q.y),.081,36.*fp);
    let mid = us_stripe(q.x,.021-.013*q.y,fp/.22);
    let front = smoothstep(-.05,.13,q.y);
    let hub = (1.-smoothstep(.011,.067,r))*(1.-smoothstep(.017,.079,fp));
    let branch = mix(.83*spoke,max(.61*spoke,.74*lateral),front);
    let vein = max(hub,max(branch,mid*front));
    let wash = us_stripe(2.51*q.y+2.*x+tone,.434,13.*fp);
    let cells = us_stripe(21.*x-4.4*q.y+tone,.22,101.*fp);
    let rim = length(q*vec2f(1.,select(1.14,.543,q.y>0.)));
    let dry = smoothstep(1.207,1.398,age+.72*rim+.10*wash);
    let deep = mix(vec3f(.012,.056,.027),vec3f(.069,.182,.045),tone);
    let green = mix(vec3f(.114,.241,.051),deep,smoothstep(.02,.47,age));
    let blade = green*(.84+.177*wash+.11*cells+.157*rim);
    let color = mix(blade,vec3f(.256,.323,.117),.52*vein);
    return ep_lamina(color,vein,dry,.284+.061*age-.086*rim,
                     .264+.103*age,smoothstep(.008,.068,fp));
}

fn ep_palm_leaf(uv: vec2f, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    let x = uv.x-.5;
    let s = uv.y;
    let across = fp/.22;
    let rib = us_stripe(x,.081-.041*s,across);
    let grain = us_stripe(7.*x+.24*s+tone,.144,7.*across+.27*fp);
    let strand = us_stripe(2.3*x+.26*tone-.115*s,.39,2.3*across+.12*fp);
    let vein = rib + .35*grain*(1.-rib);
    // A whole older fan can turn straw below a green one. Individual
    // fingers begin drying at the exposed ends of the parallel fibres.
    let dry = smoothstep(.957,1.164,age+.47*(tone-.5)+.162*s+.046*strand);
    let green = mix(vec3f(.018,.068,.031),vec3f(.126,.236,.053),tone);
    let blade = mix(vec3f(.147,.277,.056),green,smoothstep(.03,.50,age));
    let color = blade*(.77+.16*s+.136*strand+.35*vein);
    return ep_lamina(color,vein,dry,.231+.064*age-.059*s,
                     .327+.129*age,smoothstep(.12,1.,7.*across));
}

fn ep_stem_skin(uv: vec2f, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    let fiber = us_stripe(11.*uv.x,.221,11.*fp/.22);
    let base = mix(vec3f(.094,.149,.031),vec3f(.068,.044,.023),age);
    let head = mix(vec3f(.107,.188,.036),vec3f(.221,.254,.058),tone);
    let color = mix(base,head,smoothstep(.04,1.,uv.y))*(.76+.32*fiber);
    return UnderstoryLeaf(color,vec3f(.011,.023,.003)*uv.y,.52,fiber);
}

// Same footprint as understory_leaf, max(fwidth(uv.y),.22*fwidth(uv.x)).
fn epiphyte_leaf(uv: vec2f, kind: f32, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    switch u32(round(kind)) {
        case 6u: { return ep_nest_leaf(uv,age,tone,fp); }
        case 7u: { return ep_taro_leaf(uv,age,tone,fp); }
        case 8u: { return ep_palm_leaf(uv,age,tone,fp); }
        default: { return ep_stem_skin(uv,age,tone,fp); }
    }
}

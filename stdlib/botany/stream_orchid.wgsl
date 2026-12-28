// A small rock orchid, metres, +Y up, two-sided triangles. Include
// understory.wgsl first. The scape follows the opening above its support.
// size .20–.40 m, outward unit n, t in seconds. Keep all passes in phase.
// Stems use understory kind 1. Kinds 12..16 use stream_orchid_leaf with
// du = fwidth(uv) and the same underside flag as understory_leaf.
const SO_VERTICES = 6912u;

// A curved axis with its ends specified exactly, shared by a stalk and
// every organ attached to it. The bend at the midpoint is bow / 4.
struct so_Arc { base: vec3f, chord: vec3f, bow: vec3f }
fn so_at(a: so_Arc, s: f32) -> vec3f {
    return a.base+s*(a.chord+(1.-s)*a.bow);
}

fn so_grid(i: u32, cols: u32, rows: u32) -> vec2f {
    let cell = i/6u;
    return (vec2f(vec2u(cell%cols,cell/cols))+us_corner(i))/vec2f(f32(cols),f32(rows));
}

// Rotation around a curved centreline. Its binormal stays fixed, so the
// seam cannot twist at the crest of a drooping bud. dr and ds are taken
// with respect to the same chart coordinate, including at the poles.
fn so_ring(a: so_Arc, uv: vec2f, r: f32, dr: f32, ds: f32,
           kind: f32, age: f32, tone: f32) -> UnderstoryVertex {
    let v = a.chord+(1.-2.*uv.y)*a.bow;
    let axis = normalize(v);
    var side = cross(a.chord,a.bow);
    if dot(side,side)<1.e-17 {
        side = cross(axis,select(us_up,vec3f(1,0,0),abs(axis.y)>.84));
    }
    side = normalize(side);
    let u = us_dir(us_tau*fract(uv.x));
    let radial = side*u.x+cross(axis,side)*u.y;
    let p = so_at(a,uv.y)+r*radial;
    // The outside of a bend travels farther than its centreline.
    let speed = length(v)+2.*r*dot(a.bow,radial)/length(v);
    let n = normalize(radial*(ds*speed)-axis*dr);
    return UnderstoryVertex(p,n,uv,kind,age,tone);
}

fn so_stem(a: so_Arc, uv: vec2f, radius: f32, taper: f32, tone: f32) -> UnderstoryVertex {
    return so_ring(a,uv,radius*(1.-uv.y*taper),-radius*taper,1.,1.,.38,tone);
}

// Six sectors. Two triangular caps together cost one ordinary strip.
// Closed ends matter on the anther and terminal buds in profile.
fn so_oval(a: so_Arc, i: u32, rows: u32, radius: f32, flare: f32,
           kind: f32, age: f32, tone: f32) -> UnderstoryVertex {
    let last = rows*36u-18u;
    var uv: vec2f;
    if i<18u || i>=last {
        let top = i>=last;
        let sector = (i-select(0u,last,top))/3u;
        let v = i%3u;
        if v==select(0u,2u,top) {
            return so_ring(a,vec2f((f32(sector)+.5)/6.,f32(top)),0.,select(1.,-1.,top),
                           0.,kind,age,tone);
        }
        uv = vec2f((f32(sector)+f32(v==1u))/6.,f32(select(1u,rows,top))/f32(rows+1u));
    } else {
        let cell = (i-18u)/6u;
        uv = (vec2f(vec2u(cell%6u,1u+cell/6u))+us_corner(i))/vec2f(6.,f32(rows+1u));
    }
    let angle = us_dir(.5*us_tau*uv.y);
    let s = .5-.5*angle.x;
    let w = 1.-flare*angle.x;
    let dr = radius*(w*angle.x+flare*angle.y*angle.y);
    return so_ring(a,vec2f(uv.x,s),radius*w*angle.y,dr,.5*angle.y,kind,age,tone);
}

struct so_Plant {
    bulb: so_Arc, spike: so_Arc, forward: vec3f, side: vec3f, support: vec3f,
    size: f32, radius: f32, tone: f32, breeze: f32, seed: u32,
}

fn so_plant(k: u32, p: vec3f, n: vec3f, size: f32, t: f32) -> so_Plant {
    let lean = vec3f(n.x,0,n.z);
    var yaw = us_tau*us_random(k);
    if dot(lean,lean)>.025 { yaw = atan2(n.x,n.z)+1.32*(us_random(k)-.5); }
    let forward = vec3f(sin(yaw),0,cos(yaw));
    let side = cross(us_up,forward)*select(-1.,1.,us_random(k+1u)>.5);
    let phase = 1.57*t+dot(p,vec3f(.64,-.27,1.35));
    let wind = .63*sin(phase)+.37*sin(2.41*phase+6.*us_random(k+2u));
    let bulb = so_Arc(p-.011*size*n,.123*size*normalize(n+.81*us_up+.11*forward),
                      .021*size*forward);
    let tip = (.317+.154*us_random(k+3u))*forward+(.616+.126*us_random(k+4u))*us_up
              +(.118+.192*us_random(k+5u))*side;
    let bow = (.312+.191*us_random(k+6u))*us_up-.169*forward-.151*side;
    // The wind displacement is quadratic. The lower joints stay anchored.
    let sway = .032*wind*side;
    let spike = so_Arc(so_at(bulb,.71),size*(tip+sway),size*(bow-sway));
    let radius = (.0114+.088*size)*(.949+.107*us_random(k+7u));
    return so_Plant(bulb,spike,forward,side,n,size,radius,us_random(k+8u),wind,k);
}

// A leaf is a graph over its own tangent plane. Vary the outline
// independently of the normal field, even at a very narrow tip.
fn so_leaf(f: so_Plant, i: u32) -> UnderstoryVertex {
    let rank = i/216u;
    let k = f.seed+101u+rank*31u;
    let uv = so_grid(i%216u,4u,9u);
    let s = uv.y;
    let age = (f32(rank)+us_random(k))*.20;
    let hand = select(-1.,1.,rank%2u==0u);
    let depart = .16+.66*us_random(k+1u);
    let axis = normalize(.39*f.support+(.67-.98*age)*us_up+depart*f.forward+
                         hand*(.46+.37*us_random(k+2u))*f.side);
    let across = normalize(cross(axis,us_up));
    let top = cross(across,axis);
    let span = f.size*(.35+.217*us_random(k+3u))*(.72+.28*smoothstep(.06,.41,age));
    let wide = .106+.072*us_random(k+4u);
    let w = wide*(.022+(1.-s)*(.161+4.54*s*(1.-.39*s)));
    let x = w*(2.*uv.x-1.);
    let fold = .29+.26*us_random(k+5u);
    let twist = .83*(us_random(k+6u)-.5)+.084*f.breeze;
    let arch = .36+.29*us_random(k+7u);
    let drop = .044+.14*age+.042*f.breeze;
    let ridge = sqrt(x*x+.000041);
    let h = arch*s*(1.-s)-drop*s*s+fold*(ridge-.0064)+twist*x*s;
    let slope = vec2f(fold*x/ridge+twist*s,arch*(1.-2.*s)-2.*drop*s+twist*x);
    let p = so_at(f.bulb,.91-.4*age)+span*(axis*s+across*x+top*h);
    let n = normalize(top-across*slope.x-axis*slope.y);
    return UnderstoryVertex(p,n,uv,12.,age,.53*f.tone+.47*us_random(k+8u));
}

// Four blossoms share one stem. Opening proceeds from the base toward
// the tip. Gravity keeps each lower lip below its column on both walls.
struct so_Bloom {
    heart: vec3f, face: vec3f, up: vec3f, right: vec3f,
    radius: f32, age: f32, tone: f32, opening: f32, seed: u32,
}

fn so_tepal(b: so_Bloom, i: u32) -> UnderstoryVertex {
    let organ = i/144u;
    let k = b.seed+61u+17u*organ;
    let uv = so_grid(i%144u,4u,6u);
    let s = uv.y;
    // Three narrower outer sepals and two spreading inner petals.
    let inner = organ>=3u;
    let angle = array<f32,5>(0.,-2.413,2.413,-1.194,1.194)[organ]+.181*(us_random(k)-.5);
    let across = b.right*cos(angle)-b.up*sin(angle);
    let ray = b.up*cos(angle)+b.right*sin(angle);
    let tilt = (1.-b.opening)*1.098-.115*smoothstep(.73,.9,b.age)+.108*(us_random(k+1u)-.5);
    let axis = ray*cos(tilt)+b.face*sin(tilt);
    let normal = b.face*cos(tilt)-ray*sin(tilt);
    let length_m = b.radius*(.954+.101*us_random(k+2u))*select(.916,1.,inner);
    let wide = select(.345,.581,inner)*(.81+.19*b.opening)*(.941+.148*us_random(k+3u));
    let width = .033+wide*s*(2.-s)*(1.-select(.864,.404,inner)*s*s*s);
    let skew = .131*(us_random(k+4u)-.5);
    let x = width*(2.*uv.x-1.)+skew*s*s;
    // A very shallow cleft in the rounded wing tips. Use absolute x
    // rather than chart U so the tapered final strip cannot fold over.
    let dent = select(0.,.068*exp(-53.*x*x),inner);
    let y = s-s*s*(.847*x*x+dent);
    let tip = select(-.146,.141,inner)+.117*(us_random(k+5u)-.5);
    let arch = select(.247,.477,inner)+.123*(us_random(k+6u)-.5);
    let twist = .375*(us_random(k+7u)-.5);
    let wave = 13.4*y+.91*x+4.17*us_random(k+8u);
    let cup = .341+.078*sin(wave);
    let z = y*(tip+arch*(1.-y))+x*(cup*x+twist*y);
    let ripple = .078*x*x*cos(wave);
    let dx = 2.*cup*x+twist*y+.91*ripple;
    let dy = tip+arch*(1.-2.*y)+twist*x+13.4*ripple;
    let p = b.heart+length_m*(across*x+axis*y+normal*z);
    let n = normalize(normal-across*dx-axis*dy);
    let tone = .76*b.tone+.146*us_random(k+9u)+select(.0,.094,inner);
    return UnderstoryVertex(p,n,uv,13.,b.age,tone);
}

// The labellum first projects toward the opening, curls up at the sides
// around the column and then turns down into a divided landing lip.
fn so_lip(b: so_Bloom, i: u32) -> UnderstoryVertex {
    let uv = so_grid(i,6u,6u);
    let s = uv.y;
    let upper = s-.288;
    let lower = s-.834;
    let width = .051+.121*s+.177*exp(-52.*upper*upper)+.197*exp(-88.*lower*lower);
    let x = (2.*uv.x-1.)*width;
    let y = s*(1.-.784*x*x-.111*exp(-93.*x*x));
    let z = .024+y*(1.008-.52*y)-.165*y*y*y*y+(1.73-1.94*y)*x*x;
    let dx = (3.46-3.88*y)*x;
    let dy = 1.008-1.04*y-.66*y*y*y-1.94*x*x;
    let reach = .34+.352*b.opening;
    let p = b.heart+b.radius*(-x*b.right-reach*y*b.up+z*b.face);
    let n = normalize(b.face+b.right*dx+b.up*(dy/reach));
    return UnderstoryVertex(p,n,uv,14.,b.age,b.tone);
}

fn so_blossom(f: so_Plant, i: u32) -> UnderstoryVertex {
    let rank = i/1176u;
    let j = i%1176u;
    let k = f.seed+997u+251u*rank;
    let hand = select(-1.,1.,rank%2u==0u);
    let node = (array<f32,4>(5.,8.,11.,14.)[rank]+
                f32(rank<3u && us_random(k+9u)<.67))/16.;
    let rise = -.078+.064*f32(rank)+.043*(us_random(k)-.5);
    let depart = (.113+.076*us_random(k+1u))*hand;
    let reach = .092+.086*us_random(k+2u);
    let stem = so_Arc(so_at(f.spike,node),
                      f.size*(depart*f.side+reach*f.forward+rise*us_up),
                      f.size*(.062*hand*f.side-.071*f.forward-.083*us_up));
    if j<96u { return so_stem(stem,so_grid(j,4u,4u),.00405*f.size,.227,f.tone); }

    let age = .891-.175*f32(rank)-.185*us_random(f.seed+9u)+.13*(us_random(k+3u)-.5);
    let opening = smoothstep(.078,.469,age);
    let radius = f.radius*(.854+.134*opening)*(.942+.14*us_random(k+4u));
    let tilt = .138+.443*(us_random(k+5u)-.5)+.34*rise;
    let face = normalize(f.forward+(.403*hand+.472*(us_random(k+6u)-.5))*f.side+tilt*us_up);
    let roll = .66*(us_random(k+7u)-.5)+.097*f.breeze;
    let across = normalize(cross(us_up,face));
    let right = across*cos(roll)+cross(face,across)*sin(roll);
    let up = cross(face,right);
    let tone = .64*f.tone+.36*us_random(k+8u);
    let b = so_Bloom(so_at(stem,1.),face,up,right,radius,age,tone,opening,k);
    if j<816u { return so_tepal(b,j-96u); }
    if j<1032u { return so_lip(b,j-816u); }
    let column = so_Arc(b.heart,radius*(.451*face+.091*up),radius*.429*up);
    return so_oval(column,j-1032u,4u,.113*radius,.244,15.,age,tone);
}

// The side bud and the younger terminal bud lean away from the last
// flower. The end tangent of the stalk leads into the closed calyx.
fn so_bud(f: so_Plant, i: u32) -> UnderstoryVertex {
    let last = i>=252u;
    let j = i%252u;
    let k = f.seed+6301u+u32(last)*43u;
    let side = select(.116,.237,last)+.064*us_random(k);
    let rise = select(.094,-.037,last)+.048*us_random(k+1u);
    let front = .17*(us_random(k+2u)-.46);
    let stem = so_Arc(so_at(f.spike,select(.9375,1.,last)),
                      f.size*(side*f.side+rise*us_up+front*f.forward),
                      f.size*(.277*us_up+.048*f.side));
    if j<72u { return so_stem(stem,so_grid(j,3u,4u),.00334*f.size,.243,f.tone); }
    let age = select(.66,.23,last)+.163*us_random(k+3u);
    let length_m = f.radius*(.586+.414*age);
    let axis = normalize(stem.chord-stem.bow);
    let bud = so_Arc(so_at(stem,1.),length_m*axis,length_m*.161*us_up);
    return so_oval(bud,j-72u,5u,.268*length_m,.139,16.,age,f.tone);
}

// 144 bulb + 5×216 leaves + 480 scape + 4×1176 flowers + 2×252 buds.
// All roots of pedicels coincide with drawn rings on the 16-span scape.
fn stream_orchid_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32,
                        t: f32) -> UnderstoryVertex {
    let f = so_plant(seed,root,n,size,t);
    if i<144u { return so_oval(f.bulb,i,4u,.039*size,-.136,1.,.52,f.tone); }
    if i<1224u { return so_leaf(f,i-144u); }
    if i<1704u { return so_stem(f.spike,so_grid(i-1224u,5u,16u),.0078*size,.574,f.tone); }
    if i<6408u { return so_blossom(f,i-1704u); }
    return so_bud(f,i-6408u);
}

// Linear reflectance and transmission, lit independently on the two
// sides. Filter small patterns in UV space before applying pigment.
fn so_foliage(uv: vec2f, age: f32, tone: f32, du: vec2f, back: bool) -> UnderstoryLeaf {
    let x = uv.x-.5;
    let s = uv.y;
    let rib = us_stripe(x,.063-.038*s,du.x);
    let strand = us_stripe(10.5*x+.16*s,.138,10.5*du.x+.16*du.y);
    let vein = rib+.38*(1.-rib)*strand;
    let green = mix(vec3f(.019,.073,.024),vec3f(.061,.154,.044),tone);
    let fresh = mix(vec3f(.106,.216,.036),green,smoothstep(.03,.57,age));
    let dry = smoothstep(1.17,1.39,age+.39*s+.083*abs(x));
    let face = fresh*(.802+.24*s+.26*vein);
    let surface = mix(face,vec3f(.124,.171,.074),.257*f32(back));
    let body = mix(surface,vec3f(.179,.091,.029),dry);
    let through = vec3f(.034,.094,.018)*(1.-.57*vein)*(1.-.41*dry);
    return UnderstoryLeaf(body,through,.317+.088*age+.087*f32(back)+.18*dry,vein);
}

fn so_pink(uv: vec2f, age: f32, tone: f32, du: vec2f, back: bool) -> UnderstoryLeaf {
    let x = uv.x-.5;
    let s = uv.y;
    let phase = x*(4.72+.94*s)+.072*sin(8.*s+4.*tone);
    let ridge = us_stripe(phase,.174,5.66*du.x+1.05*du.y);
    let split = smoothstep(.25,.76,s);
    let fork = us_stripe(phase-.5*split,.125,5.66*du.x+2.53*du.y);
    let vein = (.86-.32*split)*ridge+.41*split*fork;
    let flush = smoothstep(.024,.81,s+.34*abs(x));
    let fade = smoothstep(.617,.929,age);
    let outer = mix(vec3f(.569,.132,.249),vec3f(.739,.362,.469),.61*tone+.39*fade);
    let rose = mix(vec3f(.408,.049,.144),outer,.371+.629*flush);
    let edge = smoothstep(.78,1.02,s+.18*abs(x));
    let silk = mix(rose,vec3f(.741,.462,.533),.428*edge+.142*f32(back));
    let body = silk*(vec3f(1.)-vein*vec3f(.046,.224,.124));
    let through = vec3f(.183,.061,.112)*(.733+.31*flush)*(1.-.44*vein);
    return UnderstoryLeaf(body,through,.447+.088*edge+.024*fade,vein);
}

fn so_throat(uv: vec2f, tone: f32, du: vec2f, back: bool) -> UnderstoryLeaf {
    let x = abs(uv.x-.5)*2.;
    let s = uv.y;
    let throat = 1.-smoothstep(.227,.708,s+.174*x);
    let amber = mix(vec3f(.705,.307,.021),vec3f(.719,.524,.223),smoothstep(.11,.73,x));
    let red = mix(vec3f(.288,.013,.059),vec3f(.531,.052,.149),tone);
    let rim = smoothstep(.758,1.,max(s,x));
    let lip = mix(red,vec3f(.662,.182,.257),.67*rim+.16*f32(back));
    let a = us_stripe(2.4*x+.76*s+.23*tone,.34,4.8*du.x+.76*du.y);
    let b = us_stripe(5.66*s-.74*x+.31*tone,.371,5.66*du.y+1.48*du.x);
    let freckles = a*b*(1.-rim);
    let body = mix(mix(lip,amber,throat),vec3f(.121,.006,.032),.91*freckles);
    let through = mix(vec3f(.141,.017,.032),vec3f(.139,.074,.011),throat);
    return UnderstoryLeaf(body,through*(1.-.64*freckles),.413+.115*throat,freckles);
}

fn so_anther(uv: vec2f, du: vec2f) -> UnderstoryLeaf {
    let cap = smoothstep(.55,.801,uv.y);
    let gold = vec3f(.739,.419,.064);
    let cream = vec3f(.702,.541,.363);
    let lobes = us_stripe(2.*uv.x,.317,2.*du.x);
    let body = mix(cream,gold,cap)*(.917+.083*lobes);
    return UnderstoryLeaf(body,vec3f(.062,.042,.017),.361,lobes);
}

fn so_calyx(uv: vec2f, age: f32, tone: f32, du: vec2f) -> UnderstoryLeaf {
    let s = uv.y;
    let seam = us_stripe(3.*uv.x+.162*s,.179,3.*du.x+.162*du.y);
    let blush = smoothstep(.21,.94,s+.457*age-.188*seam);
    let green = mix(vec3f(.083,.119,.034),vec3f(.181,.228,.057),tone);
    let pink = mix(vec3f(.321,.064,.119),vec3f(.535,.191,.248),age);
    let body = mix(green,pink,blush)*(1.-.132*seam);
    return UnderstoryLeaf(body,vec3f(.033,.016,.009),.381+.055*age,seam);
}

fn stream_orchid_leaf(uv: vec2f, kind: u32, age: f32, tone: f32,
                      du: vec2f, underside: bool) -> UnderstoryLeaf {
    switch kind {
        case 12u: { return so_foliage(uv,age,tone,du,underside); }
        case 13u: { return so_pink(uv,age,tone,du,underside); }
        case 14u: { return so_throat(uv,tone,du,underside); }
        case 15u: { return so_anther(uv,du); }
        default: { return so_calyx(uv,age,tone,du); }
    }
}

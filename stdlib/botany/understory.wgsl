// Two-sided triangle lists in metres, +Y up. Pass an outward unit normal.
// Keep seed, root, size and time (seconds) identical in beauty and depth passes.
// Each plant has a fixed cost. Keep whole plants when thinning a distant patch.
struct UnderstoryVertex {
    p: vec3f, n: vec3f, uv: vec2f, kind: f32, age: f32, tone: f32,
}
struct UnderstoryLeaf {
    albedo: vec3f, transmission: vec3f, rough: f32, vein: f32,
}
const US_FERN_VERTICES = 62208u;
const US_BRYOPHYTE_VERTICES = 252u;

const us_tau = 6.28318530718;
const us_up = vec3f(0., 1., 0.);
const us_spiral = 2.39996323;

fn us_random(seed: u32) -> f32 {
    var x = seed * 747796405u + 2891336453u;
    x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
    return f32(((x >> 22u) ^ x) >> 8u) * (1. / 16777216.);
}

fn us_corner(i: u32) -> vec2f {
    return array<vec2f, 6>(vec2f(0,0), vec2f(1,0), vec2f(1,1),
                           vec2f(0,0), vec2f(1,1), vec2f(0,1))[i % 6u];
}

fn us_dir(theta: f32) -> vec2f {
    return vec2f(cos(theta), sin(theta));
}

fn us_on_plane(v: vec3f, n: vec3f) -> vec3f {
    return normalize(v - n*dot(n,v));
}

// Each successive frond opens further from the rhizome. Local gravity is
// vertical even on a wall. Deflect inward headings along an inclined face.
struct us_Frond {
    root: vec3f, radial: vec3f, drift: vec3f, span: f32, elevation: f32,
    bend: f32, coil: f32, roll: f32, wind: f32, age: f32, tone: f32, key: u32,
}
fn us_frond(rank: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32) -> us_Frond {
    let k = seed + 1777u * (rank + 1u);
    let age = (f32(rank) + .18 + .62*us_random(k)) / 12.;
    let az = us_tau*us_random(seed) + us_spiral*f32(rank) + .39*(us_random(k+1u)-.5);
    let d = us_dir(az);
    let wall = 1. - smoothstep(.14,.83,n.y);
    let outwards = n.xz * inverseSqrt(max(.00001,dot(n.xz,n.xz)));
    let inward = max(0.,-dot(d,outwards));
    let lateral = vec2f(-outwards.y, outwards.x);
    let sidestep = select(-1.,1.,dot(lateral,d) >= 0.);
    let steer = outwards*(.27+1.22*inward) + lateral*(.43*inward*sidestep);
    let aim = normalize(d + wall*steer);
    let radial = vec3f(aim.x,0.,aim.y);
    let span = size*(.48+.46*smoothstep(.025,.32,age))*(.84+.19*us_random(k+2u));
    let elevation = 1.48 - .58*age + .18*(us_random(k+3u)-.5) - .22*wall;
    let bend = .46 + 1.07*age + .30*(us_random(k+4u)-.5);
    let coil = (1.-smoothstep(.02,.19,age))*(9.+5.*us_random(k+5u));
    let roll = us_tau*us_random(k+6u);
    let wind = .87*t + dot(root.xz,vec2f(.91,1.31));
    let gust = .028*sin(wind) + .009*sin(1.67*wind+roll);
    let drift = vec3f(.84,.06,-.37)*gust + cross(us_up,radial)*(.097*(us_random(k+7u)-.5));
    let tone = .60*us_random(k+8u) + .40*us_random(seed+13u);
    return us_Frond(root,radial,drift,span,elevation,bend,coil,roll,wind,age,tone,k);
}

// Integral of a unit tangent whose angle decreases uniformly over length s.
fn us_arc(s: f32, start: f32, curvature: f32) -> vec2f {
    let a = start - curvature*s;
    return vec2f(sin(start)-sin(a), cos(a)-cos(start)) / curvature;
}
struct us_Ring { p: vec3f, d: vec3f, wing: vec3f, radius: f32 }
fn us_node(f: us_Frond, node: u32) -> us_Ring {
    let s = f32(node) / 28.;
    // A curled crozier opens from the base. The two arcs share a tangent.
    let turn = f.elevation - f.bend*.625;
    let end = max(0., s-.625);
    let q = us_arc(min(.625,s), f.elevation, f.bend) + us_arc(end,turn,f.bend+f.coil);
    let h = us_dir(f.elevation - f.bend*s - f.coil*end);
    let p = f.root + f.span*(q.x*f.radial + q.y*us_up + s*s*f.drift);
    let d = normalize(h.x*f.radial + h.y*us_up + (2.*s)*f.drift);
    let a = us_on_plane(cross(us_up,f.radial),d);
    let r = us_dir(.43*sin(f.roll + 3.73*s) + .14*sin(8.2*s + f.roll*1.81));
    let wing = a*r.x + cross(d,a)*r.y;
    let radius = f.span * (.0052-.00449*s);
    return us_Ring(p,d,wing,radius);
}

fn us_rachis(f: us_Frond, i: u32) -> UnderstoryVertex {
    let c = us_corner(i);
    let node = i / 24u + u32(c.y);
    let side = f32((i/6u) % 4u) + c.x;
    let a = us_node(f,node);
    let v = array<vec2f,4>(vec2f(1,0),vec2f(0,1),vec2f(-1,0),vec2f(0,-1))[u32(side)%4u];
    let n = a.wing*v.x + cross(a.d,a.wing)*v.y;
    return UnderstoryVertex(a.p + n*a.radius, n, vec2f(.25*side,f32(node)/28.),1.,f.age,f.tone);
}

fn us_pinna(f: us_Frond, i: u32) -> UnderstoryVertex {
    let pin = i / 96u;
    let terminal = pin == 46u;
    let k = f.key + pin*67u + 1001u;
    let hand = select(-1.,1.,(pin & 1u)==0u);
    let j = 4u + pin/2u;
    let offset = select(.115 + .39*f32(pin & 1u) + .16*us_random(k), 1., terminal);
    // Use the drawn stem edge. On a tight young spiral, attaching at the
    // corresponding smooth arc point can leave the pinna suspended in air.
    let a = us_node(f,j);
    let b = us_node(f,j+1u);
    let radial = select(hand,0.,terminal);
    let p0 = mix(a.p + a.wing*a.radius*hand, b.p + b.wing*b.radius*hand, offset);
    let d = normalize(mix(a.d,b.d,offset));
    let side = us_on_plane(mix(a.wing,b.wing,offset),d);
    let top = cross(d,side);
    let s = (f32(j)+offset)/28.;
    let opened = 1.-min(.88,.074*f.coil)*smoothstep(.22,.79,s);
    let size = (1.-.65*s*s)*(.48+.52*smoothstep(.10,.36,s))*(1.-.46*smoothstep(.74,.99,s));
    let spread = (.24+.81*s*s) + .17*(us_random(k+1u)-.5);
    let arch = .23*(us_random(k+2u)-.5) + .61*(1.-opened);
    let axis = normalize(d*spread + side*radial*opened + top*arch);
    let run = select(size*(.124+.04*us_random(k+3u)),.069,terminal);
    let extent = f.span*run*opened;
    let breadth = f.span*(.0108+.0028*us_random(k+4u))*(.33+.73*size)*opened;
    let tone = .68*f.tone+.32*us_random(k+5u);
    let flutter = .078*sin(2.7*f.wind + 6.83*s + 5.1*tone);
    let turn = .62*us_random(k+6u)-.31 + .22*hand*sin(f.roll+6.*s) + flutter;
    let curl = (.052+.13*f.age+.09*us_random(k+7u))*f.age;
    let bend = d*(.061+.095*s) - us_up*curl + top*(.078*(tone-.5)+.21*flutter);

    // The top is along × across. Reverse the tube winding on folded blades.
    let c = us_corner(5u-i%6u);
    let band = (i/12u)%8u + u32(c.y);
    let uv = vec2f((f32((i/6u)%2u)+c.x)*.5, f32(band)*.125);
    let x = 2.*uv.x-1.;
    let u = uv.y;
    let axis_u = normalize(axis + 2.*u*bend);
    let across = us_on_plane(cross(top,axis),axis_u);
    let twist = us_dir(turn*(1.62*u-.42));
    let wing = across*twist.x + cross(axis_u,across)*twist.y;
    let pole = cross(axis_u,wing);

    // A single forward-facing auricle at the base and a long narrow apex.
    // Sample both wings and each tooth station. Point samples only at the
    // root and apex would lose almost all of the surface area.
    let outline = array<f32,9>(.062,.73,.982,.87,.912,.693,.559,.274,.009)[band];
    let heel = select(0.,1.,band==1u && x*hand < 0. && !terminal);
    let bite = select(0.,.53,band==5u && x>0. && us_random(k+8u) < .09*f.age);
    let width = breadth*(outline+.44*heel-bite);
    let centre = p0 + extent*u*(axis + u*bend);
    let rib = .20 + .075*us_random(k+9u);
    let p = centre + width*(wing*x - pole*(rib*abs(x))) - axis*(.052*heel*extent);
    let n = normalize(pole + wing*(1.45*rib*x));
    return UnderstoryVertex(p,n,uv,0.,f.age,tone);
}

// size is a mature frond length. Each of 12 fronds has a 28 × 4 rachis,
// 23 pairs of pinnae and one terminal pinna. Two wings × eight segments
// per blade plus the stem give 864 quads per frond.
fn fern_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32) -> UnderstoryVertex {
    let f = us_frond(i/5184u,seed,root,n,size,t);
    let local_i = i%5184u;
    if local_i < 672u { return us_rachis(f,local_i); }
    return us_pinna(f,local_i-672u);
}

// All three growth habits spend the same 84 triangles per root. The oldest
// leaves form a spreading skirt. New blades are upright and more translucent.
struct us_Tuft {
    p: vec3f, axis: vec3f, side: vec3f, h: f32, tone: f32, seed: u32,
}
fn us_rosette(f: us_Tuft, i: u32) -> UnderstoryVertex {
    let leaf = i/36u;
    let k = f.seed + 317u*leaf;
    let age = (6.-f32(leaf))/6.;
    let az = us_dir(us_spiral*f32(leaf) + .57*us_random(k+3u));
    let radial = f.side*az.x + cross(f.axis,f.side)*az.y;
    let side = cross(f.axis,radial);
    let c = us_corner(5u-i%6u);
    let node = (i/12u)%3u + u32(c.y);
    let uv = vec2f(.5*(f32((i/6u)%2u)+c.x), f32(node)/3.);
    let x = 2.*uv.x - 1.;
    let s = uv.y;
    let reach = .11 + .57*age + .15*us_random(k+4u);
    let rise = .86 - .44*age + .111*us_random(k+5u);
    let centre = radial*(reach*s*(.31+.69*s)) + f.axis*s*(rise+.43*(1.-s));
    let along = normalize(radial*(reach*(.31+1.38*s)) + f.axis*(rise+.43-.86*s));
    let pole = cross(along,side);
    let width = (.11+.074*us_random(k+6u)) * array<f32,4>(.12,.84,1.,.018)[node];
    let p = f.p + f.h*(centre + width*(side*x - pole*(.46*abs(x))));
    let n = normalize(pole + .56*x*side);
    return UnderstoryVertex(p,n,uv,2.,age,.76*f.tone+.24*us_random(k+7u));
}

// A folded diamond has four triangles meeting on the midvein. Use it for
// the leaves on feather shoots and the shorter skirt below a fruiting stem.
fn us_phyllid(p: vec3f, axis: vec3f, across: vec3f, span: f32, i: u32,
              age: f32, tone: f32) -> UnderstoryVertex {
    let uv = array<vec2f,5>(vec2f(.5,0),vec2f(1,.447),vec2f(.5,1),
                            vec2f(0,.447),vec2f(.5,.447));
    let chart = uv[array<u32,12>(0,1,4,1,2,4,2,3,4,3,0,4)[11u-i]];
    let x = 2.*chart.x-1.;
    let pole = cross(axis,across);
    let q = p + span*(axis*chart.y + across*(.207*x) - pole*(.071*abs(x)));
    return UnderstoryVertex(q,normalize(pole+.39*x*across),chart,2.,age,tone);
}

fn us_feather(f: us_Tuft, i: u32) -> UnderstoryVertex {
    // The peripheral shoots lean along the face. Their leaf pairs follow
    // the same curved axis as the triangular stem, exactly at its ring nodes.
    let h = .91*f.h;
    let drift = us_on_plane(f.side-.39*us_up,f.axis);
    let crosswise = cross(f.axis,drift);
    let c = us_corner(i);
    let j = select(i/18u + u32(c.y), 1u+(max(i,108u)-108u)/24u, i>=108u);
    let s = f32(j)/6.;
    let centre = f.p + h*s*(f.axis*(.95-.46*s) + drift*(.25+.45*s));
    let d = normalize(f.axis*(.95-.92*s) + drift*(.25+.90*s));
    let up = cross(d,crosswise);
    let radius = h*(.041-.030*s);
    if i < 108u {
        let u = (f32((i/6u)%3u)+c.x)/3.;
        let rot = us_dir(us_tau*fract(u));
        let n = crosswise*rot.x + up*rot.y;
        return UnderstoryVertex(centre+n*radius,n,vec2f(u,s),1.,.58,f.tone);
    }
    let hand = select(-1.,1.,((i-108u)/12u)%2u == 0u);
    let axis = normalize(crosswise*hand + d*(.31+1.11*s) + up*(.24*hand+.08));
    let across = normalize(cross(up,axis));
    let span = h*(.43-.18*s);
    let node = centre + crosswise*radius*select(-.5,1.,hand>0.);
    return us_phyllid(node,axis,across,span,(i-108u)%12u,1.-s,f.tone);
}

fn us_capsule(f: us_Tuft, i: u32) -> UnderstoryVertex {
    let across = cross(f.axis,f.side);
    if i < 72u {
        let az = us_dir(us_spiral*f32(i/12u));
        let radial = f.side*az.x + across*az.y;
        let d = normalize(.69*f.axis+radial);
        return us_phyllid(f.p,d,cross(f.axis,radial),.43*f.h,i%12u,.74,f.tone);
    }
    // The shaft leans gently, with most of the turn just below the lid.
    let c = us_corner(i);
    let j = (i-72u)/30u + u32(c.y);
    let s = array<f32,7>(0.,.35,.60,.765,.828,.914,1.)[j];
    let r = array<f32,7>(.021,.017,.014,.015,.062,.051,.003)[j];
    let tangent = normalize(f.axis + f.side*(.24*s+.96*s*s*s*s));
    let u = (f32(((i-72u)/6u)%5u)+c.x)/5.;
    let rot = us_dir(us_tau*fract(u));
    let n = across*rot.x + cross(tangent,across)*rot.y;
    let lid = smoothstep(.895,1.,s);
    let p = f.p + f.h*(s*.93*(f.axis + f.side*(.12*s+.192*s*s*s*s)) + n*r);
    return UnderstoryVertex(p,normalize(n+.83*lid*tangent),vec2f(u,s),3.,.71,f.tone);
}

// size bounds the tuft height, including the lid of a fruiting shoot.
fn bryophyte_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32) -> UnderstoryVertex {
    let angle = us_dir(us_tau*us_random(seed+4u));
    let a = us_on_plane(select(us_up,vec3f(1,0,0),abs(n.y)>.81),n);
    let side = a*angle.x + cross(n,a)*angle.y;
    let wind = .03*sin(1.83*t + dot(root.xz,vec2f(2.4,3.7)));
    let axis = normalize(n + .22*us_up + side*(.037+.29*us_random(seed+5u)+wind));
    let shoot = us_Tuft(root,axis,us_on_plane(side,axis),.98*size,us_random(seed+9u),seed);
    let type_roll = us_random(seed+17u);
    if type_roll < .77 { return us_rosette(shoot,i); }
    if type_roll < .962 { return us_feather(shoot,i); }
    return us_capsule(shoot,i);
}

// Box filter of a periodic triangular ridge. Integrate the two edges of the
// footprint in a common period. At one cycle and beyond, return the area of
// one ridge so the tissue keeps its mean pigmentation at a distance.
fn us_stripe(phase: f32, radius: f32, footprint: f32) -> f32 {
    let w = clamp(footprint,.0007,1.);
    let ends = vec2f(fract(phase+.5)-.5) + vec2f(-.5,.5)*w;
    let period = floor(ends + vec2f(.5));
    let z = clamp((ends-period)/radius,vec2f(-1.),vec2f(1.));
    let area = radius*(period + z*(vec2f(1.)-.5*abs(z)));
    return saturate((area.y-area.x)/w);
}

fn us_fern_tissue(uv: vec2f, age: f32, tone: f32, fp: f32, underside: bool) -> UnderstoryLeaf {
    let x = 2.*uv.x-1.;
    let r = abs(x);
    let s = uv.y;
    let across = fp/.22;
    let mid = us_stripe(.5*x,.056-.032*s,across);
    // Veins run up and out, staggering on either side of the midrib. The
    // second branch shares its parent's phase all the way back to the fork.
    let count = 13. + 8.*tone;
    let sweep = (.072+.015*age)*r*(1.-.23*r)*(1.-.40*s);
    let phase = count*(s-sweep) + .22*x + .14*sin(11.*s+5.*tone) + 3.*tone;
    let cycles = (1.71*count+3.8)*fp;
    let fork = smoothstep(.27,.82,r);
    let lateral = us_stripe(phase,.085,cycles);
    let child = us_stripe(phase-.42*fork,.067,cycles+10.*fp);
    let wall = (.61-.17*fork)*lateral + .41*fork*child;
    let vein = mid + (1.-mid)*wall;

    // Spore clusters are visible on the underside of mature pinnae.
    // Both lighting directions still pass through the same tissue.
    let fertile = smoothstep(.54,.74,age)*smoothstep(.59,.76,tone)
                  *smoothstep(.14,.30,s)*(1.-smoothstep(.76,.88,s));
    let band = us_stripe(r-.63,.262,2.*across);
    let spores = fertile*band*us_stripe(phase,.27,cycles);
    let fresh = 1.-smoothstep(.025,.42,age);
    let mottling = us_stripe(2.63*s+.46*x+3.*tone,.46,6.9*fp);
    let dry = smoothstep(.963,1.165,.76*age+.31*tone+.12*s+.055*r+.038*mottling);
    let green = mix(vec3f(.035,.118,.028),vec3f(.091,.208,.042),tone);
    let lamina = mix(green,vec3f(.162,.279,.053),fresh)*(.86+.12*s+.13*mottling);
    let fiber = mix(lamina,vec3f(.259,.313,.079),.52*vein);
    let aged = mix(fiber,vec3f(.278,.118,.028),dry);
    let albedo = mix(aged,vec3f(.116,.048,.014),spores*f32(underside));
    // Effective path in mm. Veins reflect more but cast denser shadows when
    // backlit. Transmission is a fraction of incident light, including tint.
    let mm = .196+.074*age-.033*s+.35*vein+.28*spores+.09*dry;
    let transmission = .52*exp(-vec3f(7.7,4.15,11.8)*mm);
    let rough = .341+.089*age+.048*tone+.210*dry+.163*spores*f32(underside);
    // GGX alpha = roughness squared. Add unresolved slope variance to alpha².
    let missed = .008*smoothstep(.065,.97,cycles) + .008*smoothstep(.05,.93,across);
    let r2 = rough*rough;
    return UnderstoryLeaf(albedo,transmission,sqrt(sqrt(r2*r2+missed)),vein);
}

fn us_stalk_tissue(uv: vec2f, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    let fiber = us_stripe(8.*uv.x,.27,8.*fp/.22);
    let base = mix(vec3f(.103,.144,.032),vec3f(.098,.050,.017),age);
    let tip = mix(vec3f(.193,.255,.048),vec3f(.114,.154,.029),age);
    let color = mix(base,tip,smoothstep(.08,.65,uv.y))*(.79+.22*tone+.17*fiber);
    return UnderstoryLeaf(color,vec3f(.016,.025,.004)*uv.y,.55,fiber);
}

fn us_moss_tissue(uv: vec2f, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf {
    let s = uv.y;
    let costa = us_stripe(uv.x-.5,.096-.052*s,fp/.22);
    let tip = smoothstep(.04,.97,s)*(1.-.60*age);
    let base = mix(vec3f(.026,.071,.021),vec3f(.075,.120,.018),tone);
    let bud = mix(vec3f(.093,.236,.043),vec3f(.247,.307,.041),tone);
    let color = mix(base,bud,tip)*(1.+.19*costa);
    let transmission = vec3f(.096,.186,.032)*(.42+.76*tip)*(1.-.62*costa);
    return UnderstoryLeaf(color,transmission,.587-.112*tip,costa);
}

fn us_spore_case(uv: vec2f, tone: f32) -> UnderstoryLeaf {
    let head = smoothstep(.764,.83,uv.y);
    let lid = smoothstep(.89,1.,uv.y);
    let amber = mix(vec3f(.245,.074,.017),vec3f(.408,.216,.035),tone);
    let color = mix(vec3f(.129,.062,.016),amber,head)*(1.-.68*lid);
    return UnderstoryLeaf(color,vec3f(.066,.027,.008)*(1.-lid),.51,0.);
}

// uv is 0..1 across and base to tip. Evaluate fp = max(fwidth(uv.y),
// .22*fwidth(uv.x)) before branching. Both diffuse coefficients are linear.
// Flip the anatomical normal toward the viewer when lighting the thin sheet.
fn understory_leaf(uv: vec2f, kind: f32, age: f32, tone: f32, fp: f32, underside: bool) -> UnderstoryLeaf {
    switch u32(round(kind)) {
        case 0u: { return us_fern_tissue(uv,age,tone,fp,underside); }
        case 1u: { return us_stalk_tissue(uv,age,tone,fp); }
        case 2u: { return us_moss_tissue(uv,age,tone,fp); }
        default: { return us_spore_case(uv,tone); }
    }
}

// Compact star moss for colonies that reach the near field. Each of
// six leaves starts on one of two actual stem rings. Four triangles per
// half-blade give it a folded costa and a shoulder below the fine tip.
const US_STAR_VERTICES=192u;
fn star_moss_vertex(i:u32,k:u32,p:vec3f,n:vec3f,span:f32,tone:f32)->UnderstoryVertex {
    let top=normalize(n+.47*us_up);
    let flat=us_on_plane(select(us_up,vec3f(0,0,1),abs(top.y)>.84),top);
    let yaw=us_dir(us_tau*us_random(k));
    let out=flat*yaw.x+cross(top,flat)*yaw.y;
    let axis=normalize(top+(.12+.72*us_random(k+4u))*out);
    let a=us_on_plane(out,axis);
    let b=cross(axis,a);
    let green=.25+.56*tone;
    if i<48u {
        let q=us_corner(i);
        let u=(f32(i%24u/6u)+q.x)*.25;
        let v=(f32(i/24u)+q.y)*.5;
        let phi=us_dir(us_tau*fract(u));
        let radial=a*phi.x+b*phi.y;
        return UnderstoryVertex(p+span*(axis*(.621*v-.021)+radial*(.03-.014*v)),
            radial,vec2f(u,v),1.,.81,green);
    }
    let j=(i-48u)/24u;
    let node=select(.5,1.,j>=3u);
    let root=p+span*axis*(.621*node-.021);
    let rank=f32(j);
    let key=k+j*17u;
    let phi=us_dir(2.0943951*rank+node*1.913+.214*us_random(key+3u));
    let radial=a*phi.x+b*phi.y;
    let side=cross(axis,radial);
    let age=clamp(.819-.131*rank+.238*(us_random(key+7u)-.5),0.,1.);
    let tip=vec2f(.137+.631*age,.535-.211*age);
    let bend=vec2f(-.176-.341*age,.153+.341*age);
    let hand=select(1.,-1.,i%24u>=12u);
    let which=array<u32,12>(0,2,1,1,2,4,1,4,3,3,4,5)[select(i%12u,11u-i%12u,hand<0.)];
    let v=array<f32,6>(0.,.327,.327,.696,.696,1.)[which];
    let x=hand*f32(which==2u || which==4u);
    let u=.5+.5*x;
    let q=v*(tip+(1.-v)*bend);
    let slope=tip+(1.-2.*v)*bend;
    let tangent=normalize(slope.x*radial+slope.y*axis);
    let twist=us_dir(.79*v*(us_random(key+11u)-.5));
    let across=side*twist.x+cross(tangent,side)*twist.y;
    let pole=cross(across,tangent);
    let width=(.056+.053*us_random(key+1u))*(1.-.32*age)*(.742+.224*v);
    let position=root+span*(radial*q.x+axis*q.y+width*(x*across-.57*abs(x)*pole));
    let normal=normalize(pole+(.522+.18*v)*x*across);
    return UnderstoryVertex(position,normal,vec2f(u,v),2.,age,.68*tone+.32*us_random(key+2u));
}

// A pinnate riparian palm, two-sided triangle list. +Y up, metres.
// base is at the soil. lean is the XZ offset of the crown in still air,
// height is the rise to the crown hub. The heel extends .014 height below base.
// crown scales the reach of the whole frond from its socket (1 = natural spread).
// Material IDs are timber -1, palm leaflet 8, green leaf stalk 9.
struct PalmVertex {
    p: vec3f, n: vec3f, uv: vec2f, kind: f32, age: f32, tone: f32,
}
const fp_up = vec3f(0.,1.,0.);
const fp_tau = 6.28318530718;
const fp_verts = 48384u;

fn fp_random(seed: u32) -> f32 {
    var x = seed*747796405u+2891336453u;
    x = ((x>>((x>>28u)+4u))^x)*277803737u;
    return f32(((x>>22u)^x)>>8u)/16777216.;
}

fn fp_dir(a: f32) -> vec2f { return vec2f(cos(a),sin(a)); }
fn fp_corner(i: u32) -> vec2u {
    let j = i%6u;
    return vec2u(u32(j==1u || j==2u || j==4u),u32(j==2u || j>=4u));
}

struct fp_Tree {
    base: vec3f, lean: vec3f, bow: vec3f, wind: vec3f,
    height: f32, radius: f32, turn: f32, time: f32, key: u32,
}

fn fp_tree(seed: u32, base: vec3f, lean: vec2f, height: f32, t: f32) -> fp_Tree {
    let turn = fp_tau*fp_random(seed+217u);
    let phase = 1.07*t+dot(base.xz,vec2f(.57,.31));
    let gust = .78*sin(phase)+.29*sin(1.84*phase+turn);
    let wind = vec3f(.86,0.,-.43)*(.024*gust);
    let dir = fp_dir(.61+turn);
    let bow = vec3f(dir.x,0.,dir.y)*(.076+.129*fp_random(seed+309u));
    let radius = height*(.024+.0092*fp_random(seed+87u));
    return fp_Tree(base,vec3f(lean.x,0.,lean.y),bow,wind,height,radius,turn,phase,seed);
}

// Sixteen-sided trunk, with extra stations at the root flare and leaf bases.
struct fp_Frame { p: vec3f, d: vec3f, x: vec3f, z: vec3f }
fn fp_frame(tree: fp_Tree, s: f32) -> fp_Frame {
    let q = fp_up*(1.014*s-.014)+tree.bow*(s*(1.-s))+tree.wind*(s*s);
    let p = tree.base+tree.lean*(s*(1.34-.34*s))+tree.height*q;
    let ds = 1.014*fp_up+tree.bow*(1.-2.*s)+2.*s*tree.wind;
    let d = normalize(tree.height*ds+tree.lean*(1.34-.68*s));
    let x = normalize(vec3f(1,0,0)-d*d.x);
    return fp_Frame(p,d,x,cross(d,x));
}

fn fp_level(j: u32) -> f32 {
    if j<8u { return .116*pow(f32(j)*.125,1.46); }
    if j<38u { return .116+.759*f32(j-8u)/30.; }
    return .875+f32(j-38u)/80.;
}

fn fp_bark(tree: fp_Tree, j: u32, column: u32) -> PalmVertex {
    let s = fp_level(j);
    let rim = fp_frame(tree,s);
    // Wrap before sin/cos to close the seam bit for bit.
    let a = tree.turn + fp_tau*f32(column%16u)/16.;
    let spin = fp_dir(a);
    let r = rim.x*spin.x+rim.z*spin.y;
    let side = cross(rim.d,r);
    let flute = fp_dir(5.*a+.23*sin(3.*a+tree.turn)+1.6*s);
    let heel = exp(-22.*s);
    let root = heel*(1.17+.52*flute.x);
    let scars = smoothstep(.068,.19,s)*(1.-smoothstep(.76,.878,s));
    let lip = select(-.024,.057,j%3u==1u)*scars;
    let width = 1.-.274*s+root+.193*smoothstep(.733,.936,s)+lip;
    let stagger = .0039*scars*sin(3.*a+9.*s);
    let p = rim.p+tree.radius*width*r+tree.height*stagger*rim.d;
    let rise = (-.274-22.*root)*tree.radius/tree.height;
    let groove = .52*heel*flute.y*(5.+.69*cos(3.*a+tree.turn))/width;
    let n = normalize(r+side*groove-rise*rim.d);
    return PalmVertex(p,n,vec2f(f32(column)/16.,s),-1.,1.-s,.5);
}

fn fp_cap(tree: fp_Tree, i: u32) -> PalmVertex {
    let top = i>=48u;
    let row = select(0u,48u,top);
    let c = fp_frame(tree,select(0.,1.,top));
    let col = (i%48u)/3u+u32(i%3u==select(1u,2u,top));
    let bud = c.p+select(0.,.021,top)*tree.height*c.d;
    let p = select(fp_bark(tree,row,col).p,bud,i%3u==0u);
    let n = select(-c.d,c.d,top);
    return PalmVertex(p,n,vec2f(f32(col)/16.,f32(top)),select(-1.,9.,top),.47,.55);
}

// Each leaf sheath replaces a particular quad in the top ten rows.
// Advance six columns per row, plus one after the fifth frond to prevent
// the two lowest leaves from sitting directly below the two youngest.
fn fp_socket(rank: u32) -> u32 {
    return (rank*6u+u32(rank>=5u))%16u;
}

struct fp_Frond {
    start: vec3f, radial: vec3f, drift: vec3f, span: f32, pitch: f32,
    bend: f32, roll: f32, breeze: f32, age: f32, opening: f32, spent: f32,
    tone: f32, rank: u32, key: u32,
}

fn fp_frond(tree: fp_Tree, rank: u32) -> fp_Frond {
    let k = tree.key+1787u*(rank+1u);
    let slot = fp_socket(rank);
    let foot = fp_frame(tree,.875+(9.5-f32(rank))/80.);
    let az = fp_dir(tree.turn+fp_tau*(f32(slot)+.5)/16.);
    let r = foot.x*az.x+foot.z*az.y;
    let start = foot.p+r*(.934*tree.radius+.021*tree.height)+foot.d*(.008*tree.height);
    let horizontal = normalize(vec3f(r.x,0.,r.z));
    let yaw = fp_dir(.53*(fp_random(k+1u)-.5));
    let radial = horizontal*yaw.x+cross(fp_up,horizontal)*yaw.y;

    let age = .1*(f32(rank)+.17+.66*fp_random(k+2u));
    let opening = smoothstep(.018,.31,age);
    let spent = smoothstep(.77,.945,age+.127*(fp_random(tree.key+463u)-.44));
    let span = tree.height*(.417+.36*opening)*(.81+.298*fp_random(k+3u))*(1.-.24*spent);
    let roll = fp_tau*fp_random(k+4u);
    let breeze = .59*sin(1.37*tree.time+1.9*radial.x)+.41*sin(2.37*tree.time+roll);
    let pitch = 1.49-.936*age-.703*spent+.214*(fp_random(k+5u)-.5)+.049*breeze;
    let bend = .472+1.49*age+.344*fp_random(k+6u)-.112*spent;
    let sweep = .221*(fp_random(k+7u)-.5)+.052*breeze;
    let drift = cross(fp_up,radial)*sweep+1.61*tree.wind;
    let tone = mix(.39*fp_random(tree.key+53u)+.61*fp_random(k+8u),.971,spent);
    return fp_Frond(start,radial,drift,span,pitch,bend,roll,breeze,age,opening,spent,tone,rank,k);
}

// Integrate a rotating unit tangent. The outer third of the rachis takes
// more of the bend. A spent frond curls back towards the trunk.
fn fp_arc(t: f32, start: f32, bend: f32) -> vec2f {
    let a = start-t*bend;
    return vec2f(sin(start)-sin(a),cos(a)-cos(start))/bend;
}
struct fp_Ring { p: vec3f, d: vec3f, wing: vec3f, radius: f32 }

fn fp_ring(f: fp_Frond, j: u32) -> fp_Ring {
    let s = f32(j-1u)/31.;
    let k = .71*f.bend+.08;
    let h = 1.49*f.bend+.42*f.spent;
    let late = max(0.,s-.66);
    let q = fp_arc(min(.66,s),f.pitch,k)+fp_arc(late,f.pitch-.66*k,h);
    let slope = fp_dir(f.pitch-k*s-(h-k)*late);
    let p = f.start+f.span*(q.x*f.radial+q.y*fp_up+s*s*f.drift);
    let shoulder = select(0.,1.,j==1u);
    let d = normalize((slope.x+shoulder)*f.radial+slope.y*fp_up+2.*s*f.drift);
    let arm = cross(fp_up,f.radial);
    let side = normalize(arm-d*dot(d,arm));
    let roll = .346*sin(f.roll+4.6*s)+.154*sin(8.3*s+1.3*f.roll)+.231*f.breeze*s;
    let twist = fp_dir(mix(-fp_tau/8.,roll,smoothstep(0.,.165,s)));
    let wing = side*twist.x+cross(d,side)*twist.y;
    let radius = f.span*(.0135-.0121*s)*(1.-.28*smoothstep(.074,.21,s));
    return fp_Ring(p,d,wing,radius);
}

fn fp_stalk(f: fp_Frond, ring: fp_Ring, side: u32, uv: vec2f, lid: bool) -> PalmVertex {
    let xy = array<vec2f,4>(vec2f(1,0),vec2f(0,1),vec2f(-1,0),vec2f(0,-1))[side%4u];
    let n = ring.wing*xy.x+cross(ring.d,ring.wing)*xy.y;
    return PalmVertex(ring.p+n*ring.radius,select(n,ring.d,lid),uv,9.,f.age,f.tone);
}

fn fp_rachis(tree: fp_Tree, f: fp_Frond, i: u32) -> PalmVertex {
    let c = fp_corner(i);
    let j = i/24u+c.y;
    let side = (i/6u)%4u+c.x;
    let uv = vec2f(.25*f32(side),f32(j)/32.);
    if j==0u {
        // Reuse the exact positions of the four corners of the missing
        // trunk quad. This keeps the moving socket closed in every pass.
        let k = side%4u;
        let row = 47u-f.rank+u32(k==1u || k==2u);
        let col = fp_socket(f.rank)+u32(k<2u);
        let foot = fp_bark(tree,row,col);
        return PalmVertex(foot.p,foot.n,uv,9.,f.age,f.tone);
    }
    return fp_stalk(f,fp_ring(f,j),side,uv,false);
}

fn fp_trunk(tree: fp_Tree, i: u32) -> PalmVertex {
    if i>=4608u { return fp_cap(tree,i-4608u); }
    let row = i/96u;
    let col = (i/6u)%16u;
    let c = fp_corner(i);
    let rank = 47u-row;
    if rank<10u && col==fp_socket(rank) {
        // Spend each displaced trunk quad on the corresponding stalk lid.
        let f = fp_frond(tree,rank);
        let side = select(c.x,3u-c.x,c.y==1u);
        return fp_stalk(f,fp_ring(f,32u),side,vec2f(c),true);
    }
    return fp_bark(tree,row+c.y,col+c.x);
}

// Opposite rows start at staggered points on the drawn stalk edges. An
// emerging spear is still folded forwards. Older pairs progressively spread,
// twist in the wind and sag, until only a curled skirt of straw remains.
fn fp_pinna(f: fp_Frond, i: u32) -> PalmVertex {
    let pin = i/72u;
    let k = f.key+2737u+53u*pin;
    let hand = select(-1.,1.,(pin&1u)==0u);
    let j = 7u+pin/2u;
    let a = fp_ring(f,j);
    let b = fp_ring(f,j+1u);
    let phase = .118+.449*f32(pin&1u)+.237*fp_random(k);
    let root = mix(a.p+hand*a.wing*a.radius,b.p+hand*b.wing*b.radius,phase);
    let d = normalize(mix(a.d,b.d,phase));
    let w = mix(a.wing,b.wing,phase);
    let side = normalize(w-dot(w,d)*d);
    let up = cross(d,side);
    let s = (f32(j-1u)+phase)/31.;
    let shape = (.51+.49*smoothstep(.17,.405,s))*(1.-.48*s*s)*(1.-.43*smoothstep(.74,1.,s));
    let split = f.opening*(1.-.29*smoothstep(.71,1.,s));
    let sweep = .127+.72*s*s+1.26*(1.-split)+.184*fp_random(k+1u);
    let tilt = .135+.236*(1.-f.age)+.3*(fp_random(k+2u)-.5);
    let flutter = .11*sin(11.*s+f.roll+3.1*f.breeze+2.7*fp_random(k+3u));
    let axis = normalize(sweep*d+(.153+.87*split)*hand*side+up*(tilt+flutter));
    let torn = select(0.,.24+.53*fp_random(k+4u),fp_random(k+5u)<.019+.54*f.spent);
    let length_m = f.span*shape*(.251+.097*fp_random(k+6u))*(.41+.59*f.opening)*(1.-torn);
    let width = f.span*(.0122+.0048*fp_random(k+7u))*(.374+.704*shape)
                *(.37+.63*f.opening)*(1.-.44*f.spent-.29*torn);

    let c = fp_corner(5u-i%6u);
    let band = (i/12u)%6u+c.y;
    let x = f32((i/6u)%2u+c.x)-1.;
    let u = array<f32,7>(0.,.179,.371,.565,.743,.893,1.)[band];
    let weight = normalize(vec3f(.167*f.breeze,-1.,.061*flutter)-.237*f.drift);
    let cosine = clamp(dot(weight,axis),-1.,1.);
    let down = weight-axis*cosine;
    let low = normalize(select(cross(side,axis),down,dot(down,down)>.0001));
    let gravity = .414+.844*f.age+.48*fp_random(k+8u)+.6*f.spent;
    let bend = max(.017,min(gravity*(1.-.56*torn),.965*acos(cosine)+.293*f.spent));
    let q = fp_arc(u,0.,bend);
    let centre = root+length_m*(axis*q.x-low*q.y);

    // Parallel transport the cross-section along its circular fall. A fixed
    // world-up frame flips the folded blade when its tip crosses vertical.
    let t = fp_dir(bend*u);
    let along = axis*t.x+low*t.y;
    let binormal = cross(axis,low);
    let initial = normalize(cross(up,axis));
    let across = dot(initial,low)*(low*t.x-axis*t.y)+dot(initial,binormal)*binormal;
    let twist = fp_dir(.184*sin(f.roll+6.13*s)+u*(.756*(fp_random(k+9u)-.5)
                       +.21*f.breeze+1.22*flutter+.512*f.spent*hand));
    let wing = across*twist.x+cross(along,across)*twist.y;
    let pole = cross(along,wing);
    let outline = array<f32,7>(.084,.837,1.,.951,.792,.489,.009)[band];
    let edge = mix(outline,.671,torn*smoothstep(.657,1.,u));
    let fold = .235+.145*fp_random(k+10u)+.314*(1.-f.opening)+.41*f.spent*u;
    let p = centre+width*edge*(x*wing+abs(x)*fold*pole);
    let n = normalize(pole-1.53*fold*x*wing);
    let age = mix(f.age,.996,f.spent);
    let tone = .824*f.tone+.176*fp_random(k+11u);
    return PalmVertex(p,n,vec2f(.5+.5*x,u),8.,age,tone);
}

// 4,704 vertices on the closed stem and caps. Ten fronds each use 768
// vertices on a four-sided rachis and 3,600 on 50 six-band leaflets.
fn palm_vertex(i: u32, seed: u32, base: vec3f, lean: vec2f, height: f32,
               crown: f32, clock_s: f32) -> PalmVertex {
    let tree = fp_tree(seed,base,lean,height,clock_s);
    if i<4704u { return fp_trunk(tree,i); }
    let local = i-4704u;
    var f = fp_frond(tree,local/4368u);
    f.span *= crown;
    let j = local%4368u;
    if j<768u { return fp_rachis(tree,f,j); }
    return fp_pinna(f,j-768u);
}

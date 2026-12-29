// SPDX-License-Identifier: Apache-2.0
//@import "snarl.wgsl"
// GNM rest millimetres, Y up. Keep the roll, fissures and liquid on the
// same chart. Ring 1 is the dry vermilion border, 2 the crest, 5 the seal
// and 6 the lining. Ring spacing is a material coordinate, not posed Y.
const URAL_RING_MM = 3.45;

fn ural_bell(x: f32) -> f32 { return exp(-x*x); }

// Additional swelling on a posed snarl. Broaden the outside of the roll
// without translating the rim of the mouth bag into the crowns.
fn ural_roll(p: vec3f, lower: f32, ring: f32, snarl: f32) -> vec3f {
    let end = 1.-smoothstep(16.,25.,abs(p.x));
    let crest = ural_bell((ring-2.04)/1.89);
    let bruise = ural_bell((p.x-9.8)/6.2);
    let knot = ural_bell((p.x+13.6)/4.5);
    let swell = mix(1.22+1.18*knot,1.64+1.23*bruise,lower);
    let tug = mix(-.87+.54*knot+.037*p.x,1.05+.85*bruise-.65*knot,lower);
    let spread = (ring-2.)*mix(-.46,.64,lower);
    let attach = smoothstep(0.,1.,ring)*(1.-smoothstep(4.,6.,ring));
    return attach*end*vec3f(.63*crest*(bruise-knot),spread+(.57+.43*snarl)*tug,
                             swell*crest-.37*ural_bell((p.x+2.)/1.6));
}

// The wet return wraps over the crowns before joining the mouth bag.
// This even quartic bounds the posed front teeth at 0, 15 and 20 mm
// laterally. Without it the canines cut through the last lip strip.
fn ural_contact(posed: vec3f, ring: f32) -> vec3f {
    let x2 = posed.x*posed.x;
    let arch = 129.5-x2*(.014+.000027*x2);
    let gap = arch+1.31*(5.-ring)-posed.z;
    let reach = smoothstep(2.,3.,ring)*(1.-smoothstep(5.,6.,ring));
    return posed+vec3f(0,0,.5*reach*(gap+sqrt(gap*gap+.25)));
}

// A root stays embedded. Rotate, chip and incline only the exposed end.
// Incisors break at a corner. A broader single cusp survives on the
// subject's left lower canine, with the opposite upper fang less worn.
fn ural_crown(p: vec3f, upper: bool, local: vec2f, height: f32, canine: bool, id: u32) -> vec3f {
    let h = smoothstep(.32,1.,height);
    let side = select(-1.,1.,p.x>0.);
    let direction = select(1.,-1.,upper);
    let lean = rnd(id+1231u)-.5;
    let twist = rnd(id+1277u)-.5;
    let broken = smoothstep(.53,.91,rnd(id+1291u));
    let chip = smoothstep(-.43,2.64,local.x*select(-1.,1.,twist>0.)+.31*local.y);
    let wear = select(1.83,1.07,upper)*side;
    let fang = select(4.21,2.77,upper)+direction*wear+.82*(rnd(id+1301u)-.5);
    // Crown 9 is the lower central incisor beside the worn canine.
    let incisor = select(.68+2.5*lean-1.52*broken-(.82+1.62*broken)*chip,
                          -2.42-1.13*chip,id==9u);
    let tip = select(incisor,fang-.38*length(local)-.64*chip,canine);
    let taper = select(.15+.18*rnd(id+817u),.52+.12*height,canine);
    let shift = vec2f(1.47*lean,1.83*twist)+select(vec2f(0),vec2f(.94*side,2.43),canine);
    let edge = shift+.38*twist*vec2f(local.y,-local.x)-taper*local;
    // A chip can remove half a short incisor. The lateral smoothstep's
    // peak slope (2.21) folded its sidewall. Spread axial compression
    // over the outer 80% with peak slope 5/3, keeping the same tip.
    let t = saturate((height-.2)/.8);
    let axial = select(h,t*t*(2.-t),tip<0.);
    return p+vec3f(h*edge.x,direction*tip*axial,h*edge.y);
}

fn ural_arch(p: vec3f, upper: bool, crown: bool, gape_mm: f32) -> vec3f {
    let q = snarl_arch(p,upper,gape_mm);
    let front = smoothstep(93.,119.,p.z);
    // A swollen gingival cuff buries the neck on both sides of the bite.
    let swelling = select(1.43*ural_bell((p.x+14.)/4.2),0.,upper);
    let cuff = select(.86,-.95,upper)*(1.+.32*sin(.77*p.x))+swelling;
    return q+front*select(vec3f(0,cuff,.48+.58*swelling),vec3f(0,0,-1.48),crown);
}

// A thinning liquid bridge between posed wet rims. XYZ is the centre
// and W is the radius in mm. The second column gives the path tangent.
fn ural_filament(a: vec3f, b: vec3f, t: f32) -> mat2x4f {
    let sag = vec3f(.86,-10.,1.24);
    let u = abs(2.*t-1.);
    return mat2x4f(vec4f(mix(a,b,t)+sag*t*(1.-t),.09+.23*u*u*u),
                   vec4f(b-a+sag*(1.-2.*t),0));
}

// Gaussian cut across a signed field. Filter across the crack normal
// only. Return occluded area, two chart slopes and lost slope power.
fn ural_cut(d: f32, dn: vec2f, pixel: mat2x2f, width: f32, depth: f32) -> vec4f {
    let span = transpose(pixel)*dn;
    let s2 = width*width+dot(span,span)/12.;
    let keep = width*inverseSqrt(s2);
    let cut = keep*exp(-.5*d*d/s2);
    let slope = depth*cut*d*dn/s2;
    let lost = .89*depth*depth*(1.-keep*keep*keep)/(width*6.);
    return vec4f(cut,slope,lost);
}

// Each trunk changes direction twice and forks at its own height. The
// daughter leaves the parent's moving centerline, so it stays joined
// even where the lip is stretched over a fang. No repeating stripe mask.
fn ural_splits(uv: vec2f, pixel: mat2x2f, seed: u32) -> vec4f {
    let y = uv.y;
    let cell = i32(floor(uv.x/6.));
    var sum = vec4f(0);
    for (var i=-1; i<=1; i++) {
        let k = cell+i;
        let id = hash_u(bitcast<u32>(k)^seed);
        let a = rnd(id);
        let b = rnd(id+3u);
        let h = rnd(id+9u);
        let origin = 6.*(f32(k)+.14+.72*a);
        let joint = 1.3+3.7*h;
        let u = y-joint;
        let slant = .46*(b-.5);
        let phase = vec2f(1.3,3.34)*y+vec2f(a,h)*6.2831853;
        let shift = dot(sin(phase),vec2f(.19,.071))+slant*u;
        let slope = dot(cos(phase),vec2f(.247,.23714))+slant;
        let d = uv.x-origin-shift;
        let width = .105+.155*rnd(id+5u);
        let ends = smoothstep(-1.,1.35,y+1.1-2.8*b)*(1.-smoothstep(4.+3.*a,8.7+.9*h,y));
        let size = ends*(.56+.44*rnd(id+7u));
        let trunk = ural_cut(d,vec2f(1,-slope),pixel,width,1.33*width*size);
        let fork = select(-1.,1.,rnd(id+13u)>.5);
        let turn = fork*(.54+.44*rnd(id+17u));
        let branch = ural_cut(d-turn*u,vec2f(1,-slope-turn),pixel,.58*width,.59*width*size);
        let fade = smoothstep(-.14,.42,u)*(1.-smoothstep(1.1,2.9+.64*b,u));
        sum += vec4f(size,1,1,1)*(trunk+branch*fade*smoothstep(.09,.57,a));
    }
    return sum;
}

struct UralLip {
    rho: vec3f,
    slope: vec2f,
    variance: f32,
    wet: f32,
    alpha: vec2f,
    spec: f32,
}

fn ural_lip(uv: vec2f, lower: f32, pixel: mat2x2f, seed: u32) -> UralLip {
    let mouth_seed = seed+select(0u,571u,lower>.5);
    let split = ural_splits(uv,pixel,mouth_seed);
    let swell = bcc_noise(vec3f(uv/4.6,2.1),mouth_seed+23u);
    let grain = bcc_noise(vec3f(uv*vec2f(1.62,.71),3.5),mouth_seed+27u);
    let filter_width = max(length(pixel[0]),length(pixel[1]));
    let fine = 1.-smoothstep(.11,.59,filter_width);
    let corners = smoothstep(13.5,22.,abs(uv.x));
    let tear = smoothstep(.08,.55,swell.x+.15*grain.x*fine);
    let pool = smoothstep(2.45,5.6,uv.y+1.45*swell.x+.51*fine*grain.x+2.05*corners);
    let liquid = pool*mix(.34,.95,lower)*(.63+.37*tear)+corners*(.25+.58*tear);
    let crack = saturate(split.x)*(1.-.54*pool);
    let wet = saturate(.036+liquid+.16*tear*crack);
    let clotted = mix(vec3f(.026,.003,.006),vec3f(.087,.006,.008),tear);
    let plum = mix(vec3f(.029,.008,.012),vec3f(.043,.015,.022),lower);
    let pigment = mix(plum,clotted,saturate(.75*corners*tear+.39*pool+.41*crack));
    let rho = pigment*(.94+.29*swell.x+.18*grain.x*fine)*(1.-.79*crack);
    // Reflected light breaks across the banks but bridges flooded splits.
    let slope = (split.yz+vec2f(.112,.049)*fine*grain.yz)*(1.-.88*wet)+.082*swell.yz;
    let variance = (split.w+.008*(1.-fine*fine))*(1.-wet)*(1.-wet);
    let alpha = mix(vec2f(.32,.53),vec2f(.086,.29),wet);
    return UralLip(rho,slope,variance,wet,alpha,mix(.21,1.86,wet)*(1.-.84*crack));
}

// Gravity drags a narrow thread down from a corner. The last bead gets
// wider where it stalls in the hollow above the chin. x coverage, yzw
// rest-space height gradient, for compositing on lip AND adjacent hide.
fn ural_dribble(p: vec3f, dp: mat2x3f) -> vec4f {
    let side = select(-1.,1.,p.x>0.);
    let fall = 231.9-p.y;
    let reach = select(11.8,29.4,p.x>0.);
    let fade = smoothstep(-1.,2.2,fall)*(1.-smoothstep(reach-.1,reach+1.7,fall));
    let bead = ural_bell((fall-reach+.61)/1.48);
    let phase = vec2f(.41,.95)*fall+side;
    let center = 19.6-.144*fall+dot(sin(phase),vec2f(.58,.13));
    let slope = -.144+dot(cos(phase),vec2f(.2378,.1235));
    let d = abs(p.x)-center;
    let normal = vec3f(side,slope,0);
    let span = transpose(dp)*normal;
    let width = .32+.13*sin(.68*fall)+.64*bead+.85*ural_bell(fall/4.);
    let s2 = width*width+dot(span,span)/12.;
    let cover = fade*width*inverseSqrt(s2)*exp(-.5*d*d/s2);
    return vec4f(cover,-cover*(.19+.37*bead)*d*normal/s2);
}

struct UralSurface {
    rho: vec3f,
    access: f32,
    gloss: f32,
    alpha: f32,
}

// Use rest-space stains, but determine light access after the jaw opens.
// No fixed fill inside the mouth. The light rig supplies all incident RGB.
fn ural_dental(rest: vec3f, p: vec3f, crown: f32, height: f32, fp: f32) -> UralSurface {
    let stain = grain3(rest*.67);
    let grit = grain3(rest*vec3f(2.7,.54,1.94));
    let fissure = smoothstep(.61,.87,grit)*(1.-smoothstep(.14,.51,fp));
    let socket = 1.-smoothstep(.34,.91,height+.22*(stain-.5));
    let decay = saturate(.64*socket+.72*(stain-.31)+.43*fissure);
    let ivory = mix(vec3f(.315,.243,.151),vec3f(.072,.029,.012),decay);
    let gum = mix(vec3f(.053,.009,.014),vec3f(.151,.036,.039),stain);
    let enamel = smoothstep(.35,.85,crown);
    let edge = 1.-smoothstep(12.,31.,abs(p.x));
    let recess = smoothstep(94.,128.,p.z)*edge*(1.-.68*socket*enamel);
    let wet = saturate(.45+.54*stain-.36*fissure);
    return UralSurface(mix(gum,ivory,enamel),recess,mix(.20,.078,enamel)*wet,
                       mix(.13,.22,enamel)+.09*decay);
}

fn ural_lining(rest: vec3f, p: vec3f, tongue: bool) -> UralSurface {
    let depth = smoothstep(69.,121.,p.z);
    let fleck = grain3(rest*vec3f(.56,.71,.44));
    let pigment = select(vec3f(.064,.009,.014),vec3f(.109,.021,.026),tongue);
    let rho = mix(vec3f(.003,.0005,.001),pigment*(.69+.55*fleck),depth);
    return UralSurface(rho,depth*mix(.34,.87,depth),.14*depth*fleck,.126);
}

// Beam response of wet mucosa and the rougher enamel. Apply visibility
// independently per source to keep glints inside the moving lip shadow.
fn ural_response(s: UralSurface, n: vec3f, v: vec3f, l: vec3f) -> vec3f {
    let h = v+l;
    let nh = saturate(dot(n,h)*inverseSqrt(max(1e-8,dot(h,h))));
    let nl = saturate(dot(n,l));
    let glint = s.gloss*pow(nh,2./(s.alpha*s.alpha))*smoothstep(0.,.22,nl);
    return s.rho*(.019+.68*nl)+glint;
}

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
    let swell = mix(1.42+1.18*knot,1.78+1.28*bruise,lower);
    // Lift the upper roll and drop the lower slightly on snarl so the jagged
    // dental arch reads clearly behind thick, swollen torn lips.
    let tug = mix(.35+.58*knot+.042*p.x,.25+.72*bruise-.58*knot,lower);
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
    let fang = select(5.25,3.55,upper)+direction*wear+1.05*(rnd(id+1301u)-.5);
    // Crowded, irregular, jagged Uruk-hai dentition: negative incisor taper
    // packs adjacent crowns tightly together instead of blunt Chicklet/Tic-Tac gaps;
    // lower incisors rise prominently with crooked chipped biting crests.
    let lower_boost = select(0.,1.45,!upper && !canine);
    let upper_var = select(0.,.55*(rnd(id+1307u)-.35),upper && !canine);
    let incisor = select(2.05+lower_boost+upper_var+2.35*lean-1.35*broken-(.85+1.65*broken)*chip,
                          .55-.85*chip,id==9u);
    let tip = select(incisor,fang-.34*length(local)-.58*chip,canine);
    let taper = select(-.16+.09*rnd(id+817u),.28+.12*height,canine);
    let shift = vec2f(1.55*lean,1.90*twist)+select(vec2f(0),vec2f(.94*side,2.43),canine);
    let chisel = vec2f(0.,select(-.28*smoothstep(.68,1.,height)*max(0.,local.y),0.,canine));
    let edge = shift+.44*twist*vec2f(local.y,-local.x)-taper*local+chisel;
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
    return q+front*select(vec3f(0,cuff,.48+.58*swelling),vec3f(0,0,-.62),crown);
}

// Curved, organically tapered liquid bridge (unused for mid-mouth stick,
// kept organic for any caller requesting a corner meniscus strand).
fn ural_filament(a: vec3f, b: vec3f, t: f32) -> mat2x4f {
    let u = abs(2.*t-1.);
    let sag = vec3f(3.6,-12.,2.8);
    let wave = vec3f(.38,0.,.29)*sin(6.2831853*t);
    let center = mix(a,b,t)+sag*t*(1.-t)+wave;
    let tangent = b-a+sag*(1.-2.*t)+vec3f(.38,0.,.29)*6.2831853*cos(6.2831853*t);
    return mat2x4f(vec4f(center,.047+.29*u*u*u),vec4f(tangent,0));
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
        let present = smoothstep(.18,.68,rnd(id+29u));
        let u = y-joint;
        let slant = 1.12*(b-.5);
        let phase = vec2f(1.45,3.55)*y+vec2f(a,h)*6.2831853;
        let shift = dot(sin(phase),vec2f(.34,.12))+slant*u;
        let slope = dot(cos(phase),vec2f(.493,.426))+slant;
        let d = uv.x-origin-shift;
        let width = .095+.215*rnd(id+5u);
        let ends = smoothstep(-1.,1.35,y+1.1-2.8*b)*(1.-smoothstep(3.6+3.2*a,8.5+.9*h,y));
        let size = present*ends*(.44+.56*rnd(id+7u));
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
    let scab = bcc_noise(vec3f(uv*vec2f(2.4,2.9),4.1),mouth_seed+53u);
    let filter_width = max(length(pixel[0]),length(pixel[1]));
    let fine = 1.-smoothstep(.11,.59,filter_width);
    let corners = smoothstep(10.5,19.5,abs(uv.x));
    let tear = smoothstep(.02,.50,swell.x+.18*grain.x*fine);
    let pool = smoothstep(1.65,4.8,uv.y+1.65*swell.x+.60*fine*grain.x+2.45*corners);
    let liquid = pool*mix(.52,1.0,lower)*(.60+.40*tear)+corners*(.55+.45*tear);
    let crack = saturate(split.x*1.12)*(1.-.42*pool);
    let wet = saturate(.04+liquid+.24*tear*crack);
    // Dry scabbed outer hide crust breaking into raw glossy wet inner mucosa.
    let scab_mask = (1.-smoothstep(1.0,4.2,uv.y+1.2*swell.x))*smoothstep(-.10,.48,scab.x+.35*grain.x);
    let clotted = mix(vec3f(.028,.005,.006),vec3f(.085,.012,.014),tear);
    let plum = mix(vec3f(.032,.020,.019),vec3f(.046,.024,.022),lower);
    let crust = mix(plum,vec3f(.062,.050,.046),.48*scab_mask);
    let pigment = mix(crust,clotted,saturate(.75*corners*tear+.55*pool+.48*crack));
    let rho = pigment*(.82+.38*swell.x+.28*grain.x*fine+.22*scab.x*scab_mask)*(1.-.68*crack);
    // Rough chapped outer edge; sharp wet saliva highlights hug inner seal & corners.
    let blister_g = .26*fine*scab.yz*scab_mask;
    let slope = (split.yz*1.05+vec2f(.18,.11)*fine*grain.yz+blister_g)*(1.-.78*wet)+.16*swell.yz;
    let variance = (split.w+.014*(1.-fine*fine))*(1.-wet)*(1.-wet);
    let alpha = mix(vec2f(.34,.56),vec2f(.042,.15),wet);
    return UralLip(rho,slope,variance,wet,alpha,mix(.22,3.40,wet)*(1.-.58*crack));
}

// Gravity drags a narrow thread down from a corner. Keep it short, organic,
// and driven primarily by high-gloss wet specular rather than red paint streaks.
fn ural_dribble(p: vec3f, dp: mat2x3f) -> vec4f {
    let side = select(-1.,1.,p.x>0.);
    let fall = 231.9-p.y;
    let reach = select(8.5,17.5,p.x>0.);
    let fade = smoothstep(-1.,2.0,fall)*(1.-smoothstep(reach-.1,reach+1.6,fall));
    let bead = ural_bell((fall-reach+.55)/1.35);
    let phase = vec2f(.45,1.02)*fall+side;
    let center = 19.8-.135*fall+dot(sin(phase),vec2f(.62,.15));
    let slope = -.135+dot(cos(phase),vec2f(.279,.153));
    let d = abs(p.x)-center;
    let normal = vec3f(side,slope,0);
    let span = transpose(dp)*normal;
    let width = .24+.10*sin(.68*fall)+.48*bead+.62*ural_bell(fall/3.6);
    let s2 = width*width+dot(span,span)/12.;
    let break_n = smoothstep(-.30,.35,bcc_noise(p*.55,953u).x);
    let cover = fade*(.42+.58*break_n)*width*inverseSqrt(s2)*exp(-.5*d*d/s2);
    return vec4f(cover,-cover*(.24+.42*bead)*d*normal/s2);
}

struct UralSurface {
    rho: vec3f,
    access: f32,
    gloss: f32,
    alpha: f32,
}

// Use rest-space stains, but determine light access after the jaw opens.
// Grimy, stained dark-ivory/ochre fangs anchored in shadowed dark-oxblood gums.
fn ural_dental(rest: vec3f, p: vec3f, crown: f32, height: f32, fp: f32) -> UralSurface {
    let stain = grain3(rest*.56);
    let plaque = .5+.5*bcc_noise(rest*.42,811u).x;
    let grit = grain3(rest*vec3f(2.4,.62,1.85));
    let fissure = smoothstep(.64,.88,grit)*(1.-smoothstep(.14,.51,fp));
    let socket = 1.-smoothstep(.28,.84,height+.24*(stain-.5));
    let decay = saturate(.74*socket+.48*(stain-.24)+.32*(plaque-.30)+.32*fissure);
    let tip_warm = smoothstep(.40,.94,height);
    let ivory = mix(vec3f(.255,.220,.160),vec3f(.044,.026,.018),decay*(1.-.45*tip_warm))
              * mix(vec3f(.75,.72,.66),vec3f(1.06,1.00,.88),tip_warm);
    // Deep bruised dark-oxblood gingiva receding naturally into oral shadow.
    let gum = mix(vec3f(.068,.019,.020),vec3f(.135,.034,.035),stain);
    let enamel = smoothstep(.35,.85,crown);
    let edge = 1.-smoothstep(12.,29.,abs(p.x));
    let recess = smoothstep(86.,119.,p.z)*edge*(1.-.30*socket*enamel);
    // Damp bone film with softer matte tartar at decayed roots (avoids black-chrome top arch).
    let gumline = ural_bell((height-.26)/.18);
    let wet = saturate(.64+.28*stain-.20*fissure+.32*gumline);
    let root_matte = mix(.42,1.,tip_warm);
    let gloss = mix(.42,(.50+.18*gumline)*root_matte,enamel)*(.62+.38*wet);
    let alpha = mix(.085,.092-.022*gumline,enamel)+.095*decay*(1.-.55*tip_warm);
    return UralSurface(mix(gum,ivory,enamel),recess,gloss,alpha);
}

fn ural_lining(rest: vec3f, p: vec3f, tongue: bool) -> UralSurface {
    let raw_depth = smoothstep(50.,114.,p.z);
    let depth = raw_depth*mix(1.,sqrt(max(0.,raw_depth)),.35);
    let fleck = grain3(rest*vec3f(.56,.71,.44));
    let papilla = grain3(rest*vec3f(2.2,2.2,1.8));
    // Deep shadowed dark-oxblood oral cavity & tongue receding darkly into throat.
    let pigment = select(vec3f(.046,.016,.016),vec3f(.112,.038,.037),tongue);
    let rho = mix(vec3f(.009,.003,.003),pigment*(.68+.46*fleck+.24*papilla),depth);
    let access = mix(.20,.88,depth)*select(.66,.95,tongue);
    let gloss = select(.22,.44,tongue)*(.34+.66*depth)*(.52+.48*fleck);
    return UralSurface(rho,access,gloss,select(.115,.084,tongue));
}

// Beam response of wet mucosa and the rougher enamel. Apply visibility
// independently per source to keep glints inside the moving lip shadow.
fn ural_response(s: UralSurface, n: vec3f, v: vec3f, l: vec3f) -> vec3f {
    let h = v+l;
    let nh = saturate(dot(n,h)*inverseSqrt(max(1e-8,dot(h,h))));
    let nl = saturate(dot(n,l));
    let glint = s.gloss*pow(nh,2./(s.alpha*s.alpha))*smoothstep(0.,.22,nl);
    return s.rho*(.012+.64*nl)+glint;
}

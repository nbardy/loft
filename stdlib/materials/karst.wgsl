// Import ../noise/bcc_field.wgsl first.
// Weathered limestone. Positions, footprint, water clearance and relief are
// in metres. The enclosing form supplies its main bedding joint as
// (signed distance, strength, fraction filled with calcite, exposed wear).
// Positive distance is uphill. Use a local +Y-up frame for all queries.
struct Karst {
    albedo: vec3f,
    normal: vec3f,
    rough: f32,
    cavity: f32,
    coat: f32,
    height: f32,
    moss: f32,
    film_normal: vec3f,
    film_rough: f32,
}

// One scalar with its resolved surface gradient and the trace of the
// unresolved slope covariance. Scaling the mark by a scales lost by a².
struct km_Mark {
    value: f32,
    grad: vec3f,
    lost: f32,
    variance: f32,
}

fn km_tangent(v: vec3f, n: vec3f) -> vec3f {
    return v - n * dot(v, n);
}

// Four lattice corners at once. The integer mixer follows noise/value3.
fn km_random(ids: vec4u) -> vec4f {
    var k = (ids ^ (ids >> vec4u(16u))) * 0x7feb352du;
    k = (k ^ (k >> vec4u(15u))) * 0x846ca68bu;
    k = k ^ (k >> vec4u(16u));
    return vec4f(k >> vec4u(8u)) * (2. / 16777216.) - 1.;
}

fn km_address(p: vec3f, seed: u32) -> u32 {
    let v = bitcast<vec3u>(vec3i(floor(p))) * vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
    return v.x + v.y + v.z + seed;
}

// Centred quintic value field with the analytic gradient in cell units.
fn km_noise(p: vec3f, seed: u32) -> vec4f {
    let k = km_address(p,seed);
    let rows = vec4u(k,k+0x8da6b343u,k,k+0x8da6b343u) + vec4u(0u,0u,0xd8163841u,0xd8163841u);
    let a = km_random(rows);
    let b = km_random(rows + vec4u(0xcb1ab31fu));
    let f = fract(p);
    let t = f*f*f*(10. + f*(6.*f-15.));
    let dt = 30.*f*f*(1.-f)*(1.-f);
    let z = mix(a,b,t.z);
    let y = mix(z.xy,z.zw,t.y);
    let dx = y.y-y.x;
    let dy = mix(z.z-z.x,z.w-z.y,t.x);
    let dz = dot(b-a,vec4f(1.-t.x,t.x,1.-t.x,t.x)*vec4f(1.-t.y,1.-t.y,t.y,t.y));
    return vec4f(mix(y.x,y.y,t.x), dt*vec3f(dx,dy,dz));
}

fn km_band(p: vec3f, n: vec3f, freq: vec3f, seed: u32, fp: f32) -> km_Mark {
    let keep = 1.-smoothstep(.19,.79,fp*max(freq.x,max(freq.y,freq.z)));
    var s = vec4f(0.);
    if keep > 0. {
        let q=p*freq+vec3f(.317,.626,.193);
        // The streak and the broad bed use quintic interpolation.
        // Dense dissolution and grain use an isotropic site kernel with
        // matching energy to avoid aligned flat spots between crystals.
        if max(freq.x,max(freq.y,freq.z))>32. {s=keep*bcc_noise(q,seed);}
        else {s=keep*km_noise(q,seed);}
    }
    // The derivative of the quintic fade has mean square 10/7. Each
    // transverse pair of interpolation weights contributes 181/231.
    // For centred uniform seeds the per-axis moment is 20/21*(181/231)^2.
    let projected = dot(freq*freq,max(vec3f(0.),1.-n*n));
    let removed = max(0.,1.-keep*keep);
    // The field itself has moment (181/231)³ / 3. A subpixel vein still
    // covers some of a pixel even after its underlying lattice vanishes.
    return km_Mark(s.x,km_tangent(s.yzw*freq,n),.58471454*projected*removed,
                   (181./231.)*(181./231.)*(181./231.)/3.*removed);
}

// Two cuts across the same beds. The non-axial frames keep the flat
// centres of a lattice from lining up through the whole size range.
const km_cut = mat3x3f(-.285714286,.428571429,.857142857,
                        .857142857,-.285714286,.428571429,
                        .428571429,.857142857,-.285714286);
fn km_oblique(p: vec3f, n: vec3f, freq: vec3f, seed: u32, fp: f32, rotation: mat3x3f) -> km_Mark {
    let field = km_band(rotation*p,rotation*n,freq,seed,fp);
    return km_Mark(field.value,transpose(rotation)*field.grad,field.lost,field.variance);
}

// Convolve exp(-d²/(2w²)) with a Gaussian. For the second moment, square
// the profile *before* filtering. Unresolved input slopes are assumed
// independent of the local field value. They still broaden the highlight.
fn km_profile(d: f32, g: vec3f, width: f32, variance: f32, lost: f32) -> km_Mark {
    let w2 = width*width;
    let a = w2+variance;
    let v = width*inverseSqrt(a)*exp(-.5*d*d/a);
    let mu = -d*v/a;
    let b = w2+2.*variance;
    let square = width*inverseSqrt(b)*exp(-d*d/b);
    let moment = square*(d*d/(b*b)+variance/(w2*b));
    return km_Mark(v,mu*g,max(0.,dot(g,g)*(moment-mu*mu)+lost*moment),max(0.,square-v*v));
}

fn km_vein(d: f32, g: vec3f, width: f32, fp: f32) -> km_Mark {
    return km_profile(d,g,width,fp*fp*dot(g,g)/12.,0.);
}

// Dissolved pockets are filled areas, so integrate the normal density
// once. A Gaussian PDF here would outline an island with an etched ring.
// The tanh approximation to the CDF errs by less than .00018.
fn km_pocket(a: km_Mark, b: km_Mark, level: f32, width: f32, fp: f32) -> km_Mark {
    let d = .81*a.value+.31*b.value-level;
    let g = .81*a.grad+.31*b.grad;
    let variance = .6561*a.variance+.0961*b.variance+fp*fp*dot(g,g)/12.;
    let w2 = width*width;
    let u = w2+variance;
    let v = w2+2.*variance;
    let x = d*inverseSqrt(u);
    let area = .5+.5*tanh(.79788456*x*(1.+.044715*x*x));
    let mu = .39894228*exp(-.5*x*x)*inverseSqrt(u);
    let second = .15915494*exp(-d*d/v)*inverseSqrt(w2*v);
    let missing = .6561*a.lost+.0961*b.lost;
    let spread = max(0.,second-mu*mu)*dot(g,g)+missing*second;
    return km_Mark(area,mu*g,spread,area*(1.-area)*variance/u);
}

// An independent near-surface height field for eye and light ray queries.
// xyz = full local gradient (m/m), w = height (m). Two noise evaluations,
// no cell searches. The first cut follows bedding. The transverse cut
// interrupts its edge and leaves sloping remnants on the raised side.
// For a fixed footprint the derivative includes both cuts and their warp.
fn karst_crust(p: vec3f, seed: u32, fp: f32) -> vec4f {
    let bed = mat3x3f(vec3f(7.1,-2.7,3.6),vec3f(1.3,18.4,-2.2),vec3f(-4.4,1.7,8.3));
    let crosscut = mat3x3f(vec3f(23.1,-17.8,11.9),vec3f(28.3,24.7,-19.1),vec3f(-1.9,24.2,26.6));
    let a = km_noise(bed*p+vec3f(.72,.19,.33),seed+1019u);
    let b = km_noise(crosscut*p+vec3f(.24,.67,.48),seed+2017u);
    let ga = transpose(bed)*a.yzw;
    let gb = transpose(crosscut)*b.yzw;
    let small = 1.-smoothstep(.0038,.016,fp);
    let keep = 1.-smoothstep(.012,.046,fp);
    let d = a.x+.287*small*b.x;
    let dg = ga+.287*small*gb;
    // d / sqrt(d² + w²) makes a steep step. The complementary peak
    // w² / (d² + w²) cuts a narrow groove into the foot of the step.
    // Match footprint variance for a typical 21/m crossing and retain
    // the integrated area of that groove when its visible width grows.
    let width2 = .091*.091 + (21.*21./12.)*fp*fp;
    let inv = inverseSqrt(width2+d*d);
    let stepHeight = d*inv;
    let shape = width2*inv*inv;
    let slope = dg*(shape*inv);
    let depth = (.0069-.00156*small*b.x)*.091*inverseSqrt(width2);
    let gradient = .0042*ga+.0023*small*gb+(.0048+2.*depth*stepHeight)*slope
                 + (.00156*.091*inverseSqrt(width2)*small*shape)*gb;
    let h = .0042*a.x+.0023*small*b.x+.0048*stepHeight-depth*shape;
    return keep*vec4f(gradient,h);
}

// Shared by root placement and the visible bed. Keep the geometric normal
// and broad river level here so a change of LOD cannot move a colony.
fn karst_habitat(p: vec3f, n: vec3f, seed: u32, joint: vec4f, waterline: f32, humidity:f32) -> f32 {
    let coarse = km_noise(p*vec3f(4.8,6.9,3.7)+.285,seed+141u).x;
    let colony = km_noise((km_cut*p)*vec3f(15.7,12.8,18.1)-.831,seed+1871u).x;
    let hem = km_noise((transpose(km_cut)*p)*vec3f(47.1,42.8,36.4)+.536,seed+9127u).x;
    let shelf = (joint.x-.049)/.075;
    let ledge = joint.y*exp(-shelf*shelf);
    let foothold = smoothstep(-.25,.29,n.y+.296*humidity+.18*ledge+.096*colony+.061*hem);
    let damp = 1.-smoothstep(.15,.74,waterline);
    let scour = smoothstep(-.015,.091,waterline+.016*coarse);
    let soil = .338+.271*humidity+.334*smoothstep(.03,.76,n.y)+.154*damp+.217*ledge-.144*joint.w
             + .457*coarse+.262*colony+.127*hem;
    return foothold*scour*smoothstep(.419,.616,soil);
}

// The amplitudes are local material properties in metres. Treat them as
// constant inside the footprint and fold the residual slope energy once.
fn km_add(dst: ptr<function,km_Mark>, amplitude: f32, mark: km_Mark) {
    (*dst).value += amplitude*mark.value;
    (*dst).grad += amplitude*mark.grad;
    (*dst).lost += amplitude*amplitude*mark.lost;
}

fn km_rough(base: f32, lost: f32) -> f32 {
    let alpha = base*base;
    return min(1.,sqrt(sqrt(alpha*alpha+.5*max(0.,lost))));
}

// Stages 0–3 expose clean stone, mineral fabric, wetting and moss.
// The exposed geometry owns the principal seam. karst_crust is separate
// so the renderer can intersect and shade it once, without doubling tilt.
fn karst(p: vec3f, n: vec3f, seed: u32, joint: vec4f, fp: f32,
         waterline: f32, treatment: f32, humidity:f32) -> Karst {
    let clean = vec3f(.157,.137,.111);
    if treatment <= 0. { return Karst(clean,n,.8,1.,0.,0.,0.,n,.26); }
    let detail = clamp(treatment,0.,1.);
    let wetting = clamp(treatment-1.,0.,1.);
    let growth = clamp(treatment-2.,0.,1.);

    // The main seam follows the warped distance on the actual stone. Its
    // slope uses the mean dip of bedrock_joint, held locally constant.
    let along = normalize(vec3f(1.,.116,0.));
    let up = normalize(vec3f(-.116,1.,.064));
    let basis = mat3x3f(along,up,cross(along,up));
    let q = transpose(basis)*p;
    let face = transpose(basis)*n;
    let family = km_random(vec4u(seed)+vec4u(257u,73u,419u,81u));
    let beds = km_band(q,face,vec3f(5.3,13.4,4.2),seed+31u,fp);
    let rind = km_band(q,face,vec3f(16.8,39.6,19.2),seed+83u,fp);
    let chip = km_oblique(q,face,vec3f(56.1,82.,64.8),seed+1071u,fp,km_cut);
    let spar = km_oblique(q,face,vec3f(117.,162.,143.),seed+641u,fp,transpose(km_cut));
    let grit = km_band(q,face,vec3f(316.,472.,384.),seed+923u,fp);
    let salt = km_oblique(q,face,vec3f(823.,1067.,1257.),seed+381u,fp,km_cut);
    // At the 96 mm chart scale feldspar grains are a few pixels across.
    // At bank scale their lost slopes affect roughness only.
    let flour = km_oblique(q,face,vec3f(2491.,2131.,2863.),seed+569u,fp,transpose(km_cut));
    let wear = joint.w;
    let porous = smoothstep(-.42,.35,.77*rind.value+.46*beds.value-.22*wear+.136*family.x);
    let vug = km_pocket(chip,spar,.44,.154,fp);
    let crystal = km_pocket(grit,salt,.48,.171,fp);

    // Early deposits occupy interrupted ribbons. Vary layer spacing per
    // stone and offset each ribbon within its interval. Warp the coordinate
    // *before* picking the bed, keeping the two interval ends far from a lip.
    let pitch = .153+.035*family.y;
    let dip = vec3f(.056*family.z,1.,.094*family.w);
    let u = dot(q,dip)+.021*beds.value+.006*rind.value+.0017*chip.value+.074*family.x;
    let du = km_tangent(dip,face)+.021*beds.grad+.006*rind.grad+.0017*chip.grad;
    let row = i32(round(u/pitch));
    let local = km_random(vec4u(bitcast<u32>(row)+seed)+vec4u(67u,863u,263u,53u));
    let offset = u-pitch*(f32(row)+.153*local.x);
    let lap = km_vein(offset,du,.0092+.0029*local.y,fp);
    let rim = km_vein(offset+.011+.003*local.y,du,.0026+.00074*local.z,fp);
    let intact = smoothstep(-.47,.31,.61*beds.value-.312*chip.value+.39*local.w+.11);
    let band = lap.value*intact;
    let scale = rim.value*(1.-.58*intact);

    // A younger oblique break runs through the bands. Silica fills short
    // stretches while the adjacent open lip collects an iron stain.
    let axis = normalize(vec3f(.847+.24*family.z,.417+.29*family.w,-.24+.45*family.x));
    let spacing = .198+.045*family.w;
    let s = dot(q,axis)+.018*beds.value+.0052*rind.value+.00121*chip.value+.00047*spar.value;
    let ds = km_tangent(axis,face)+.018*beds.grad+.0052*rind.grad+.00121*chip.grad+.00047*spar.grad;
    let id = i32(round(s/spacing));
    let shift = km_random(vec4u(bitcast<u32>(id)+seed)+vec4u(313u,37u,983u,57u));
    // Breaks arrest at bedding contacts. Keep the central vein, but
    // stagger the start and end of successive breaks along strike.
    let cut = s-spacing*(f32(id)+.294*shift.x);
    let side = normalize(vec3f(-axis.y,axis.x,.13*shift.w));
    let length_m = .14+.36*(.5+.5*shift.y);
    let fracture_s = dot(q,side)+.44*shift.z+.035*beds.value;
    let taper = 1.-smoothstep(.49,1.,abs(fracture_s)/length_m);
    let vein = km_vein(cut,ds,.00193+.00095*shift.y,fp);
    let stain = km_vein(cut+.004,ds,.0087,fp);
    let bridge = smoothstep(-.45,.36,.72*beds.value-.62*rind.value+.32*shift.z);
    let sealed = taper*vein.value*bridge;
    let split = taper*vein.value*(1.-bridge);

    // At the centre of a fully open, resolved main joint the deposit raises
    // the surface by 3.6 mm and restores visibility from .50 to 1.00.
    let seam = km_vein(joint.x,km_tangent(vec3f(0.,1.,0.),face),.0041+.0022*wear,fp);
    let coverage = min(1.,joint.y*seam.value);
    let fill = joint.z;
    let lift = joint.y*mix(-.0028,.0008,fill);
    let fringe = (joint.x+.022)/.026;
    let rust = (1.-fill)*joint.y*exp(-fringe*fringe);
    let ore = smoothstep(-.62,.68,.77*beds.value+.51*rind.value+.23*chip.value+.23*family.x);
    let iron = smoothstep(.18,.73,.58*beds.value-.79*rind.value+.23*chip.value+.12*family.z);
    let ochre = min(1.,.64*iron+.65*rust+.54*taper*stain.value*(1.-bridge));
    let pocket = vug.value*(.42+.58*porous);
    let dark = max(max(.82*scale,.86*split),max(.76*pocket,.54*coverage*(1.-fill)));
    let light = clamp(coverage*fill+.84*sealed+.35*band+.48*crystal.value*(1.-porous),0.,1.);
    let limestone = mix(vec3f(.041,.046,.042),vec3f(.198,.161,.109),ore);
    var body = mix(limestone,vec3f(.269,.193,.117),.63*band);
    body = mix(body,vec3f(.184,.079,.021),ochre);
    body = mix(body,vec3f(.022,.021,.015),dark);
    let calcite = vec3f(.459,.389,.268)*(.95+.14*chip.value+.11*grit.value);
    body = mix(body,calcite,light);
    body *= (1.+.157*family.y)*(1.+.313*chip.value+.206*spar.value+.151*grit.value+.139*salt.value+.149*flour.value);
    let vacancy = max(.65*pocket,max(.55*scale,.68*split));
    var cavity = mix(1.-vacancy,.50+.50*fill,coverage);
    var rough = mix(.78+.094*porous-.105*wear+.063*chip.value,.466,light);

    // Dissolved stone carries a broad stain above the continuous film.
    // Fine vertical streaks follow the lower side of open breaks.
    let streak = km_band(p,n,vec3f(23.,3.2,18.3),seed+193u,fp);
    let tide = waterline-.043*porous-.023*streak.value;
    let capillary = 1.-smoothstep(.025,.227,tide);
    let trace = 1.-smoothstep(.016,.073,joint.x);
    let drain = trace*joint.y*(1.-fill)*smoothstep(-.23,.56,streak.value+.42*rind.value);
    let wet = wetting*max(capillary,.91*drain);
    let air = smoothstep(-.039,.024,waterline);
    body *= 1.-wet*(.269+.166*air);
    rough -= .094*wet;
    var coat = air*wetting*max(1.-smoothstep(.008,.135,tide),.81*drain);

    var relief: km_Mark;
    km_add(&relief,.00252,beds);
    km_add(&relief,.00162,rind);
    km_add(&relief,.00097,chip);
    km_add(&relief,.00048,spar);
    km_add(&relief,.000171,grit);
    km_add(&relief,.000072,salt);
    km_add(&relief,.000042,flour);
    km_add(&relief,-.00094-.00114*porous,vug);
    km_add(&relief,.000245-.00049*porous,crystal);
    km_add(&relief,.00239*intact,lap);
    km_add(&relief,-.00214*(1.-.58*intact),rim);
    km_add(&relief,taper*(-.00184+.00284*bridge),vein);
    km_add(&relief,lift,seam);

    // The air-water interface bridges the sharpest socket walls. Keep
    // a separate residual with the *squared* transmitted slope amplitude.
    let follow = .086+.051*(1.-coat);
    let filmN = normalize(n-follow*(basis*relief.grad)-.00081*streak.grad);
    let filmLost = follow*follow*relief.lost+.00081*.00081*streak.lost;
    let filmR = km_rough(.257-.105*coat+.038*porous,filmLost);
    var moss = 0.;
    if growth > 0. {
        let habitat = karst_habitat(p,n,seed,joint,waterline,humidity);
        let felt = km_oblique(q,face,vec3f(33.2,46.8,38.7),seed+929u,fp,transpose(km_cut));
        let tips = km_oblique(q,face,vec3f(169.,267.,219.),seed+809u,fp,km_cut);
        let crown = km_pocket(felt,chip,.347,.227,fp);
        let fuzz = km_pocket(spar,tips,.314,.194,fp);
        // Sharper islands with an irregular, porous margin. The root
        // probability stays attached to the broad colony as tips minify.
        let hem = .128*felt.value+.095*chip.value+.093*tips.value;
        moss = growth*smoothstep(.043,.809,habitat+hem*4.*habitat*(1.-habitat));
        let fresh = smoothstep(-.48,.64,.56*rind.value+.67*felt.value+.35*chip.value-.28*wear+.092*family.z);
        let velvet = mix(vec3f(.008,.019,.0027),vec3f(.074,.126,.012),fresh);
        let fleck = clamp(.53*crown.value+.39*fuzz.value+.18*fresh,0.,1.);
        let golden = mix(vec3f(.048,.101,.011),vec3f(.154,.212,.021),fresh);
        let leaf = mix(velvet,golden,fleck)*(.924+.256*spar.value+.287*tips.value+.177*grit.value);
        body = mix(body,leaf,moss);
        cavity = mix(cavity,.66+.21*crown.value+.122*fuzz.value,moss);
        rough = mix(rough,.913,moss);
        coat *= 1.-moss;
        var pad: km_Mark;
        km_add(&pad,.0041,felt);
        km_add(&pad,.0023,chip);
        km_add(&pad,.00314,crown);
        km_add(&pad,.00127,fuzz);
        km_add(&pad,.00077,tips);
        let delta = pad.grad-relief.grad;
        relief.lost = mix(relief.lost,pad.lost,moss)+moss*(1.-moss)*dot(delta,delta);
        relief.grad = mix(relief.grad,pad.grad,moss);
        relief.value = mix(relief.value,.0057+pad.value,moss);
    }
    let ns = normalize(n-detail*(basis*relief.grad));
    let r = km_rough(mix(.8,rough,detail),detail*detail*relief.lost);
    return Karst(mix(clean,body,detail),ns,r,mix(1.,cavity,detail),coat,
                 detail*relief.value,moss,filmN,filmR);
}

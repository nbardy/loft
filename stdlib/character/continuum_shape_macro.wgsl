// Mesoscale skin relief over the smooth GNM neutral cage, before expression
// deltas and skinning. Use exterior skin only, excluding mouth bag, inner lids,
// nostril interiors, teeth and globes. Rest mm, +X subject left, +Y up, +Z nose.
//
// let a = shpm_eval_macro_anatomy(p, n, SHPM_Archetype(), 58.0, SHPM_Expression());
// let position = p + n * a.disp_mm;
// let normal = normalize(n + a.d_normal);
//
// Use the normal correction on the original surface, or recompute normals
// on the displaced mesh. Applying both would count the slopes twice.

struct SHPM_Archetype {
    // Register a fitted neutral to the template. Zero gives GNM eye midpoint
    // (0,302,95), half eye spacing 32, eye-to-mouth 69. Example: +0.1 in
    // size_delta.x puts cheek and orbital landmarks 10% farther out.
    eye_midpoint_delta_mm: vec3f,
    size_delta: vec3f, // fractional width, height, depth changes [-0.4,0.4]
    malar: f32,        // independent sculpt biases [-1,1]
    brow: f32,
    jaw: f32,
    fullness: f32,
    silvan: f32,       // [0,1] high arch and pointed superior helix
    orc: f32,          // [0,1] brow, gonion and paired tusk buttresses
}

// Local normalized muscle activations, e.g. interpolate left/right controls
// across the rest midline for a unilateral smile. Zero is fully relaxed.
struct SHPM_Expression {
    smile: f32,
    squint: f32,
    brow_raise: f32,
    brow_knit: f32,
    nose_scrunch: f32,
    chin_raise: f32,
}

struct SHPM_Anatomy {
    disp_mm: f32,           // positive along unit n_geo
    d_normal: vec3f,        // tangent correction in the same rest frame
    fat_thickness_mm: f32,  // local subcutaneous pad estimate
    bone_proximity: f32,    // [0,1] exposed skeletal support
    crease_sharpness: f32,  // [0,1] localized compression valleys
}

struct SHPM_Aging {
    years: f32,
    weights: vec4f,         // coherent volume weights for ages 8, 24, 58, 90
    detail_weights: vec4f,  // equal-power weights for independent residuals
    deflation: f32,
    ptosis: f32,
    crease_gain: f32,
}

struct SHPM_Strain {
    epsilon: vec3f, // synthetic Green strain (xx, yy, xy) in rest XY, compression negative
    fold_mm: vec4f, // total fold height, then its spatial gradient. Included in SHPM_Anatomy.
    crease_sharpness: f32,
}

// Nobody's skewed age intervals, with a quadratic ease at both ends.
// The middle has slope 1/(1-k), so the whole ramp integrates to unit rise.
fn shpm_age_interval(t: f32, skew: f32) -> f32 {
    let v = saturate(t);
    let u = v + skew*v*(1.0-v);
    let k = 0.16;
    if (u < k) { return u*u / (2.0*k*(1.0-k)); }
    if (u > 1.0-k) { return 1.0 - (1.0-u)*(1.0-u) / (2.0*k*(1.0-k)); }
    return (u-0.5*k)/(1.0-k);
}

fn shpm_eval_aging(age_years: f32) -> SHPM_Aging {
    let y = clamp(age_years, 8.0, 90.0);
    let a = shpm_age_interval((y-8.0)/16.0, 0.12);
    let b = shpm_age_interval((y-24.0)/34.0, 0.0);
    let c = shpm_age_interval((y-58.0)/32.0, 0.28);
    let w = vec4f(1.0-a, a-b, b-c, c);
    // Only uncorrelated detail loses variance in a linear morph. Normalizing
    // the low-frequency shape too would inflate the skull between anchors.
    return SHPM_Aging(y, w, w*inverseSqrt(dot(w,w)), 0.62*w.z + w.w,
                     dot(w, vec4f(0,0.08,1,2.2)), dot(w, vec4f(0,0.1,1,1.6)));
}

// yKir in years. Normalize to the mature template, but start with *zero*
// permanent relief. The earliest onset used here is 28 (zero through 24).
fn shpm_y_kir(age: SHPM_Aging, onset_years: f32) -> f32 {
    let lo = onset_years - 4.0;
    let hi = onset_years + 22.0;
    let gain = smoothstep(lo, hi, age.years) / max(0.05, smoothstep(lo, hi, 58.0));
    return min(1.5 + 0.4*age.weights.w, gain);
}

// A scalar field is packed (value, gradient.xyz) in the mirrored template.
// Product rule applies to masks and profile modulation as well as heights.
fn shpm_mul(a: vec4f, b: vec4f) -> vec4f {
    return vec4f(a.x*b.x, a.yzw*b.x + b.yzw*a.x);
}

fn shpm_ramp(a: vec4f, lo: f32, hi: f32) -> vec4f {
    let t = saturate((a.x-lo)/(hi-lo));
    return vec4f(t*t*(3.0-2.0*t), a.yzw*(6.0*t*(1.0-t)/(hi-lo)));
}

fn shpm_radius2(p: vec3f, center: vec3f, radii: vec3f) -> vec4f {
    let v = (p-center)/radii;
    return vec4f(dot(v,v), 2.0*v/radii);
}

// Compact C3 kernels. A radius is approximately the 1/e half-width,
// with exactly zero support beyond twice that distance.
fn shpm_falloff(q: vec4f) -> vec4f {
    let t = max(0.0, 1.0-0.25*q.x);
    return vec4f(t, -q.yzw) * (t*t*t);
}

fn shpm_pad(p: vec3f, center: vec3f, radii: vec3f) -> vec4f {
    return shpm_falloff(shpm_radius2(p, center, radii));
}

fn shpm_band(d: vec4f, width: f32) -> vec4f {
    return shpm_falloff(shpm_mul(d,d)/(width*width));
}

struct SHPM_Chart {
    p: vec3f,
    jac: vec3f,
    skin: vec4f,
}

fn shpm_chart(p_mm: vec3f, a: SHPM_Archetype) -> SHPM_Chart {
    let origin = vec3f(0,302,95);
    let inv = vec3f(1.0)/(1.0 + clamp(a.size_delta, vec3f(-0.4), vec3f(0.4)));
    let q = (p_mm-origin-a.eye_midpoint_delta_mm)*inv + origin;
    // A narrow quadratic join prevents the mirror from cutting a highlight
    // seam through the chin and glabella. Exactly |x| outside ±1.5 mm.
    let e = max(0.0, 1.5-abs(q.x));
    let p = vec3f(abs(q.x) + e*e/3.0, q.yz);
    let jac = inv * vec3f(clamp(q.x/1.5,-1.0,1.0), 1, 1);
    let orbit = shpm_radius2(p, vec3f(32,301,108), vec3f(15,7,23));
    let seal = shpm_radius2(p, vec3f(0,233,132), vec3f(26,6,25));
    let skin = shpm_mul(shpm_ramp(orbit,0.96,1.80), shpm_ramp(seal,1.0,1.85));
    return SHPM_Chart(p, jac, skin);
}

// Inés foldPair. Positive d points into the raised bank. The derivative
// includes both lobes, avoiding a second displaced sampling of the cage.
fn shpm_fold_pair(d: vec4f, width: f32) -> vec4f {
    let u = d.x/width;
    let v = u-1.48;
    let bank = 0.79*exp(-0.42*v*v);
    let valley = exp(-1.71*u*u);
    return vec4f(bank-valley, d.yzw*((3.42*u*valley-0.84*v*bank)/width));
}

// A smile rolls the lateral fat pad up over a tethered groove. The lip
// side stays flat even when a strong key skims along that side of the face.
fn shpm_cheek_shelf(d: vec4f) -> vec4f {
    let bank = shpm_band(d-vec4f(3.6,0,0,0), 4.1);
    return 0.92*shpm_mul(shpm_ramp(d,0.0,3.3), bank) - shpm_band(d,1.85);
}

// Add a fold and the compressive dyad perpendicular to its centerline.
// The broad strain field also drives fine skin detail away from the groove.
fn shpm_buckle(out_folds: ptr<function, SHPM_Strain>, age: SHPM_Aging, jac: vec3f,
              d: vec4f, along: vec4f, envelope: vec4f, profile: vec4f,
              onset: f32, rest_mm: f32, flex_mm: f32, load: f32) {
    if (envelope.x <= 0.0) { return; }
    let axis = d.yz*jac.xy;
    let stress = load * envelope.x * shpm_band(d,5.6).x / max(1e-6,dot(axis,axis));
    (*out_folds).epsilon -= stress*vec3f(axis.x*axis.x, axis.y*axis.y, axis.x*axis.y);

    let compression = 0.18*(1.0-exp(-load/0.18));
    let response = smoothstep(0.02,0.115,compression) * smoothstep(16.0,29.0,age.years);
    let depth = rest_mm*age.crease_gain*shpm_y_kir(age,onset) + flex_mm*response;
    if (depth <= 0.0) { return; }

    // Four orthogonal frequency components have equal long-run variance.
    // Keep the underlying furrow stationary as the fine residual matures.
    let freq = vec4f(0.37,0.53,0.76,0.97);
    let phase = freq*along.x + vec4f(0.4,2.1,1.2,4.7);
    let w = 0.13*age.detail_weights;
    let gain = vec4f(1.0+dot(w,sin(phase)), along.yzw*dot(w*freq,cos(phase)));
    let relief = depth*shpm_mul(shpm_mul(profile,envelope),gain);
    (*out_folds).fold_mm += relief;
    (*out_folds).crease_sharpness = max((*out_folds).crease_sharpness, -relief.x/0.85);
}

fn shpm_folds(chart: SHPM_Chart, age: SHPM_Aging, expr: SHPM_Expression) -> SHPM_Strain {
    let p = chart.p;
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let smile = saturate(expr.smile);
    let squint = saturate(expr.squint);
    let knit = saturate(expr.brow_knit);
    let scrunch = saturate(expr.nose_scrunch);
    var f: SHPM_Strain;

    // Frontalis compresses vertically. Corrugators create paired oblique
    // pleats, distinct from the three transverse procerus folds below.
    let forehead = shpm_pad(p,vec3f(0,339,101),vec3f(37,23,29));
    if (forehead.x > 0.0) {
        for (var i=0; i<3; i++) {
            let j = f32(i);
            let d = y - vec4f(330.0+8.0*j+0.55*j*j,0,0,0) + (0.0032+0.0006*j)*shpm_mul(x,x);
            shpm_buckle(&f,age,chart.jac,d,x,forehead,shpm_fold_pair(d,1.8),
                       34.0+4.0*j,0.40,0.46,0.18*saturate(expr.brow_raise));
        }
    }
    let brow = shpm_pad(p,vec3f(5,319,116),vec3f(9,12,23));
    let knit_d = x - vec4f(4.3,0,0,0) - 0.145*(y-vec4f(319,0,0,0));
    shpm_buckle(&f,age,chart.jac,knit_d,y,brow,shpm_fold_pair(knit_d,1.85),
               30.0,0.50,0.68,0.21*knit+0.045*scrunch);
    let bridge = shpm_pad(p,vec3f(0,302,124),vec3f(9,11,21));
    if (bridge.x > 0.0) {
        for (var i=0; i<3; i++) {
            let d = y-vec4f(296.0+5.7*f32(i),0,0,0) + 0.020*shpm_mul(x,x);
            shpm_buckle(&f,age,chart.jac,d,x,bridge,shpm_fold_pair(d,1.6),
                       45.0,0.17,0.43,0.17*scrunch+0.07*knit);
        }
    }

    // Crow's feet fan from the lateral canthus and turn around the orbit.
    let lateral = x-vec4f(45,0,0,0);
    let fan = shpm_mul(shpm_ramp(lateral,0.0,5.0),shpm_pad(p,vec3f(54,299,89),vec3f(10,13,23)));
    if (fan.x > 0.0) {
        for (var i=0; i<3; i++) {
            let j = f32(i)-1.0;
            let d = y-vec4f(299.4+1.65*j,0,0,0) - 0.35*j*lateral - 0.009*shpm_mul(lateral,lateral);
            shpm_buckle(&f,age,chart.jac,d,lateral,fan,shpm_fold_pair(d,1.6),
                       39.0+5.0*abs(j),0.39,0.49,0.16*squint+0.095*smile);
        }
    }

    // Alar root to commissure. Curve back medially below the corner.
    let t = y-vec4f(231,0,0,0);
    let groove = x-vec4f(31.6,0,0,0) + 0.11*t + 0.0055*shpm_mul(t,t);
    let cheek = shpm_pad(p,vec3f(28,245,123),vec3f(17,23,23));
    shpm_buckle(&f,age,chart.jac,groove,t,cheek,shpm_cheek_shelf(groove),
               28.0,0.88,0.98,0.18*smile+0.085*scrunch+0.035*squint);
    let mental = vec4f(213,0,0,0)-y + 0.006*shpm_mul(x,x);
    let chin = shpm_pad(p,vec3f(0,213,129),vec3f(19,10,20));
    shpm_buckle(&f,age,chart.jac,mental,x,chin,shpm_fold_pair(mental,2.5),
               36.0,0.43,0.62,0.18*saturate(expr.chin_raise));

    // sinirla on the trace bounds both principal compressions and preserves
    // the tensor's axes when multiple action units fire at the same point.
    f.epsilon *= chart.skin.x;
    let tr = -f.epsilon.x-f.epsilon.y;
    if (tr > 0.0001) { f.epsilon *= 0.18*(1.0-exp(-tr/0.18))/tr; }
    let h = shpm_mul(chart.skin,f.fold_mm);
    f.fold_mm = vec4f(h.x,h.yzw*chart.jac);
    f.crease_sharpness = saturate(f.crease_sharpness*chart.skin.x);
    return f;
}

// Independent access for a strain map. The expression tensor is zero at
// rest even when the older skin retains a permanent crease.
fn shpm_eval_kivrim_strain(p_mm: vec3f, archetype_params: SHPM_Archetype,
                          age_years: f32, expr_weights: SHPM_Expression) -> SHPM_Strain {
    return shpm_folds(shpm_chart(p_mm,archetype_params), shpm_eval_aging(age_years), expr_weights);
}

fn shpm_eval_macro_anatomy(p_mm: vec3f, n_geo: vec3f, archetype_params: SHPM_Archetype,
                          age_years: f32, expr_weights: SHPM_Expression) -> SHPM_Anatomy {
    let a = archetype_params;
    let chart = shpm_chart(p_mm,a);
    let age = shpm_eval_aging(age_years);
    let folds = shpm_folds(chart,age,expr_weights);
    let p = chart.p;
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let z = vec4f(p.z,0,0,1);
    let n = n_geo*inverseSqrt(max(dot(n_geo,n_geo),1e-12));
    let elf = saturate(a.silvan);
    let orc = saturate(a.orc);
    let fat = clamp(a.fullness,-1.0,1.0);
    let child = age.weights.x;
    let adult = 1.0-child;
    let lean = age.deflation - 0.65*fat;
    let smile = saturate(expr_weights.smile);
    let squint = saturate(expr_weights.squint);

    // Fixed zygomatic buttress and receding arch. Shear the ridge along Z
    // so the cheekbone turns toward the ear on the profile as well as front.
    let arch_d = x-vec4f(58,0,0,0) + 0.39*(z-vec4f(76,0,0,0));
    let arch = shpm_mul(shpm_band(arch_d,10.0),shpm_pad(p,vec3f(58,278+3*elf,76),vec3f(24,7,30)));
    let malar = shpm_pad(p,vec3f(46,274+4*elf,102),vec3f(16,10,23));
    let temple = shpm_pad(p,vec3f(68,307,59),vec3f(13,22,25));
    let prominence = 0.55+0.95*adult+0.94*clamp(a.malar,-1.0,1.0)+1.7*elf;
    var h = prominence*(malar+0.78*arch) - (0.45+0.86*adult+1.32*lean+0.45*elf)*temple;

    // The mobile pad slides below its bony origin. Deflate the high cheek
    // and redistribute volume into the lower shelf and jowl, independently
    // of line depth. A smile or a squint lifts the pad back up.
    let drop = 4.2*age.ptosis - 4.6*smile - 2.1*squint;
    let pad = shpm_pad(p,vec3f(37,264-drop,113),vec3f(18,16,23));
    let buccal = shpm_pad(p,vec3f(50,247,89),vec3f(16,19,27));
    let jowl = shpm_pad(p,vec3f(39,216-3*age.ptosis,101),vec3f(17,15,25));
    let chin = shpm_pad(p,vec3f(0,202,126),vec3f(21,10,19));
    h += (1.06+1.15*child-0.95*lean+0.58*smile)*pad;
    h += (1.15*child-1.54*adult-1.63*lean-0.68*elf)*buccal;
    h += (1.05*age.ptosis+0.65*fat)*jowl + (0.52+0.78*saturate(expr_weights.chin_raise))*chin;

    // Supraorbital overhang, the recessed socket below it, and the
    // orbicularis oculi roll above the curving medial tear trough.
    let u = x-vec4f(27,0,0,0);
    let brow_d = y-vec4f(318,0,0,0)-0.14*u+0.010*shpm_mul(u,u);
    let ridge = shpm_mul(shpm_band(brow_d,6.0),shpm_pad(p,vec3f(27,318,109),vec3f(26,16,25)));
    let socket = shpm_pad(p,vec3f(31,310,105),vec3f(21,6,21));
    let trough_d = y-vec4f(285.6,0,0,0)+0.27*u-0.017*shpm_mul(u,u);
    let orbit = shpm_pad(p,vec3f(30,287,109),vec3f(16,13,22));
    let trough = shpm_mul(shpm_band(trough_d,2.9),orbit);
    let bag = shpm_mul(shpm_band(trough_d-vec4f(4.7-0.42*age.ptosis,0,0,0),3.5),orbit);
    h += (0.54+0.95*adult+clamp(a.brow,-1.0,1.0)+3.35*orc)*ridge;
    h -= (0.46+0.64*lean+0.50*orc)*socket;
    h += (0.14+0.57*age.ptosis+0.56*squint+0.27*smile)*bag - (0.31*adult+0.84*age.deflation)*trough;

    // Gonion, mandibular border and the adjacent submental plane.
    let x2 = shpm_mul(x,x);
    let edge = y-vec4f(182,0,0,0)-0.0087*x2;
    // Terminate the parabola at the ramus. Its extrapolation otherwise
    // emerges again on the back of the ear where Z has become negative.
    let border = shpm_mul(shpm_band(edge,6.4),shpm_band(z-vec4f(119,0,0,0)+0.019*x2,24.0));
    let jaw = shpm_mul(border,shpm_ramp(-x,-67.0,-53.0));
    let angle = shpm_pad(p,vec3f(57,208,49),vec3f(10,15,19));
    let under = shpm_pad(p,vec3f(0,172,83),vec3f(30,14,24));
    let jaw_gain = 0.42+1.18*adult+0.85*clamp(a.jaw,-1.0,1.0)+1.34*orc;
    h += jaw_gain*(angle+0.66*jaw) + (1.24*age.ptosis+0.55*fat-0.92*adult)*under;

    // Sternal and clavicular heads of sternocleidomastoid diverge inferiorly.
    let scm_d = x-vec4f(19,0,0,0)-0.40*(y-vec4f(110,0,0,0));
    let neck = shpm_pad(p,vec3f(40,160,47),vec3f(30,50,30));
    let clavicle = scm_d - 0.145*(vec4f(225,0,0,0)-y);
    let cords = shpm_band(scm_d,5.8) + 0.61*shpm_band(clavicle,7.2) - 0.38*shpm_band(scm_d+vec4f(8,0,0,0),4.3);
    h += (0.42+0.94*adult+0.52*lean)*shpm_mul(neck,cords);

    // Project the superior pinna extension onto the local normal. Opposing
    // faces of thin cartilage then move together instead of inflating it.
    let tip = shpm_pad(p,vec3f(85,300,12),vec3f(9,16,15));
    let ear_axis = vec3f(0.45*sign(p_mm.x-a.eye_midpoint_delta_mm.x),0.84,-0.30);
    let tusk = shpm_pad(p,vec3f(19,219,130),vec3f(5.7,12,16));
    h += (8.0*elf*dot(ear_axis,n))*tip + 3.05*orc*tusk;
    let bulk = shpm_mul(h,chart.skin);
    let grad = bulk.yzw*chart.jac + folds.fold_mm.yzw;
    let d_normal = n*dot(n,grad) - grad;

    // Reuse the same moved pads for scattering thickness and skeletal reveal.
    let support = max(max(malar.x,arch.x), max(max(ridge.x,angle.x),max(jaw.x,tusk.x*orc)));
    let mobile = 4.8*pad.x + 5.7*buccal.x + 2.3*chin.x + 1.4*bag.x;
    let pad_mm = mobile*(1.0+0.31*child+0.36*fat-0.43*age.deflation);
    let sag_mm = (1.4+1.6*age.ptosis)*(jowl.x+0.75*under.x);
    let thickness = max(0.4, 2.4+0.7*fat+pad_mm+sag_mm-1.25*support-0.85*tip.x);
    let proximity = saturate((0.14+0.98*support+0.28*temple.x)/(1.0+0.12*thickness));
    return SHPM_Anatomy(bulk.x+folds.fold_mm.x,d_normal,thickness,proximity,folds.crease_sharpness);
}

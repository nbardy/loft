// Skeletal planes and skin relief on the smooth GNM cage, before expression
// deltas and skinning. Use exterior skin only, excluding mouth bag, inner lids,
// nostril interiors, teeth and globes. Rest mm, +X subject left, +Y up, +Z nose.
//
// let sculpt = shpm_eval_macro(p, n, shape, age, expression);
// let position = p + sculpt.delta_mm;
// let normal = normalize(n + sculpt.anatomy.d_normal);
//
// Use the normal correction on the original surface, or recompute normals
// on the displaced mesh. Applying both would count the slopes twice. For
// pre-sculpted cages subtract the neutral result at the authored age.
//
// For a fitted cage with the skeletal morph already baked, use instead:
//   rig:  shpm_eval_mesoscale(rest, n, shape, age, expression)
//   skin: shpm_eval_micro_folds(rest, n, shape, age, expression, fp_major_mm)
// Only the rig moves vertices. Pin every lid, lip and ear weight there.
// Shade the dry exterior lid up to the fragment guard, excluding wet tissue.
// Use the rest-space crease instead of adding the UV scar a second time.

// Subject ABI v2. The six control loops have 36 + 36 + 16 + 32 + 6 + 16
// edges. On denser cages classify by topology, never by mesh vertex index.
const SHPM_CC_EDGE_COUNT = 142u;
const SHPM_BROW_SHARPNESS = 0.48;
const SHPM_SCAR_BEVEL = 0.88;
const SHPM_SCAR_DEPTH_MM = 3.2;
const SHPM_GLOBE_CLEAR_MM = 0.35;

struct SHPM_Creases {
    lid_shelf: f32,       // anterior and posterior
    upper_tarsal: f32,
    alar_base: f32,
    nostril_rim: f32,
    vermilion: f32,
    nostril_lift_mm: f32,
    ear: vec3f,           // helix, antihelix, tragus
    philtrum: f32,
    nasolabial: f32,
    brow: f32,
    scar_bevel: f32,
}

const SHPM_BASE_CREASES = SHPM_Creases(1,.90,.60,.40,.35,1.25,vec3f(.30,.20,.25),1,1,0,0);
// The first five columns follow the subdivision baker's order. The rest
// control local lift, cartilage and relief independently of age.
// Fair 58, Dark 46, Silvan 28, Scarred 45, Elder 74.
const SHPM_CREASES = array<SHPM_Creases,5>(
    SHPM_Creases(1,  .90,.65,.40,.35,1.5,vec3f(.30,.20,.25),.85,1.00,0,0),
    SHPM_Creases(1,  .92,.70,.46,.42,1.2,vec3f(.32,.22,.25),1.1, .78,0,0),
    SHPM_Creases(.95,.92,.55,.34,.36, .8,vec3f(.75,.35,.28),.95, .18,0,0),
    SHPM_Creases(1,  .85,.78,.55,.30,1.6,vec3f(.45,.30,.30),.50, .85,SHPM_BROW_SHARPNESS,SHPM_SCAR_BEVEL),
    SHPM_Creases(.96,.94,.52,.36,.28,1.0,vec3f(.28,.20,.24),.55,1.15,0,0)
);

// Ordinals in the compact control-edge stream, before subdivision. The
// contact ring at the wet lip seal and the deep socket stay untagged.
fn shpm_cc_sharpness(edge: u32, c: SHPM_Creases) -> f32 {
    if (edge < 72u) { return c.lid_shelf; } // 0..35 anterior, 36..71 posterior
    if (edge < 88u) { return c.upper_tarsal; }
    if (edge < 120u) { return c.vermilion; }
    if (edge < 126u) { return c.alar_base; }
    if (edge < SHPM_CC_EDGE_COUNT) { return c.nostril_rim; }
    return 0.0;
}

// Semi-sharp Catmull-Clark. Use s=9 on open edges at every level.
// Interior example: shpm_cc_weights(shpm_cc_sharpness(edge,c)).
struct SHPM_CCWeights {
    sharpness: f32,        // midpoint contribution
    bevel: f32,            // weight of each adjacent face centroid
    child_sharpness: f32,  // propagate to both halves of an interior edge
}

fn shpm_cc_weights(s: f32) -> SHPM_CCWeights {
    let t = saturate(s);
    return SHPM_CCWeights(t,0.25*(1.0-t),max(0.0,s-1.0));
}

fn shpm_cc_edge(a: vec3f, b: vec3f, left: vec3f, right: vec3f, w: SHPM_CCWeights) -> vec3f {
    return (0.5-w.bevel)*(a+b) + w.bevel*(left+right);
}

// Accumulate opposite endpoints and sharpness over positive tags only.
// A lone dart stays smooth. Three or more incident tags pin a corner.
fn shpm_cc_vertex(p: vec3f, smooth_point: vec3f, tagged_sum: vec3f,
                  sharpness_sum: f32, count: u32) -> vec3f {
    if (count < 2u) { return smooth_point; }
    let crease = select(p, 0.75*p + 0.125*tagged_sum, count == 2u);
    return mix(smooth_point, crease, saturate(sharpness_sum/f32(count)));
}

// The bow is the excess Z at half closure. Apply globe contact afterwards.
fn shpm_lid_sweep(p_mm: vec3f, blink_w: f32, sweep_xyz: vec3f, bulge_z: f32) -> vec3f {
    let w = saturate(blink_w);
    return p_mm + w*(sweep_xyz + vec3f(0,0,4.0*(1.0-w)*bulge_z));
}

// After all pose and sculpt deltas, on exterior skin with lid == 0 only.
// Pass SHPM_GLOBE_CLEAR_MM. The fitted lids keep their own contact solver.
fn shpm_globe_guard_mm(p_mm: vec3f, eye_c: vec3f, globe_r: f32, cap_z: f32,
                       cornea_r: f32, clear_mm: f32) -> vec3f {
    let clearance = max(0.0,clear_mm);
    let r = globe_r + clearance;
    var q = p_mm-eye_c;
    let d2 = dot(q,q);
    var p = p_mm;
    if (d2 < r*r) {
        q = select(vec3f(0,0,r),q*(r*inverseSqrt(max(d2,1e-12))),d2 > 1e-12);
        p = eye_c+q;
    }
    // Re-evaluate the cap at the projected XY. Never pull the back of the
    // head through the eye or round-trip a point already clear of both.
    let cap2 = cornea_r*cornea_r-dot(q.xy,q.xy);
    if (q.z >= 0.0 && cap2 > 0.0) {
        p.z = max(p.z,eye_c.z+cap_z+sqrt(cap2)+clearance);
    }
    return p;
}

// Gate the entire residual, including the nonzero mean of DrapeBasis.
fn shpm_tusk_drape_delta(raw_drape_mm: vec3f, has_tusks: u32) -> vec3f {
    return select(vec3f(0), raw_drape_mm, has_tusks == 1u);
}

struct SHPM_Archetype {
    // Register a fitted neutral to the template. Zero gives eye midpoint
    // (0,302,95), half eye spacing 32, eye-to-mouth 69. A width delta
    // of +0.1 puts cheek landmarks 10% farther out, with eyes pinned.
    eye_midpoint_delta_mm: vec3f,
    size_delta: vec3f, // fractional width, height, depth changes [-0.4,0.4]
    malar: f32,        // signed sculpt biases [-1,1]
    brow: f32,
    jaw: f32,
    fullness: f32,
    silvan: f32,       // [0,1] high arch and pointed superior helix
    orc: f32,          // [0,1] brow, gonion and paired tusk buttresses
}

// Pass the same geodesic distance from the superior helix on both faces
// of a cartilage pair. A common translation preserves their separation.
fn shpm_pinna_sweep_mm(tip_distance_mm: f32, a: SHPM_Archetype) -> vec3f {
    let reach = 22.0*saturate(a.silvan) + 5.5*saturate(a.orc);
    let w = 1.0-smoothstep(0.0,32.0,tip_distance_mm);
    return reach*w*vec3f(0,0.81915204,-0.57357644); // 35 degrees back from vertical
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

struct SHPM_Macro {
    delta_mm: vec3f,        // full rest-space XYZ, including folds
    anatomy: SHPM_Anatomy,  // disp_mm is the projection of delta_mm onto n_geo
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
    // Keep the skewed crossfades for independent texture keys. Tissue
    // loss, descent and permanent creasing need a nonzero rate through
    // the adult keys. Monotone Hermite interpolation preserves all four
    // fits. The harmonic slopes vanish on either side of a flat interval.
    let years = vec4f(8,24,58,90);
    let fit = array<vec3f,4>(vec3f(0),vec3f(0,.08,.10),vec3f(.62,1,1),vec3f(1,2.2,1.6));
    let ab = (fit[1]-fit[0])/16.0;
    let bc = (fit[2]-fit[1])/34.0;
    let cd = (fit[3]-fit[2])/32.0;
    let rate = array<vec3f,4>(vec3f(0),2.0*ab*bc/(ab+bc),2.0*bc*cd/(bc+cd),vec3f(0));
    let i = select(0u,select(1u,2u,y >= 58.0),y >= 24.0);
    let span = years[i+1u]-years[i];
    let t = (y-years[i])/span;
    let tissue = mix(fit[i],fit[i+1u],t*t*(3.0-2.0*t))
               + span*t*(1.0-t)*mix(rate[i],-rate[i+1u],t);
    return SHPM_Aging(y, w, w*inverseSqrt(dot(w,w)), tissue.x, tissue.y, tissue.z);
}

// yKir in years. Normalize to the mature template, but start with *zero*
// permanent relief. The earliest onset used here is 28 (zero through 24).
fn shpm_y_kir(age: SHPM_Aging, onset_years: f32) -> f32 {
    let lo = onset_years - 4.0;
    let hi = onset_years + 22.0;
    let gain = smoothstep(lo, hi, age.years) / max(0.05, smoothstep(lo, hi, 58.0));
    // The latest infraorbital line reaches 1.79. A moving ceiling
    // interrupted that ramp just after the mature key.
    return min(1.9, gain);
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

// Four ascending edges, with unit weight between the inner two.
fn shpm_window(q: vec4f, edges: vec4f) -> vec4f {
    return shpm_mul(shpm_ramp(q,edges.x,edges.y),shpm_ramp(-q,-edges.w,-edges.z));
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

// Raw dP/du, dP/dv in mm per unit UV, including scale and shear. For a
// chart displacement d, ds² = dot(d,metric.gram*d). For a height gradient
// dh/duv, the tangent slope is metric.dual * dh_duv. A collapsed chart
// contributes neither border relief nor slopes. Rest XYZ is still usable.
struct SHPM_UVMetric {
    gram: mat2x2f,
    dual: mat2x3f,
}

fn shpm_uv_metric(pu: vec3f, pv: vec3f) -> SHPM_UVMetric {
    let area = cross(pu,pv);
    let area2 = dot(area,area);
    let trace = dot(pu,pu)+dot(pv,pv);
    if (area2 <= 1e-12*trace*trace) { return SHPM_UVMetric(); }
    let j = mat2x3f(pu,pv);
    let dual = mat2x3f(cross(pv,area)/area2,cross(area,pu)/area2);
    return SHPM_UVMetric(transpose(j)*j,dual);
}

fn shpm_sym_uv(uv: vec2f) -> vec2f {
    return vec2f(abs(uv.x-0.5),uv.y);
}

// Project in the surface metric too. Projecting in UV first moves the
// closest point along a slanted crease whenever the chart is sheared.
fn shpm_segment_mm2(q: vec2f, a: vec2f, b: vec2f, g: mat2x2f) -> f32 {
    let edge = b-a;
    let cov = g*edge;
    let t = saturate(dot(q-a,cov)/max(1e-12,dot(edge,cov)));
    let d = q-a-t*edge;
    return max(0.0,dot(d,g*d));
}

// Flat medial lip wall, tethered groove and raised lateral cheek. Both
// sides meet at the valley with zero slope.
fn shpm_shelf_field(d: vec4f, width_in: f32, width_out: f32) -> vec4f {
    let outer = max(1e-6,width_out);
    let bank = shpm_band(d-vec4f((3.6/4.1)*outer,0,0,0),outer);
    let valley = shpm_band(d,max(1e-6,width_in));
    return 0.92*shpm_mul(shpm_ramp(d,0.0,(3.3/4.1)*outer),bank)-valley;
}

fn shpm_asym_shelf(d: f32, width_in: f32, width_out: f32) -> f32 {
    return shpm_shelf_field(vec4f(d,0,0,0),width_in,width_out).x;
}

fn shpm_cheek_shelf(d: vec4f) -> vec4f {
    return shpm_shelf_field(d,1.85,4.1);
}

// One trench with compact fibrotic shoulders. The same signed field drives
// pigment, slopes and valley occlusion so the banks stay bright.
fn shpm_scar_profile(d: vec4f) -> vec4f {
    let offset = vec4f(2.6,0,0,0);
    let banks = shpm_band(d-offset,1.15) + shpm_band(d+offset,1.15);
    return 1.5*banks - SHPM_SCAR_DEPTH_MM*shpm_band(d,1.35);
}

// A finite cut with tapered ends, in the anterior plane of the rest cage.
// d and t carry analytic gradients across and along the cut respectively.
fn shpm_scar_mm(p: vec3f, start_xy: vec2f, end_xy: vec2f) -> vec4f {
    let axis = end_xy-start_xy;
    let len2 = dot(axis,axis);
    if (len2 < 1e-6) { return vec4f(0); }
    let across = vec2f(-axis.y,axis.x)*inverseSqrt(len2);
    let along = axis/len2;
    let d = vec4f(dot(p.xy-start_xy,across),across,0);
    let t = vec4f(dot(p.xy-start_xy,along),along,0);
    let ends = shpm_mul(shpm_ramp(t,0.0,0.10),shpm_ramp(-t,-1.0,-0.88));
    let front = shpm_ramp(vec4f(p.z,0,0,1),75.0,102.0);
    // Pigment calls this directly, outside the rig's skin mask. Include
    // the radial fade and its gradient here so neither bank cuts the lid.
    let eye = select(vec2f(-30.87,303.11),vec2f(30.84,303.16),p.x >= 0.0);
    let v = p.xy-eye;
    let r = length(v);
    let guard = shpm_ramp(vec4f(r,v/max(r,1e-6),0),13.5,19.0);
    return shpm_mul(shpm_scar_profile(d),shpm_mul(guard,shpm_mul(ends,front)));
}

struct SHPM_BorderWeights {
    lid_shelf: f32,
    upper_tarsal: f32,
    alar_base: f32,
    nostril_rim: f32,
    vermilion: f32,
    philtrum_ridge: f32,   // signed ridge / dimple
    nasolabial: f32,       // signed dynamic relief, never a static CC tag
    ear_rim: f32,          // signed cartilage / scapha
    scar_bevel: f32,       // signed banks / trench
    brow: f32,
    nostril_lift_mm: f32,  // apply on the anterior boundary of the nare
}

// GNM exterior landmarks, medial canthus around the superior arc first.
const SHPM_LID_UV = array<vec2f,16>(
    vec2f(.05248,.62143),vec2f(.05173,.62444),vec2f(.05344,.63324),vec2f(.06478,.64307),
    vec2f(.06854,.64422),vec2f(.07400,.64485),vec2f(.08009,.64431),vec2f(.09240,.63737),
    vec2f(.09462,.63214),vec2f(.09395,.62832),vec2f(.08982,.62132),vec2f(.07623,.61272),
    vec2f(.07187,.61219),vec2f(.05772,.61592),vec2f(.05324,.61948),vec2f(.05248,.62143)
);
const SHPM_NLO_UV = array<vec2f,7>(
    vec2f(.0473,.5171),vec2f(.0453,.5092),vec2f(.0531,.5028),vec2f(.0590,.4944),
    vec2f(.0644,.4837),vec2f(.0725,.4723),vec2f(.0752,.4590)
);

// Ear coordinates are (back,up,out) divided by ear height. Restrict to
// the outward cartilage sheet before using signed curvature (1/mm).
fn shpm_ear_rim(uvw: vec3f, mean_curv_h: f32, gains: vec3f) -> f32 {
    let w = smoothstep(0.0,.02,uvw.z);
    let helix = smoothstep(.26,.38,length((uvw.xy-vec2f(.10,.10))*vec2f(1.35,1)));
    let tragus = (1.0-smoothstep(.06,.15,uvw.x))*(1.0-smoothstep(-.08,-.03,uvw.y));
    let crest = mix(mix(gains.y,gains.x,helix),gains.z,tragus);
    let relief = crest*smoothstep(.015,.15,-mean_curv_h)-.32*smoothstep(.015,.15,mean_curv_h);
    return w*smoothstep(-.18,-.12,uvw.y)*relief;
}

// Face-varying skin_exterior UV only. Never average across the mouth bag
// seam. These are shading masks. Topological tags come from the paired rim
// loops themselves, so a soft mask cannot sharpen a closed-back socket.
fn shpm_eval_metric_borders(uv_skin: vec2f, local_ear_uvw: vec3f, mean_curv_h: f32,
                            age_wrinkle_gain: f32, smile_expr: f32, c: SHPM_Creases,
                            metric: SHPM_UVMetric) -> SHPM_BorderWeights {
    var w: SHPM_BorderWeights;
    let q = shpm_sym_uv(uv_skin);
    if (q.x >= .2463 && q.x <= .3545 && q.y >= .5105 && q.y <= .6909) {
        w.ear_rim = shpm_ear_rim(local_ear_uvw,mean_curv_h,c.ear);
        return w;
    }
    if (metric.gram[0].x == 0.0 || q.x > .16 || q.y < .42 || q.y > .74) { return w; }
    // Reflection changes the sign of G_uv. Keep the diagonal at the seam.
    let shear = metric.gram[0].y*select(-1.0,1.0,uv_skin.x >= .5);
    let g = mat2x2f(metric.gram[0].x,shear,shear,metric.gram[1].y);
    if (q.x > .038 && q.x < .11 && q.y > .60 && q.y < .66) {
        let center = vec2f(.0731,.6285);
        let lift = vec2f(0,.0043);
        var shelf2 = 1e3;
        var fold2 = 1e3;
        for (var i=0u; i<15u; i++) {
            let a = SHPM_LID_UV[i];
            let b = SHPM_LID_UV[i+1u];
            shelf2 = min(shelf2,shpm_segment_mm2(q,a,b,g));
            shelf2 = min(shelf2,shpm_segment_mm2(q,mix(a,center,.09),mix(b,center,.09),g));
            if (i < 8u) { fold2 = min(fold2,shpm_segment_mm2(q,a+lift,b+lift,g)); }
        }
        let canthi = smoothstep(.05248,.060,q.x)*(1.0-smoothstep(.086,.09462,q.x));
        w.lid_shelf = c.lid_shelf*(1.0-smoothstep(0.0,1.05,sqrt(shelf2)));
        w.upper_tarsal = c.upper_tarsal*canthi*(1.0-smoothstep(0.0,1.10,sqrt(fold2)));
    }
    if (q.x < .07 && q.y > .499 && q.y < .58) {
        let root = vec2f(.038,.516);
        let wing = vec2f(.05454,.53336);
        let alar2 = min(shpm_segment_mm2(q,vec2f(.012,.508),root,g),
                     min(shpm_segment_mm2(q,root,wing,g),shpm_segment_mm2(q,wing,vec2f(.052,.555),g)));
        // The alar sulcus ends laterally. A continuous arc across the
        // subnasale cuts a false notch through the philtrum.
        w.alar_base = c.alar_base*smoothstep(.012,.028,q.x)*(1.0-smoothstep(0.0,1.8,sqrt(alar2)));
        let r = (q-vec2f(.02195,.52705))/vec2f(.01955,.01415);
        let radial = r/max(1e-6,length(r));
        let d = (r-radial)*vec2f(.01955,.01415);
        let rim = smoothstep(0.0,.0024,q.x)*smoothstep(.1,.6,length(r))
                * (1.0-smoothstep(0.0,1.44,dot(d,g*d)));
        w.nostril_rim = c.nostril_rim*rim;
        w.nostril_lift_mm = c.nostril_lift_mm*rim*smoothstep(.521,.535,q.y);
    }
    if (q.x < .056 && q.y > .448 && q.y < .515) {
        let cupid = vec2f(.01179,.48603);
        let corner = vec2f(.0472,.4706);
        let upper = min(shpm_segment_mm2(q,vec2f(0,.48661),cupid,g),
                     min(shpm_segment_mm2(q,cupid,vec2f(.03,.480),g),
                         shpm_segment_mm2(q,vec2f(.03,.480),corner,g)));
        let lower = min(shpm_segment_mm2(q,vec2f(0,.45752),vec2f(.026,.460),g),
                        shpm_segment_mm2(q,vec2f(.026,.460),vec2f(.04712,.46914),g));
        w.vermilion = c.vermilion*(1.0-smoothstep(0.0,1.0,sqrt(min(upper,lower))));
        let column = sqrt(shpm_segment_mm2(q,cupid,vec2f(.0105,.506),g));
        let groove = sqrt(shpm_segment_mm2(q,vec2f(0,.487),vec2f(0,.506),g));
        let ends = smoothstep(.486,.491,q.y)*(1.0-smoothstep(.502,.507,q.y));
        w.philtrum_ridge = ends*clamp(c.philtrum*(1.0-smoothstep(0.0,2.8,column)
                               -.48*(1.0-smoothstep(0.0,3.5,groove))),-1.0,1.0);
    }
    if (q.x > .022 && q.x < .125 && q.y > .448 && q.y < .53) {
        var d2 = 1e3;
        var lateral = false;
        for (var i=0u; i<6u; i++) {
            let a = SHPM_NLO_UV[i];
            let b = SHPM_NLO_UV[i+1u];
            let dist2 = shpm_segment_mm2(q,a,b,g);
            if (dist2 < d2) {
                d2 = dist2;
                lateral = dot(q-a,vec2f(a.y-b.y,b.x-a.x)) >= 0.0;
            }
        }
        let d = select(-1.0,1.0,lateral)*sqrt(d2);
        let ends = smoothstep(.459,.467,q.y)*(1.0-smoothstep(.510,.5171,q.y));
        let load = max(0.0,(age_wrinkle_gain-.1)/.9) + saturate(smile_expr);
        w.nasolabial = ends*saturate(c.nasolabial*load)*shpm_asym_shelf(d,1.85,4.1);
    }
    if (c.brow > 0.0) {
        let d = sqrt(shpm_segment_mm2(q,vec2f(.02689,.67496),vec2f(.08328,.66993),g));
        w.brow = c.brow*(1.0-smoothstep(0.0,2.4,d));
    }
    if (c.scar_bevel > 0.0 && uv_skin.x > .5) {
        let d = sqrt(shpm_segment_mm2(q,vec2f(.040,.705),vec2f(.105,.535),g));
        // Terminate both banks before the wetline.
        let guard = smoothstep(.003,.012,abs(q.y-.628)-.016);
        w.scar_bevel = guard*c.scar_bevel*shpm_scar_profile(vec4f(d,0,0,0)).x/SHPM_SCAR_DEPTH_MM;
    }
    return w;
}

// Compact border ABI for the nominal 400 mm chart. For measured charts
// pass SHPM_CREASES[subject] and shpm_uv_metric(pu,pv) to the metric form.
fn shpm_eval_borders(uv_skin: vec2f, local_ear_uvw: vec3f, mean_curv_h: f32,
                     age_wrinkle_gain: f32, smile_expr: f32, crease_gains: vec4f,
                     scar_gain: f32) -> SHPM_BorderWeights {
    var c = SHPM_BASE_CREASES;
    c.lid_shelf = saturate(crease_gains.x);
    c.upper_tarsal = saturate(crease_gains.y);
    c.alar_base = saturate(crease_gains.z);
    c.vermilion = saturate(crease_gains.w);
    c.scar_bevel = saturate(scar_gain);
    return shpm_eval_metric_borders(uv_skin,local_ear_uvw,mean_curv_h,age_wrinkle_gain,
        smile_expr,c,shpm_uv_metric(vec3f(400,0,0),vec3f(0,400,0)));
}

struct SHPM_Chart {
    p: vec3f,
    jac: vec3f,
    skin: vec4f,
}

struct SHPM_MesoFrames {
    p_eye: vec3f,
    p_face: vec3f,
    p_neck: vec3f,
    jac_e: vec3f,
    jac_f: vec3f,
    jac_n: vec3f,
    inv: vec3f, // unmapped inverse scale for physical bandwidths
}

// Quadratic join through the midline, exactly |x| outside ±1.5 mm.
fn shpm_mirror(q: vec3f) -> vec3f {
    let e = max(0.0,1.5-abs(q.x));
    return vec3f(abs(q.x)+e*e/3.0,q.yz);
}

fn shpm_meso_frames(p_mm: vec3f, a: SHPM_Archetype) -> SHPM_MesoFrames {
    let inv = vec3f(1.0)/(1.0+clamp(a.size_delta,vec3f(-0.4),vec3f(0.4)));
    let offset = p_mm-vec3f(0,302,95)-a.eye_midpoint_delta_mm;
    let origin = vec3f(0,303.14,98.94);
    let qe = offset+origin;
    let qf = offset*inv+origin;
    let face = shpm_mirror(qf);
    let je = vec3f(clamp(qe.x/1.5,-1.0,1.0),1,1);
    let jf = inv*vec3f(clamp(qf.x/1.5,-1.0,1.0),1,1);
    // Scaling about eye height would shift the sternal anchor with the
    // jaw. Keep the neck's vertical coordinate in the original cage.
    return SHPM_MesoFrames(shpm_mirror(qe),face,vec3f(face.x,p_mm.y,face.z),
                           je,jf,vec3f(jf.x,1,jf.z),inv);
}

fn shpm_scale_grad(h: vec4f, jac: vec3f) -> vec4f {
    return vec4f(h.x,h.yzw*jac);
}

// The original chart stores gradients in mirrored face space. Undo its
// final Jacobian for fields authored in the pinned eye frame. Both X
// gradients vanish at the midline, where the inverse is undefined.
fn shpm_eye_scale(f: SHPM_MesoFrames) -> vec3f {
    return abs(f.jac_e)/max(abs(f.jac_f),vec3f(1e-8));
}

fn shpm_lip_seal(p: vec3f) -> vec4f {
    let seal = shpm_radius2(p,vec3f(0,231,129),vec3f(30,9.5,25));
    return shpm_ramp(seal,0.90,2.20);
}

fn shpm_face_chart(f: SHPM_MesoFrames) -> SHPM_Chart {
    let c = vec3f(32,301.8,111);
    let r = vec3f(15,7,23);
    let scaled = shpm_radius2(f.p_face,c,r);
    let eye = shpm_scale_grad(shpm_radius2(f.p_eye,c,r),shpm_eye_scale(f));
    // Min of both squared radii, carrying the winning gradient as a unit.
    // A wider jaw must never expose the outer canthus to a crease.
    let orbit = select(scaled,eye,eye.x < scaled.x);
    let skin = shpm_mul(shpm_ramp(orbit,0.96,1.80),shpm_lip_seal(f.p_face));
    return SHPM_Chart(f.p_face,f.jac_f,skin);
}

fn shpm_chart(p_mm: vec3f, a: SHPM_Archetype) -> SHPM_Chart {
    return shpm_face_chart(shpm_meso_frames(p_mm,a));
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
    // Young pads still buckle under a smile. Keep this elastic term
    // independent of the permanent impression, which is zero through 24.
    let compliance = mix(0.22,1.0,smoothstep(8.0,29.0,age.years));
    let response = smoothstep(0.02,0.115,compression) * compliance;
    let depth = rest_mm*age.crease_gain*shpm_y_kir(age,onset) + flex_mm*response;
    if (depth <= 0.0) { return; }

    // Four orthogonal frequency components have equal long-run variance.
    // Keep the underlying furrow stationary as the fine residual matures.
    let freq = vec4f(0.37,0.53,0.76,0.97);
    // Adjacent forehead and canthal folds have different onsets. Offset
    // their fine banks in rest space so they do not all peak in columns.
    let phase = freq*along.x + vec4f(0.4,2.1,1.2,4.7) + (onset-34.0)*vec4f(.43,.91,.57,1.27);
    let w = 0.13*age.detail_weights;
    let gain = vec4f(1.0+dot(w,sin(phase)), along.yzw*dot(w*freq,cos(phase)));
    let relief = depth*shpm_mul(shpm_mul(profile,envelope),gain);
    (*out_folds).fold_mm += relief;
    (*out_folds).crease_sharpness = max((*out_folds).crease_sharpness, -relief.x/0.85);
}

fn shpm_muscle_folds(chart: SHPM_Chart, eye: vec3f, eye_scale: vec3f,
                     age: SHPM_Aging, expr: SHPM_Expression) -> SHPM_Strain {
    if (chart.skin.x <= 0.0) { return SHPM_Strain(); }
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

    // Pin both the crease axes and their envelopes to the canthus.
    // Convert gradients before accumulating strain in the face chart.
    let xe = vec4f(eye.x,eye_scale.x,0,0);
    let ye = vec4f(eye.y,0,eye_scale.y,0);
    let lateral = xe-vec4f(45,0,0,0);
    let temple = shpm_pad(eye,vec3f(54,299,89),vec3f(10,13,23));
    let fan = shpm_mul(shpm_ramp(lateral,0.0,5.0),shpm_scale_grad(temple,eye_scale));
    if (fan.x > 0.0) {
        for (var i=0; i<3; i++) {
            let j = f32(i)-1.0;
            let d = ye-vec4f(299.4+1.65*j,0,0,0) - 0.35*j*lateral - 0.009*shpm_mul(lateral,lateral);
            shpm_buckle(&f,age,chart.jac,d,lateral,fan,shpm_fold_pair(d,1.6),
                       39.0+5.0*abs(j),0.39,0.49,0.16*squint+0.095*smile);
        }
    }

    // Two shallow lower-lid folds follow the orbital rim.
    let infra = shpm_scale_grad(shpm_pad(eye,vec3f(33,289.5,113),vec3f(14,6.5,18)),eye_scale);
    if infra.x > 0.0 {
        let dx = xe-vec4f(31,0,0,0);
        for (var i=0; i<2; i++) {
            let j = f32(i);
            let d = ye-vec4f(291.5-2.6*j,0,0,0)-0.008*shpm_mul(dx,dx);
            shpm_buckle(&f,age,chart.jac,d,xe,infra,shpm_fold_pair(d,1.35),
                        44.0+4.0*j,0.22,0.32,0.16*squint+0.08*smile);
        }
    }

    // Alar root to commissure. Curve back medially below the corner.
    let t = y-vec4f(231,0,0,0);
    let groove = x-vec4f(31.6,0,0,0) + 0.11*t + 0.0055*shpm_mul(t,t);
    // Fade the shelf before it meets the mentalis. The jowl remains
    // independent of this cut even at the oldest age anchor.
    let cheek = shpm_mul(shpm_pad(p,vec3f(28,245,123),vec3f(17,23,23)),shpm_ramp(y,206.0,228.0));
    shpm_buckle(&f,age,chart.jac,groove,t,cheek,shpm_cheek_shelf(groove),
               28.0,0.88,0.98,0.18*smile+0.085*scrunch+0.035*squint);
    let mental = vec4f(213,0,0,0)-y + 0.006*shpm_mul(x,x);
    let chin = shpm_pad(p,vec3f(0,213,129),vec3f(19,10,20));
    shpm_buckle(&f,age,chart.jac,mental,x,chin,shpm_fold_pair(mental,5.2),
               36.0,0.10*(1.0-0.35*age.weights.w),0.58,0.18*saturate(expr.chin_raise));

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

// Single-chart callers already supply their orbital coordinates.
fn shpm_folds(chart: SHPM_Chart, age: SHPM_Aging, expr: SHPM_Expression) -> SHPM_Strain {
    return shpm_muscle_folds(chart,chart.p,vec3f(1),age,expr);
}

// Independent access for a strain map. The expression tensor is zero at
// rest even when the older skin retains a permanent crease.
fn shpm_eval_kivrim_strain(p_mm: vec3f, archetype_params: SHPM_Archetype,
                          age_years: f32, expr_weights: SHPM_Expression) -> SHPM_Strain {
    let f = shpm_meso_frames(p_mm,archetype_params);
    return shpm_muscle_folds(shpm_face_chart(f),f.p_eye,shpm_eye_scale(f),
                             shpm_eval_aging(age_years),expr_weights);
}

fn shpm_eval_macro(p_mm: vec3f, n_geo: vec3f, archetype_params: SHPM_Archetype,
                   age_years: f32, expr_weights: SHPM_Expression) -> SHPM_Macro {
    let folds = shpm_eval_kivrim_strain(p_mm,archetype_params,age_years,expr_weights);
    return shpm_macro_with_folds(p_mm,n_geo,archetype_params,age_years,expr_weights,folds);
}

fn shpm_brow_distance(p: vec3f, orc: f32) -> vec4f {
    return vec4f(p.y-319.820,0,1,0)+mix(0.30,0.06,orc)*vec4f(p.x-26.956,1,0,0);
}

fn shpm_brow_ridge(p: vec3f, d: vec4f, rest_y: f32, orc: f32) -> vec4f {
    // Carry the torus through the glabella. The lower cutoff is in actual
    // cage mm so height scaling cannot shadow the 18 degree corneal ray.
    let span = shpm_pad(p,mix(vec3f(26.956,319.820,121.682),vec3f(12,320,114),orc),
                         mix(vec3f(29,19,26),vec3f(44,19,36),orc));
    let cutoff = shpm_ramp(vec4f(rest_y,0,1,0),316.0,318.5);
    let shelf = shpm_mul(shpm_band(d,mix(8.5,5.2,orc)),span);
    return shpm_mul(shelf,vec4f(1.0-orc,0,0,0)+orc*cutoff);
}

// Signed distances to the two heads of the SCM. They share the mastoid
// attachment and separate toward the clavicle and the jugular notch.
fn shpm_scm_sternal(x: vec4f, y: vec4f) -> vec4f {
    return x-vec4f(11.5,0,0,0)-0.43*(y-vec4f(108,0,0,0));
}

fn shpm_scm_clavicular(sternal: vec4f, y: vec4f) -> vec4f {
    let split = shpm_mul(shpm_ramp(-y,-176.0,-142.0),vec4f(175,0,0,0)-y);
    return sternal-0.34*split;
}

// Expose the same strain to a rig that poses bone and fold relief separately.
fn shpm_macro_with_folds(p_mm: vec3f, n_geo: vec3f, a: SHPM_Archetype, age_years: f32,
                         expr_weights: SHPM_Expression, folds: SHPM_Strain) -> SHPM_Macro {
    let frames = shpm_meso_frames(p_mm,a);
    let chart = shpm_face_chart(frames);
    let age = shpm_eval_aging(age_years);
    let p = chart.p;
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let z = vec4f(p.z,0,0,1);
    let n = n_geo*inverseSqrt(max(dot(n_geo,n_geo),1e-12));
    let side = sign(p_mm.x-a.eye_midpoint_delta_mm.x);
    let elf = saturate(a.silvan);
    let orc = saturate(a.orc);
    let brow_bias = clamp(a.brow,-1.0,1.0);
    let jaw_bias = clamp(a.jaw,-1.0,1.0);
    // Couple the two signed controls continuously. Age changes the soft
    // pads below, but cannot turn a tapered jaw into a square one.
    let taper = saturate(-(brow_bias+jaw_bias)/1.35);
    let fat = clamp(a.fullness,-1.0,1.0);
    let child = age.weights.x;
    let adult = 1.0-child;
    let lean = age.deflation - 0.65*fat;
    let smile = saturate(expr_weights.smile);
    let squint = saturate(expr_weights.squint);

    // Carry each XYZ component as (mm, spatial gradient). The malar face
    // turns outward along the line to the zygion (75.287,295.301,39.318).
    // Its narrow inferior break separates the arch from the moving pad.
    let high = elf*(0.7+0.3*saturate(a.malar));
    let peak = mix(vec3f(41.780,261.685,116.151),vec3f(47,280,110),high);
    let depth = vec4f(peak.z,0,0,0)-z;
    let arch_x = x-vec4f(peak.x,0,0,0)-mix(0.436,0.40,high)*depth;
    let arch_y = y-vec4f(peak.y,0,0,0)-mix(0.438,0.216,high)*depth;
    let span = shpm_mul(shpm_ramp(depth,0.0,36.0),shpm_ramp(z,28.0,43.0));
    let arch = shpm_mul(span,shpm_mul(shpm_band(arch_x,14.0),shpm_band(arch_y,8.0)));
    let malar = shpm_mul(shpm_pad(p,peak,vec3f(18,15,26)),
                         shpm_ramp(arch_y,-13.0,-2.0));
    let temple = shpm_pad(p,vec3f(68,313,64),vec3f(14,20,24));
    let prominence = (0.8+5.0*clamp(a.malar,-1.0,1.0)+0.4*(taper+orc))*(1.0-0.54*child);
    var dx = prominence*(0.48*malar+0.81*arch);
    var dy = (1.4*taper+1.6*elf-0.55*orc)*(malar+0.50*arch);
    var dz = prominence*(malar+0.24*arch);
    var h = -(0.45+0.86*adult+1.32*lean+0.45*elf)*temple;

    // The mobile pad slides below its bony origin. Deflate the high cheek
    // and redistribute volume into the lower shelf and jowl, independently
    // of line depth. A smile or a squint lifts the pad back up.
    let drop = 4.2*age.ptosis - 4.6*smile - 2.1*squint;
    let pad = shpm_pad(p,vec3f(35.833,257-drop,118.796),vec3f(16,14,21));
    let masseter = z-vec4f(74,0,0,0)+0.32*(y-vec4f(233,0,0,0));
    let buccal = shpm_mul(shpm_pad(p,vec3f(58.485,233.125,90.172),vec3f(17,21,25)),
                          shpm_ramp(masseter,-4.0,13.0));
    let hollow = 1.15*child + adult*(-3.15-3.0*max(0.0,brow_bias)-age.deflation
                                    +1.2*fat-0.75*elf-1.4*orc);
    dx += 0.60*hollow*buccal;
    dz += 0.80*hollow*buccal;
    let jowl = shpm_pad(p,vec3f(39,216-3*age.ptosis,101),vec3f(15,13,21));
    let chin = shpm_pad(p,vec3f(0,200.357,128.658),vec3f(22,13,21));
    h += (0.75+1.15*child-0.95*lean+0.72*smile)*pad;
    h += (1.05*age.ptosis+0.65*fat)*jowl + 0.78*saturate(expr_weights.chin_raise)*chin;

    // Supraorbital overhang, the recessed socket below it, and the
    // orbicularis oculi roll above the curving medial tear trough.
    let pe = frames.p_eye;
    let eye_scale = shpm_eye_scale(frames);
    let u = vec4f(pe.x-26.956,1,0,0);
    let brow_d = shpm_brow_distance(pe,orc);
    let ridge = shpm_scale_grad(shpm_brow_ridge(pe,brow_d,p_mm.y,orc),eye_scale);
    let recess_pad = shpm_pad(pe,vec3f(32,310,110),vec3f(22,14,23));
    let socket = shpm_scale_grad(shpm_mul(shpm_band(brow_d+vec4f(10,0,0,0),5.2),recess_pad),eye_scale);
    let brow_z = 4.4*brow_bias+3.6*max(0.0,brow_bias)+2.6*orc;
    let recess = 2.45+3.0*max(0.0,brow_bias)+1.35*orc-0.65*elf+0.15*taper;
    dy += (0.95*taper-0.80*orc)*ridge;
    dz += (1.0-0.65*child)*(brow_z*ridge-recess*socket);
    let trough_d = shpm_scale_grad(vec4f(pe.y-285.6,0,1,0)+0.27*u-0.017*shpm_mul(u,u),eye_scale);
    let orbit = shpm_scale_grad(shpm_pad(pe,vec3f(30.838,286.122,113.443),vec3f(16,13,22)),eye_scale);
    let trough = shpm_mul(shpm_band(trough_d,2.9),orbit);
    let bag = shpm_mul(shpm_band(trough_d-vec4f(4.7-0.42*age.ptosis,0,0,0),3.5),orbit);
    dz += (0.48*adult+0.22*prominence)*orbit;
    h += (0.14+0.57*age.ptosis+0.56*squint+0.27*smile)*bag - (0.31*adult+0.84*age.deflation)*trough;

    // Gonion, mandibular border and the adjacent submental plane.
    let x2 = shpm_mul(x,x);
    let edge = y-vec4f(185.312,0,0,0)-0.00862*x2;
    // Terminate the parabola at the ramus. Its extrapolation otherwise
    // emerges again on the back of the ear where Z has become negative.
    let border = shpm_mul(shpm_band(edge,5.2),shpm_band(z-vec4f(111.049,0,0,0)+0.01879*x2,21.0));
    let jaw = shpm_mul(border,shpm_ramp(-x,-60.0,-44.0));
    let angle = shpm_pad(p,vec3f(57.081,213.409,49.844),vec3f(16,20,24));
    let under = shpm_pad(p,vec3f(0,177.017,80.368),vec3f(30,14,24));
    let chin_side = shpm_pad(p,vec3f(19,197,111),vec3f(13,12,19));
    let jaw_x = 6.0*jaw_bias-1.4*taper-1.6*elf+4.8*orc;
    let chin_x = 2.5*jaw_bias-0.75*taper-1.2*elf+2.4*orc;
    dx += (1.0-0.5*child)*(jaw_x*angle+chin_x*chin_side);
    dy += (2.0*taper-1.5*orc)*angle+1.4*elf*jaw;
    dz += (1.2+4.0*jaw_bias+1.4*elf+7.0*orc-0.2*taper)*chin;
    dz += (2.2*orc-1.2*taper)*angle;
    h += (0.92*adult*(1.0-taper)+0.70*jaw_bias+1.1*orc)*jaw;
    h += (1.24*age.ptosis+0.55*fat-0.92*adult)*under;

    // Sternal and clavicular heads of sternocleidomastoid diverge inferiorly.
    let yn = vec4f(frames.p_neck.y,0,1.0/chart.jac.y,0);
    let scm_d = shpm_scm_sternal(x,yn);
    let neck_pad = shpm_pad(frames.p_neck,vec3f(40,160,47),vec3f(30,55,30));
    let neck = shpm_mul(shpm_scale_grad(neck_pad,vec3f(1,yn.z,1)),shpm_ramp(-yn,-208.0,-179.0));
    let clavicle = shpm_scm_clavicular(scm_d,yn);
    let cords = shpm_band(scm_d,5.1) + 0.66*shpm_band(clavicle,6.5)
              - 0.52*shpm_band(scm_d+vec4f(8,0,0,0),4.3);
    dx += (2.5*jaw_bias-1.6*taper+4.0*orc)*neck;
    dz += (2.2*orc-1.4*taper)*neck;
    h += (0.42+1.15*adult+0.60*lean+0.8*orc-0.35*taper)*shpm_mul(neck,cords);

    // Only the fully enabled tusked rig sets this channel to one. Partial
    // brow / jaw morphs cannot turn on a canine buttress or a drape mean.
    let has_tusks = a.orc == 1.0;
    var tusk = vec4f(0);
    if (has_tusks) {
        tusk = shpm_pad(p,vec3f(19,219,130),vec3f(5.7,12,16));
        dz += 3.05*tusk;
    }
    var scar = vec4f(0);
    if (orc > 0.0 && side > 0.0) {
        // The full sculpt and pigment share a pinned segment. The split
        // rig path below leaves this bevel entirely to fragment shading.
        scar = orc*shpm_scale_grad(shpm_scar_mm(pe,vec2f(20,336),vec2f(48,258)),eye_scale);
        h += scar;
    }

    // Fade lateral motion before reflection so both value and slope
    // vanish on the midline. For D = XYZ + n*h the first-order normal
    // correction is the negative tangent projection of (grad D)^T n.
    dx = side*shpm_mul(dx,shpm_ramp(x,0.75,10.0));
    let bulk = shpm_mul(n.x*dx+n.y*dy+n.z*dz+h,chart.skin);
    let grad = bulk.yzw*chart.jac + folds.fold_mm.yzw;
    let d_normal = n*dot(n,grad) - grad;
    let delta = chart.skin.x*(vec3f(dx.x,dy.x,dz.x)+n*h.x) + n*folds.fold_mm.x;

    // Reuse the same moved pads for scattering thickness and skeletal reveal.
    let support = max(max(malar.x,arch.x), max(max(ridge.x,angle.x),max(jaw.x,tusk.x)));
    let mobile = 4.8*pad.x + 5.7*buccal.x + 2.3*chin.x + 1.4*bag.x;
    let pad_mm = mobile*(1.0+0.31*child+0.36*fat-0.43*age.deflation);
    let sag_mm = (1.4+1.6*age.ptosis)*(jowl.x+0.75*under.x);
    let thickness = max(0.4, 2.4+0.7*fat+pad_mm+sag_mm-1.25*support);
    let proximity = saturate((0.14+0.98*support+0.28*temple.x)/(1.0+0.12*thickness));
    let bevel = chart.skin.x*max(-SHPM_SCAR_BEVEL*scar.x/SHPM_SCAR_DEPTH_MM,SHPM_BROW_SHARPNESS*orc*socket.x);
    let crease = saturate(max(folds.crease_sharpness,bevel));
    return SHPM_Macro(delta,SHPM_Anatomy(bulk.x+folds.fold_mm.x,d_normal,thickness,proximity,crease));
}

// Original normal-only interface for baked cages and strain probes.
fn shpm_eval_macro_anatomy(p_mm: vec3f, n_geo: vec3f, archetype_params: SHPM_Archetype,
                          age_years: f32, expr_weights: SHPM_Expression) -> SHPM_Anatomy {
    return shpm_eval_macro(p_mm,n_geo,archetype_params,age_years,expr_weights).anatomy;
}

// Split evaluation for the two fitted cage tiers. Both heights and gradients
// are in rest mm. Only the mesh field may enter the position or shadow passes.
struct SHPM_Mesoscale {
    disp_mm: f32,
    d_normal: vec3f,
    crease_sharpness: f32,
}

fn shpm_relief(h: vec4f, n_geo: vec3f, crease: f32) -> SHPM_Mesoscale {
    let n = n_geo*inverseSqrt(max(dot(n_geo,n_geo),1e-12));
    let dn = n*dot(n,h.yzw)-h.yzw;
    let slope = dn*inverseSqrt(1.0+dot(dn,dn)/(0.62*0.62));
    return SHPM_Mesoscale(h.x,slope,saturate(crease));
}

// Keep broad support and its complementary relief together. At full
// resolution the two fields sum to exactly one ridge or tendon profile.
struct SHPM_Planes {
    mesh: vec4f,
    detail: vec4f,
}

fn shpm_planes(f: SHPM_MesoFrames, a: SHPM_Archetype, age: SHPM_Aging,
               expr: SHPM_Expression) -> SHPM_Planes {
    let p = f.p_face;
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let z = vec4f(p.z,0,0,1);
    let elf = saturate(a.silvan);
    let orc = saturate(a.orc);
    let jaw = clamp(a.jaw,-1.0,1.0);
    let malar = clamp(a.malar,-1.0,1.0);
    let taper = saturate(-(clamp(a.brow,-1.0,1.0)+jaw)/1.35);
    let fat = clamp(a.fullness,-1.0,1.0);
    let lean = age.deflation-0.65*fat;
    let adult = 1.0-age.weights.x;
    let min_r = 12.0*f.inv;

    // Zygomatic ridge in the sagittal plane so it follows the surface
    // across face widths. Band area is proportional to width. Preserve
    // the signed area of crest and ledge in the broad mesh component.
    let zyg = y-vec4f(269.5+1.5*elf,0,0,0)-0.265*(vec4f(112,0,0,0)-z);
    let crest = zyg-vec4f(4,0,0,0);
    let span = shpm_mul(shpm_window(z,vec4f(44,62,104,119)),shpm_ramp(x,30.0,42.0));
    let gain = (0.72+0.50*malar+0.34*elf+0.22*orc+0.18*lean)*adult;
    let width = max(12.0,length(vec2f(min_r.y,0.265*min_r.z)));
    let broad = ((5.2-0.42*3.5)/width)*shpm_band(crest,width);
    let arch = gain*shpm_mul(span,broad);

    // Roll the front of the arch down to the malar eminence (42,262,116).
    // Keep the high arch on a swept cheek. Narrow each lobe at constant
    // cross-sectional area, leaving the broad cage residual above intact.
    let ledge = zyg+(10.5-11.5*elf)*shpm_ramp(z,82.0,116.0);
    let ridge = (5.2/4.65)*shpm_band(ledge-vec4f(4,0,0,0),4.65)
              - (0.42*3.5/3.05)*shpm_band(ledge+vec4f(2.6,0,0,0),3.05);
    let reach = shpm_mul(shpm_window(z,vec4f(44,62,110,127)),shpm_ramp(x,30.0,42.0));

    // The anterior masseter line bounds both the hollow and the belly.
    let anterior = z-vec4f(74,0,0,0)+0.28*(y-vec4f(230,0,0,0));
    let below = shpm_mul(shpm_ramp(-zyg,3.0,15.0),shpm_ramp(anterior,0.0,14.0));
    let hollow_span = shpm_mul(shpm_ramp(y,212.0,228.0),
        shpm_mul(shpm_ramp(x,34.0,46.0),shpm_ramp(-z,-114.0,-98.0)));
    let buccal = shpm_pad(p,vec3f(50,238,94),max(min_r,vec3f(22,13.5,14.5)));
    let smile = saturate(expr.smile);
    let hollow_gain = max(0.12,0.66+0.50*lean+0.32*max(0.0,malar)+0.26*elf-0.52*fat)
                    * adult*(1.0-0.45*smile);
    let hollow = hollow_gain*shpm_mul(buccal,shpm_mul(below,hollow_span));
    // Fitted cages already carry the skeletal morph. Redistribute only
    // soft tissue, from the child's broad cheek to the descending jowl.
    // Use the same smile relief as the marionette tether. Both tiers
    // keep at least 12 mm support and the common orbital and lip guards.
    let sag = age.ptosis*(1.0-0.52*smile);
    let lift = 4.6*smile+2.1*saturate(expr.squint);
    let cheek = shpm_pad(p,vec3f(38,261+lift,116),max(min_r,vec3f(18,15,21)));
    let jowl = shpm_pad(p,vec3f(39,216-3*sag,101),max(min_r,vec3f(15,13,21)));
    let cushion = age.weights.x*(0.90*cheek+0.64*buccal);
    let descent = 0.47*sag*jowl - 0.58*age.deflation*(1.0-0.45*smile)*cheek;
    let mass_span = shpm_mul(shpm_window(y,vec4f(206,220,252,268)),shpm_ramp(-anterior,-3.0,10.0));
    let mass_base = shpm_mul(shpm_ramp(z,44.0,56.0),shpm_ramp(x,36.0,48.0));
    let mass_pad = shpm_pad(p,vec3f(56,230,62),max(min_r,vec3f(24,16,12)));
    let mass_gain = max(0.15,0.48+0.42*max(0.0,jaw)+0.28*orc-0.22*taper-0.24*fat)*adult;
    let belly = mass_gain*shpm_mul(mass_pad,shpm_mul(mass_base,mass_span));

    let angle = shpm_pad(p,vec3f(57,212,56),max(min_r,vec3f(24,12,12)));
    let gon_gain = max(0.10,0.34+0.38*jaw+0.30*orc-0.24*taper)*adult;
    let gonion = gon_gain*shpm_mul(angle,shpm_ramp(x,38.0,50.0));
    let dz = vec4f(122,0,0,0)-z;
    // Turn the mandibular edge up to the gonion (57,213.4,49.8).
    // Keep a soft masseter above the tighter submandibular break.
    let mand = y-vec4f(189,0,0,0)-0.00468*shpm_mul(dz,dz);
    let border = shpm_mul(shpm_window(z,vec4f(40,53,106,124)),shpm_ramp(x,16.0,28.0));
    let bevel = max(0.22,0.62+0.30*jaw+0.22*orc+0.20*lean-0.22*min(age.ptosis,1.5)-0.26*fat)*adult;
    let shelf = bevel*shpm_mul(border,shpm_shelf_field(mand,2.85+0.35*taper,5.0));

    // Sternocleidomastoid V, flanking hollows and the suprasternal fossa.
    // X and Z are common to face and neck. Only Y changes chart here.
    let yn = vec4f(f.p_neck.y,0,1,0);
    let s = shpm_scm_sternal(x,yn);
    let c = shpm_scm_clavicular(s,yn);
    let neck = shpm_mul(shpm_window(yn,vec4f(96,112,182,202)),
                        shpm_mul(shpm_ramp(z,18.0,34.0),shpm_ramp(-x,-68.0,-50.0)));
    let scm_gain = max(0.35,0.76+0.48*lean+0.32*orc+0.24*elf-0.34*fat)*adult;
    let cords = 0.92*shpm_band(s,4.7)+0.54*shpm_band(c,5.5)
              - 0.52*shpm_band(s+vec4f(7.5,0,0,0),4.3)-0.34*shpm_band(s-vec4f(10.5,0,0,0),5.6);
    let w = max(12.0,length(vec2f(min_r.x,12.0*0.43)));
    let area = 0.92*4.7+0.54*5.5;
    let muscle = ((area-0.52*4.3-0.34*5.6)/(area*w))
               * (0.92*4.7*shpm_band(s,w)+0.54*5.5*shpm_band(c,w));
    let scm = scm_gain*shpm_mul(neck,muscle);
    let fossa = shpm_pad(f.p_neck,vec3f(0,114,54),vec3f(max(12.0,min_r.x),13,max(14.0,min_r.z)));
    let jugular = 0.62*scm_gain*shpm_mul(neck,fossa);
    let plat = shpm_band(x-vec4f(10.5,0,0,0),2.8)+0.72*shpm_band(x-vec4f(20.5,0,0,0),3.0);
    let plat_span = shpm_mul(shpm_window(yn,vec4f(118,132,168,182)),shpm_ramp(z,38.0,48.0));
    let plat_gain = 0.42*min(age.ptosis,1.8)*age.deflation*adult;
    let tendons = scm_gain*shpm_mul(neck,cords)+plat_gain*shpm_mul(plat_span,plat);

    // Neither tier can move inside the 22 mm orbital exclusion. The extra
    // 0.1 mm covers the left/right offset from the symmetric eye centers.
    let eye_r2 = shpm_radius2(f.p_eye,vec3f(30.85,303.14,98.94),vec3f(1));
    let clear = shpm_scale_grad(shpm_ramp(eye_r2,22.1*22.1,34.1*34.1),f.jac_e);
    let skin = shpm_mul(clear,shpm_scale_grad(shpm_lip_seal(p),f.jac_f));
    let base = shpm_scale_grad(belly+gonion-hollow+cushion+descent,f.jac_f)
             - shpm_scale_grad(jugular,f.jac_n);
    let low = shpm_mul(skin,shpm_scale_grad(arch,f.jac_f)+shpm_scale_grad(scm,f.jac_n));
    let full = shpm_scale_grad(gain*shpm_mul(reach,ridge)+shelf,f.jac_f)
             + shpm_scale_grad(tendons,f.jac_n);
    return SHPM_Planes(shpm_mul(skin,base)+low,full-low);
}

// Broad residual only. No baked skull transform, fold, or scar to reapply.
fn shpm_eval_mesoscale(p_mm: vec3f, n_geo: vec3f, a: SHPM_Archetype,
                       age_years: f32, expr_weights: SHPM_Expression) -> SHPM_Mesoscale {
    let f = shpm_meso_frames(p_mm,a);
    let planes = shpm_planes(f,a,shpm_eval_aging(age_years),expr_weights);
    // Broad concavities receive geometric lighting, never crease occlusion.
    return shpm_relief(planes.mesh,n_geo,0.0);
}

struct SHPM_FoldField {
    height: vec4f,
    crease: f32,
}

// Fragment fields only. The broad rig seal would erase the starts of
// perioral lines. Keep these outside the muscle strain used for displacement
// and apply the dry lip guard once in shpm_eval_micro_folds.
fn shpm_fold_fields(chart: SHPM_Chart, eye: vec3f, eye_scale: vec3f,
                    age: SHPM_Aging, expr: SHPM_Expression) -> SHPM_Strain {
    var f = shpm_muscle_folds(chart,eye,eye_scale,age,expr);
    let mature = smoothstep(52.0,58.0,age.years);
    let p = chart.p;
    if (mature == 0.0 || p.x >= 44.0 || p.z <= 88.0 || p.y <= 198.0 || p.y >= 252.0) {
        return f;
    }
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let z = vec4f(p.z,0,0,1);
    let smile = saturate(expr.smile);
    let sag = min(1.8,age.ptosis)*(1.0-0.52*smile);

    // A mobile jowl rolls over the tether descending from the commissure.
    // Move the end of the fold with ptosis, leaving the corner anchored.
    let down = vec4f(230.8,0,0,0)-y;
    let tether = x-vec4f(24.5,0,0,0)-(0.44+0.07*sag)*down+0.013*shpm_mul(down,down);
    let fall = shpm_window(down,vec4f(-1,6,13+2*sag,22+4*sag));
    let jowl = shpm_mul(shpm_ramp(z,88.0,111.0),fall);
    let marionette = (0.26+0.17*sag)*shpm_mul(jowl,shpm_shelf_field(tether,2.1,4.5));

    // Measure outward from the curved vermilion borders. Spacing, splay
    // and bank direction differ across the two lips. Stretch opens the
    // upper furrows while mentalis compression gathers the lower ones.
    var lines = vec4f(0);
    if (p.x < 26.0 && p.y > 214.0 && p.z > 106.0) {
        let bow = x-vec4f(6.35,0,0,0);
        let up = y-vec4f(240.5,0,0,0)+0.033*shpm_mul(bow,bow);
        let lo = vec4f(223.3,0,0,0)+0.0085*shpm_mul(x,x)-y;
        let upper = shpm_window(up,vec4f(0.5,2.3,5.1,10.5));
        let lower = shpm_window(lo,vec4f(0.7,2.4,4.1,8.5));
        let side = sign(chart.jac.x);
        let fan = 0.15*shpm_fold_pair(x-vec4f(9.0+0.25*side,0,0,0)-0.10*up,1.12)
                + 0.11*shpm_fold_pair(vec4f(13.6-0.32*side,0,0,0)-x+0.24*up,1.02)
                + 0.13*shpm_fold_pair(x-vec4f(17.9+0.40*side,0,0,0)-0.38*up,1.24);
        let gathers = 0.09*shpm_fold_pair(x-vec4f(5.8-0.36*side,0,0,0)-0.09*lo,1.15)
                    + 0.12*shpm_fold_pair(x-vec4f(12.2+0.42*side,0,0,0)-0.32*lo,1.26);
        let skin = shpm_mul(shpm_window(x,vec4f(2,5,21,26)),shpm_ramp(z,106.0,122.0));
        lines = shpm_mul(skin,(1.0-0.58*smile)*shpm_mul(upper,fan)
                       +(1.0+0.45*saturate(expr.chin_raise))*shpm_mul(lower,gathers));
    }
    let h = mature*age.crease_gain*(marionette+lines);
    f.fold_mm += shpm_scale_grad(h,chart.jac);
    f.crease_sharpness = max(f.crease_sharpness,saturate(-h.x/0.78));
    return f;
}

// Pinned orbital landmarks, with separate upper and lower margin curves.
// The common socket mask is applied after combining all fragment fields.
fn shpm_orbital_relief(p: vec3f, a: SHPM_Archetype, age: SHPM_Aging,
                       expr: SHPM_Expression) -> SHPM_FoldField {
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let ex = x-vec4f(31.4,0,0,0);
    let ex2 = shpm_mul(ex,ex);
    let upper = vec4f(306.65,0,0,0)-0.037*ex2+0.035*ex;
    let lower = vec4f(297.2,0,0,0)+0.022*ex2;
    let above = shpm_ramp(y-upper,0.55,1.95);
    let below = shpm_ramp(lower-y,0.65,2.40);
    let pt = min(age.ptosis,1.5);
    let elf = saturate(a.silvan);
    let squint = saturate(expr.squint);
    let adult = 1.0-age.weights.x;

    // Supratarsal furrow and overhanging preseptal shelf. The feather
    // starts beyond the mobile pretarsal rings even during a squint.
    let tarsal_y = upper+vec4f(2.95+0.65*elf-0.24*pt,0,0,0)+0.006*ex2;
    let pad = shpm_pad(p,vec3f(31.6,310.3,114.5),vec3f(12.5,4.6,10));
    let span = shpm_mul(above,shpm_window(x,vec4f(20.5,24.5,39.5,44)));
    let amp = (0.52+0.16*pt+0.12*saturate(a.brow)+0.14*elf-0.14*saturate(a.orc))
            * (1.0-0.45*age.weights.x)*(1.0-0.30*squint);
    let tarsal = amp*shpm_mul(shpm_mul(pad,span),shpm_shelf_field(y-tarsal_y,1.30,2.90));

    // Nasojugal groove, lower lid bag and malar wall share one curved
    // centerline from the medial canthus to the palpebromalar seam.
    let u = x-vec4f(30.8,0,0,0);
    let d = y-vec4f(286.6,0,0,0)+0.14*u-0.0155*shpm_mul(u,u);
    // The medial ligament cuts a tighter groove than the lateral seam.
    let medial = shpm_ramp(-u,-10.0,4.0);
    let seam = shpm_band(d,2.55);
    let groove = seam+shpm_mul(medial,shpm_band(d,1.90)-seam);
    let bag = shpm_mul(shpm_ramp(d,0.4,3.4),shpm_band(d-vec4f(3.7-0.25*pt,0,0,0),2.65));
    let wall = shpm_mul(shpm_ramp(-d,0.5,4.2),shpm_band(d+vec4f(4.6,0,0,0),3.6));
    let rim = shpm_pad(p,vec3f(30.5,287.8,113.5),vec3f(17.5,8.8,14));
    let window = shpm_mul(below,shpm_window(x,vec4f(14,18.5,43,49)));
    let lean = age.deflation-0.65*clamp(a.fullness,-1.0,1.0);
    let depth = max(0.20,0.46+0.46*age.deflation+0.14*lean+0.12*saturate(a.malar)-0.20*elf);
    let lift = 0.16+0.30*pt+0.32*squint+0.16*saturate(expr.smile);
    let support = 0.24+0.18*saturate(a.malar)+0.14*elf;
    let trough = adult*shpm_mul(shpm_mul(rim,window),lift*bag+support*wall-depth*groove);
    return SHPM_FoldField(tarsal+trough,max(-tarsal.x/0.75,-trough.x/1.05));
}

fn shpm_nasal_relief(p: vec3f, a: SHPM_Archetype, age: SHPM_Aging,
                     expr: SHPM_Expression) -> SHPM_FoldField {
    let x = vec4f(p.x,1,0,0);
    let y = vec4f(p.y,0,1,0);
    let z = vec4f(p.z,0,0,1);
    let elf = saturate(a.silvan);
    let orc = saturate(a.orc);
    let adult = 1.0-age.weights.x;
    let fat = clamp(a.fullness,-1.0,1.0);
    let lean = age.deflation-0.65*fat;

    // Stop the alar sulcus lateral to the subnasale. Broad Z support
    // keeps the domes attached as the tip projects or recedes.
    let dy = y-vec4f(260.6,0,0,0);
    let wing = (1.0+0.08*orc-0.06*elf)*(vec4f(21.25,0,0,0)-0.046*shpm_mul(dy,dy));
    let d = x-wing;
    let puff = shpm_mul(shpm_ramp(-d,0.2,2.6),shpm_band(d+vec4f(2.8,0,0,0),2.45));
    let side = shpm_mul(shpm_ramp(x,11.5,14.5),shpm_ramp(z,115.0,120.0));
    let span = shpm_mul(side,shpm_window(y,vec4f(251.5,254.2,271.5,276)));
    let gain = (0.64+0.20*orc+0.14*saturate(a.malar)-0.12*elf)*adult;
    let pinch = 0.92+0.15*saturate(expr.nose_scrunch);
    let ala = gain*shpm_mul(span,0.50*puff-pinch*shpm_band(d,1.70));

    let dome_x = 4.0*(1.0+0.15*orc-0.12*elf);
    let dome = shpm_pad(p,vec3f(dome_x,268.2,143),vec3f(3.1,3.2,11.5));
    let cleft = shpm_pad(p,vec3f(0,268,144),vec3f(2.2,3,11));
    let supratip = shpm_mul(shpm_band(y-vec4f(274.5,0,0,0),2.5),
                            shpm_pad(p,vec3f(0,274.5,141),vec3f(7.5,4.5,11.5)));
    let keystone = shpm_mul(shpm_window(y,vec4f(274,279,293,299)),shpm_ramp(z,124.0,130.0));
    let edge = shpm_band(x-vec4f(5.2*(1.0+0.12*orc-0.12*elf),0,0,0),2.3);
    let tip_gain = (0.48+0.18*elf+0.12*lean-0.10*fat)*adult;
    let tip = tip_gain*(0.85*dome-0.36*cleft-0.40*supratip+0.38*shpm_mul(keystone,edge));

    let strut = shpm_band(x,2.35)-0.28*shpm_band(x-vec4f(4,0,0,0),1.65);
    let base = shpm_mul(shpm_window(y,vec4f(253,255.5,260.5,263.5)),
                        shpm_mul(shpm_ramp(z,131.5,135.5),shpm_ramp(-x,-7.5,-4.5)));
    let columella = (0.52+0.15*elf-0.12*orc)*shpm_mul(base,strut);

    // Converge from Cupid's bow to the columella. The narrower wet-seal
    // exclusion here is for shading only. The rig keeps the full lip seal.
    let t = (y-vec4f(240.5,0,0,0))/11.6;
    let column = x-vec4f(6.35,0,0,0)+3.6*t-shpm_mul(t,t);
    let columns = 0.78*shpm_band(column,1.65)-0.62*shpm_band(x,2.75);
    let phil = shpm_mul(shpm_window(y,vec4f(238.4,241,250.5,253.5)),
                        shpm_mul(shpm_ramp(z,123.0,130.0),shpm_ramp(-x,-13.5,-9.0)));
    let amp = max(0.32,0.85+0.20*elf-0.20*age.deflation-0.26*orc)*(1.0-0.35*saturate(expr.smile));
    let philtrum = amp*shpm_mul(phil,columns);
    return SHPM_FoldField(ala+tip+columella+philtrum,max(-ala.x/0.90,-philtrum.x/0.95));
}

// Retained Gaussian slope under a one-pixel box along its major axis.
// The footprint is a sampling parameter, constant for the spatial gradient.
fn shpm_resolve(sigma_mm: f32, fp_major_mm: f32) -> f32 {
    let s2 = sigma_mm*sigma_mm;
    let k = s2/(s2+fp_major_mm*fp_major_mm/12.0);
    return k*sqrt(k);
}

// Fragment only. Includes the remainder of the 2–12 mm planes and all
// sub-2.5 mm folds, including the unilateral scar. disp_mm is a shading
// height here. Use d_normal and crease_sharpness on the original rest chart.
fn shpm_eval_micro_folds(p_mm: vec3f, n_geo: vec3f, a: SHPM_Archetype, age_years: f32,
                         expr_weights: SHPM_Expression, fp_major_mm: f32) -> SHPM_Mesoscale {
    let f = shpm_meso_frames(p_mm,a);
    let pe = f.p_eye;
    let p = f.p_face;
    let orbit = shpm_radius2(pe,vec3f(31.6,301.8,111.5),vec3f(15.2,5.6,18));
    let seal = shpm_radius2(p,vec3f(0,232.5,129),vec3f(29,5,24));
    let orb_guard = shpm_scale_grad(shpm_ramp(orbit,1.05,1.70),f.jac_e);
    let lip_guard = shpm_scale_grad(shpm_ramp(seal,1.0,1.65),f.jac_f);
    let skin = shpm_mul(orb_guard,lip_guard);
    if (skin.x <= 0.0) { return SHPM_Mesoscale(); }

    let age = shpm_eval_aging(age_years);
    let chart = shpm_face_chart(f);
    let fp = fp_major_mm*max(max(1.0,f.inv.x),max(f.inv.y,f.inv.z));
    let planes = shpm_planes(f,a,age,expr_weights);
    let folds = shpm_fold_fields(chart,pe,shpm_eye_scale(f),age,expr_weights);
    let keep = shpm_resolve(0.73,fp);
    var h = shpm_resolve(2.0,fp)*planes.detail+keep*folds.fold_mm;
    var crease = keep*folds.crease_sharpness;

    if (pe.x > 14.0 && pe.x < 49.0 && pe.y > 270.0 && pe.y < 320.0) {
        let eye = shpm_orbital_relief(pe,a,age,expr_weights);
        let k = shpm_resolve(select(1.15,0.86,pe.y > 300.0),fp_major_mm);
        h += k*shpm_scale_grad(eye.height,f.jac_e);
        crease = max(crease,k*eye.crease);
    }
    if (p.x < 28.0 && p.y > 238.0 && p.y < 299.0 && p.z > 115.0) {
        let nose = shpm_nasal_relief(p,a,age,expr_weights);
        let k = shpm_resolve(1.05,fp);
        h += k*shpm_scale_grad(nose.height,f.jac_f);
        crease = max(crease,k*nose.crease);
    }
    let orc = saturate(a.orc);
    if (orc > 0.0) {
        // Blend the guarded torus by amplitude. Blending its cutoff too
        // would leak the extra shelf below 316 mm on partial morphs.
        let torus = shpm_brow_ridge(pe,shpm_brow_distance(pe,1.0),p_mm.y,1.0);
        h += orc*SHPM_BROW_SHARPNESS*shpm_resolve(3.5,fp_major_mm)*shpm_scale_grad(torus,f.jac_e);
        if (f.jac_e.x > 0.0) {
            let scar = shpm_scar_mm(pe,vec2f(20,336),vec2f(48,258));
            let k = orc*shpm_resolve(0.80,fp_major_mm);
            h += 0.62*k*shpm_scale_grad(scar,f.jac_e);
            crease = max(crease,-k*SHPM_SCAR_BEVEL*scar.x/SHPM_SCAR_DEPTH_MM);
        }
    }
    return shpm_relief(shpm_mul(skin,h),n_geo,skin.x*crease);
}

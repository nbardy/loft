// SPDX-License-Identifier: Apache-2.0
//@import "../materials/dfg_lut.wgsl"
//@import "../materials/openpbr.wgsl"
//@import "../materials/aniso_footprint.wgsl"
//@import "../noise/value3.wgsl"
//@import "../noise/bcc_field.wgsl"

// Skin in physical millimetres. Supply pixel vectors analytically, e.g.
// 1000 * aniso_world_fp(...).dx_m for a rigid head authored in metres.
// Use rest coordinates for the procedural field. Rotate its gradient into
// the shading frame along with the chart slopes before sm_prepare.
const SM_PEGIM = 2.0;
const SM_INES_CLIP_K = 4.6;
const SM_INES_LIP_CLIP_K = 2.35;
const SM_GRENK = vec3f(1.07, 0.985, 0.92);

struct SM_Chart {
    taps: Aniso2Tap,
    dual: mat2x3f,
    uv_per_mm: mat2x2f,
}

// pu,pv are the original dP/du,dP/dv, including shear and scale. The
// dual J(J^T J)^-1 maps height gradients to surface slopes. Its transpose
// maps a physical displacement to UV. Normalizing pu and pv first would
// bake the forehead's 1.346x chart stretch into pores and diffusion.
fn sm_chart_footprint(pu: vec3f, pv: vec3f, dx_mm: vec3f, dy_mm: vec3f,
                      tex_dim: f32, max_lod: f32) -> SM_Chart {
    let area = cross(pu,pv);
    let area2 = dot(area,area);
    let trace = dot(pu,pu) + dot(pv,pv);
    if area2 <= 1e-12 * trace * trace {
        // Collapsed pole. Suppress chart relief and retain rest-space detail.
        return SM_Chart(Aniso2Tap(max_lod, tex_dim, tex_dim, vec2f(0)),
                        mat2x3f(), mat2x2f());
    }
    let dual = mat2x3f(cross(pv,area)/area2, cross(area,pu)/area2);
    let pull = transpose(dual);
    let taps = aniso_ellipse_2tap(tex_dim*(pull*dx_mm), tex_dim*(pull*dy_mm),
                                  tex_dim, 2.0, max_lod);
    let t = normalize(pu);
    let b = cross(normalize(area), t);
    return SM_Chart(taps, dual, mat2x2f(pull*t, pull*b));
}

// Bounds delimit a padded, mip-aligned rectangular tile in a square atlas.
fn sm_last_mip(tex: texture_2d<f32>, bounds: vec4f) -> f32 {
    let span = (bounds.zw-bounds.xy)*vec2f(textureDimensions(tex));
    return min(f32(textureNumLevels(tex)-1u),floor(log2(max(1.0,min(span.x,span.y)))));
}

// Use the same SVD taps for pigment, mean slope and raw moments. Keep
// even the coarser half of a trilinear lookup inside the tile.
fn sm_atlas_2tap(tex: texture_2d<f32>, lin: sampler, uv: vec2f, taps: Aniso2Tap,
                 bounds: vec4f, bias: f32) -> vec4f {
    let size = vec2f(textureDimensions(tex));
    let lod = clamp(taps.lod + bias, 0.0, sm_last_mip(tex,bounds));
    let inset = min(0.5*exp2(ceil(lod))/size, 0.5*(bounds.zw-bounds.xy));
    let lo = bounds.xy + inset;
    let hi = max(lo, bounds.zw - inset);
    let a = clamp(uv-taps.delta_st, lo, hi);
    let b = clamp(uv+taps.delta_st, lo, hi);
    return 0.5*(textureSampleLevel(tex,lin,a,lod) + textureSampleLevel(tex,lin,b,lod));
}

// Average raw moments at uv +/- taps.delta_st, lod = taps.lod. Height is
// in mm, mean = E[(hu,hv)], second = E[(hu²,hu hv,hv²)]. Return physical
// gradient xyz and trace of the unresolved tangent covariance in w.
fn sm_chart_relief(chart: SM_Chart, mean: vec2f, second: vec3f) -> vec4f {
    let var_uv = max(vec2f(0), second.xz - mean*mean);
    let limit = sqrt(var_uv.x*var_uv.y);
    let cov = clamp(second.y - mean.x*mean.y, -limit, limit);
    let u = chart.dual[0];
    let v = chart.dual[1];
    let trace = dot(var_uv, vec2f(dot(u,u),dot(v,v))) + 2.0*cov*dot(u,v);
    return vec4f(chart.dual * mean, max(0.0,trace));
}

struct SM_Breakup {
    height_mm: f32,
    gradient: vec3f,
    variance_trace: f32,
    log_mel_blood: vec2f,
    spec_mul: f32, // local film coverage multiplier, including resolved grooves
}

// Largest singular value of the two mm/pixel columns. Use this width for
// glints too. Even two short columns can describe a long, sheared pixel.
fn sm_fp_major(dp: mat2x3f) -> f32 {
    let a = dot(dp[0],dp[0]);
    let b = dot(dp[0],dp[1]);
    let c = dot(dp[1],dp[1]);
    return sqrt(0.5*(a+c) + length(vec2f(0.5*(a-c),b)));
}

fn sm_quintic(t: f32) -> f32 {
    let x = saturate(t);
    return saturate(x*x*x*(10.0 + x*(6.0*x-15.0)));
}

// Approximate a major-axis pixel box by a Gaussian of variance w²/12.
// Taper the remaining tail to zero with two continuous derivatives.
fn sm_band_keep(fp_major: f32, sigma_mm: f32, cutoff_mm: f32) -> f32 {
    let s2 = sigma_mm*sigma_mm;
    let r = s2/(s2 + fp_major*fp_major/12.0);
    return r*sqrt(r)*sm_quintic((cutoff_mm-fp_major)/(0.75*cutoff_mm));
}

// Soft 3D Voronoi cobblestone epidermal domes (0.52 mm pitch) + steep embedded
// pore craters with lifted rims. Separates cell_gain from pore_gain so periorbital
// lids keep Nobody-grade cobblestone micro-cells even where oil pores shrink.
fn sm_epidermis_split(rest_mm: vec3f, fp_major: f32, pore_gain: f32, cell_gain: f32, seed: u32) -> SM_Breakup {
    let pitch = 0.52;
    let diameter = 0.22;
    let lattice_mm = pitch * (2.0/sqrt(3.0)); // BCC nearest neighbours
    let support = 0.86*lattice_mm;
    let radius = 0.5*diameter*sqrt(13.0/3.0); // includes the lifted rim
    // Cobblestone cells stay crisp at 1:1 macro and survive cleanly into portrait
    // distance (0.40 mm/px); lifted-rim pores survive through 0.396 mm/px.
    let k = vec2f(sm_band_keep(fp_major,0.28*pitch,1.24*pitch),
                  sm_band_keep(fp_major,0.36*diameter,1.80*diameter));
    let cg = clamp(cell_gain,0.0,1.25);
    let depth = vec2f(cg*0.0125, max(0.0,pore_gain)*0.060);
    // Tangent power calibrated against normalized PEGIM=2.0 narrow normals
    // (0.65 finite-tilt normalization factor) so all 5 subjects hold <=1.5% zoom drift.
    let cell_slope = 2.97*OP_PI*depth.x/pitch;
    // Integral of x^4 (5-13x²)² (1-x²)^6 on [0,1] = (1024/255255)*(320/57).
    let pit_integral = (8.0*OP_PI/3.0)*(100.0/9.0)*(1024.0/255255.0)*(320.0/57.0);
    let power = 0.65*vec2f((2.0/3.0)*cell_slope*cell_slope,
                           1.264*pit_integral*radius*depth.y*depth.y/(lattice_mm*lattice_mm*lattice_mm));
    var detail: SM_Breakup;
    detail.variance_trace = dot(1.0-k*k,power);
    detail.spec_mul = 1.0;
    if k.x == 0.0 || (pore_gain <= 0.0 && cell_gain <= 0.0) { return detail; }

    // Rotate the lattice off anatomical axes + low-freq organic warp (max |J-I| < 0.07).
    let axes = mat3x3f(vec3f(1,4,8),vec3f(8,-4,1),vec3f(4,7,-4))*(1.0/9.0);
    let warp = 0.16*vec3f(sin(0.41*rest_mm.y+0.27*rest_mm.z),
                          sin(0.39*rest_mm.z-0.31*rest_mm.x),
                          sin(0.43*rest_mm.x+0.29*rest_mm.y));
    let p = (axes*(rest_mm+warp))/lattice_mm;
    var mass = 0.045; // bounds log curvature in the widest interstices
    var q6_sum = 0.0;
    var lap = 0.0;
    var d_lap = vec3f(0);
    var moment = vec3f(0);
    var diagonal = vec3f(0);
    var off_diag = vec3f(0);
    var pit = vec4f(0);
    // Support + maximum jitter = one lattice step. Eight corners per
    // sublattice suffice, including near negative integer coordinates.
    for (var layer = 0u; layer < 2u; layer++) {
        let pos = p - 0.5*f32(layer);
        let base = bitcast<vec3u>(vec3i(floor(pos)));
        let f = fract(pos);
        for (var i = 0u; i < 8u; i++) {
            let corner = (vec3u(i) >> vec3u(0,1,2)) & vec3u(1);
            let id = (base+corner)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
            let h = hash_u(id.x ^ id.y ^ id.z ^ (seed + layer*0x9e3779b9u));
            let bytes = vec3f((vec3u(h) >> vec3u(0,8,16)) & vec3u(255));
            let delta = (f-vec3f(corner)-0.30*(bytes/255.0-0.5))*lattice_mm;
            let d = delta/support;
            let q = max(0.0,1.0-dot(d,d));
            let q4 = (q*q)*(q*q);
            let q5 = q4*q;
            let q6 = q5*q;
            mass += q6*q;
            q6_sum += q6;
            moment += q6*d;
            let v = q5*d;
            diagonal += v*d;
            off_diag += v*d.yzx; // xy, yz, zx of the symmetric second moment
            // lap = -Laplacian(S)/42 in support units.
            lap += 5.0*q6 - 4.0*q5;
            d_lap += (40.0*q4 - 60.0*q5)*d;

            // A spherical section stays circular on any tangent plane.
            // P = (13t/3 - 1)(1-t)^4 integrates to zero in 3D. Its sign
            // changes at 0.11 mm with a lifted crater rim and C2 slope.
            if k.y > 0.0 {
                let u = delta/radius;
                let t = dot(u,u);
                let w = max(0.0,1.0-t);
                // Higher occupancy (62.5%) for richer epidermal pore fields.
                let occupied = f32(((h >> 29u) & 7u) < 5u);
                pit += occupied*w*w*w*vec4f((10.0/3.0)*(5.0-13.0*t)*u,w*((13.0/3.0)*t-1.0));
            }
        }
    }
    // grad S = -14 moment. Differentiate the normalization as well as
    // the kernel so slope remains continuous at multi-way junctions.
    let mean = moment/mass;
    let correction = (14.0/3.0)*dot(mean,mean);
    let cell = lap/mass + correction;
    let second = diagonal*mean + off_diag*mean.yzx + off_diag.zxy*mean.zxy;
    let jac_mean = (q6_sum*mean - 12.0*second)/mass;
    let grad = d_lap/mass + 14.0*(cell+correction)*mean + (28.0/3.0)*jac_mean;
    let relief = k*depth;
    detail.height_mm = dot(relief,vec2f(cell,pit.w));
    let slope = relief/vec2f(support,radius);
    detail.gradient = transpose(axes)*(grad*slope.x + pit.xyz*slope.y);
    // Crisp film contrast: raised cobblestone domes catch oil (+1.85), sulci & craters drop matte (0.12).
    detail.spec_mul = sm_groove_occlusion(1.0 + 16.5*detail.height_mm,1.0);
    return detail;
}

fn sm_epidermis(rest_mm: vec3f, fp_major: f32, pore_gain: f32, seed: u32) -> SM_Breakup {
    return sm_epidermis_split(rest_mm,fp_major,pore_gain,pore_gain,seed);
}

// Two independently rotated, domain-warped, non-periodic Gaussian-sulcus
// dermal micro-furrow networks (primary 1.18 mm + secondary 0.74 mm).
// Replaces the old periodic cos(u) crossing axes to eliminate diagonal
// Fourier lattice spikes while preserving organic dermal grain and exact
// zoom-conserved tangent slope variance.
fn sm_diamond_grooves(rest_mm: vec3f, fp_major: f32, pore_gain: f32, seed: u32) -> SM_Breakup {
    var out: SM_Breakup;
    out.spec_mul = 1.0;
    let gain = 0.48 + 0.52*saturate(pore_gain);
    let k1 = sm_band_keep(fp_major,0.24,1.12);
    let k2 = sm_band_keep(fp_major,0.15,0.68);
    // Unit-gain tangent slope powers (2/3)*E[|grad|^2] calibrated by 100k-point
    // Monte Carlo integration of the exact chain-rule gradients below.
    let g2 = gain*gain;
    out.variance_trace = g2*(0.003540*(1.0-k1*k1) + 0.003551*(1.0-k2*k2));
    if k1 <= 0.0 && k2 <= 0.0 { return out; }
    let w_scale = 3.1;
    let warp = bcc_noise(rest_mm/w_scale,seed+607u);
    var h = 0.0;
    var grad = vec3f(0.0);
    var sulcus = 0.0;
    if k1 > 0.0 {
        let p1_mm = 1.18;
        let a1 = 0.028*gain;
        let r1 = mat3x3f(vec3f(2,-6,-3),vec3f(6,3,-2),vec3f(3,-2,6))*(1.0/7.0);
        let ax1 = vec3f(0.58,-0.44,0.68);
        let q1 = r1*(rest_mm + (0.62*warp.x)*ax1);
        let f1 = bcc_noise(q1/p1_mm,seed+613u);
        let gr1 = (transpose(r1)*f1.yzw)/p1_mm;
        let gt1 = gr1 + (dot(ax1,gr1)*(0.62/w_scale))*warp.yzw;
        let inv1 = 1.0/(0.155*0.155);
        let e1 = exp(-0.5*f1.x*f1.x*inv1);
        let c1 = 0.34525 - e1;
        h += k1*a1*c1;
        grad += (k1*a1*f1.x*inv1*e1)*gt1;
        sulcus += k1*0.62*c1;
    }
    if k2 > 0.0 {
        let p2_mm = 0.74;
        let a2 = 0.017*gain;
        let r2 = mat3x3f(vec3f(4,-8,-1),vec3f(7,4,-4),vec3f(4,1,8))*(1.0/9.0);
        let ax2 = vec3f(-0.52,0.64,0.56);
        let q2 = r2*(rest_mm + (0.48*warp.x)*ax2);
        let f2 = bcc_noise(q2/p2_mm,seed+619u);
        let gr2 = (transpose(r2)*f2.yzw)/p2_mm;
        let gt2 = gr2 + (dot(ax2,gr2)*(0.48/w_scale))*warp.yzw;
        let inv2 = 1.0/(0.145*0.145);
        let e2 = exp(-0.5*f2.x*f2.x*inv2);
        let c2 = 0.32552 - e2;
        h += k2*a2*c2;
        grad += (k2*a2*f2.x*inv2*e2)*gt2;
        sulcus += k2*0.38*c2;
    }
    out.height_mm = h;
    out.gradient = grad;
    // Recessed sulci drop film coverage matte while irregular plateaus catch oil.
    out.spec_mul = clamp(1.0 + 0.85*sulcus, 0.42, 1.38);
    return out;
}

// Pass regional pore_gain and cell_gain separately before adding diamond grooves
// and Nobody's kbPortre portrait-distance cluster bridge (0.46 / 1.05 / 2.30 mm).
fn sm_skin_detail_split(rest_mm: vec3f, fp_major: f32, pore_gain: f32, cell_gain: f32, seed: u32) -> SM_Breakup {
    let pitch = vec3f(0.46, 1.05, 2.30);
    let gain_p = 0.62 + 0.48*saturate(max(pore_gain,cell_gain));
    let height = gain_p * vec3f(0.044, 0.116, 0.170);
    // Signed melanin/Hb micro-mottling across skin-cell clusters.
    let mottle_gain = vec3f(0.080, 0.108, 0.235);
    var result = sm_epidermis_split(rest_mm,fp_major,pore_gain,cell_gain,seed);
    let dia = sm_diamond_grooves(rest_mm,fp_major,cell_gain,seed);
    result.height_mm += dia.height_mm;
    result.gradient += dia.gradient;
    result.variance_trace += dia.variance_trace;
    result.spec_mul *= dia.spec_mul;
    var sheen = 0.0;
    for (var i = 0u; i < 3u; i++) {
        let k = sm_band_keep(fp_major,0.38*pitch[i],1.68*pitch[i]);
        let slope = height[i]/pitch[i];
        // Match crater-steepened slope energy on the 0.46 & 1.05 mm pore-cluster
        // bands with 0.78 finite-tilt calibration so mean gloss stays conserved.
        let crater_var = select(1.0, 1.38, i < 2u);
        result.variance_trace += 0.78 * 0.29235727 * crater_var * slope*slope * (1.0-k*k);
        if k > 0.0 {
            let key = hash_u(seed + 301u + i);
            let p = rest_mm/pitch[i];
            let field = 0.5 * bcc_noise(p, key);
            // Signed melanin/Hb patches below the 2.6 mm bake band (pre-KM).
            let mottle = sm_blotches(p,key+401u);
            // Steepen recessed pore-cluster dimples on bands 0 & 1 so portrait
            // distance retains real pore craters instead of soft wavy hills.
            let dimple = select(1.0, 1.0 + 0.95*saturate(-2.4*field.x), i < 2u);
            result.height_mm += k * height[i] * field.x;
            result.gradient += k * slope * dimple * field.yzw;
            result.log_mel_blood += k * mottle_gain[i] * mottle;
            if i == 2u {
                result.log_mel_blood.y += k * 0.95 * 0.28 * field.x;
                sheen += k * 1.18 * field.x;
            }
            if i == 1u { sheen += k * 1.90 * (field.x + 0.55*mottle.x); }
            if i == 0u { sheen += k * 2.20 * field.x; }
        }
    }
    result.spec_mul *= clamp(1.0 + 0.48*sheen, 0.20, 2.95);
    return result;
}

fn sm_skin_detail(rest_mm: vec3f, fp_major: f32, pore_gain: f32, seed: u32) -> SM_Breakup {
    return sm_skin_detail_split(rest_mm,fp_major,pore_gain,pore_gain,seed);
}

fn sm_kb_portre(rest_mm: vec3f, dx_mm: vec3f, dy_mm: vec3f, seed: u32) -> SM_Breakup {
    return sm_skin_detail(rest_mm,sm_fp_major(mat2x3f(dx_mm,dy_mm)),1.0,seed);
}

struct SM_Surface {
    chart: SM_Chart,
    pigment: vec4f, // log melanin, log blood, bilirubin, pore mask
    oil: f32,
    relief: vec4f,
    detail: SM_Breakup,
}

// The three Tier 2 plates share a square layout and mip chain. Pass
// posed tangents and analytic screen-pixel spans in mm. Relief contains
// gradients per *unit UV*, so its raw second moments are in mm²/UV².
fn sm_sample_surface(pigment: texture_2d<f32>, slope: texture_2d<f32>, moments: texture_2d<f32>,
                     lin: sampler, uv: vec2f, bounds: vec4f, pu: vec3f, pv: vec3f,
                     dp: mat2x3f, rest_mm: vec3f, rest_to_world: mat3x3f,
                     ear: f32, seed: u32) -> SM_Surface {
    let size = f32(textureDimensions(pigment).x);
    let last = sm_last_mip(pigment,bounds);
    let chart = sm_chart_footprint(pu,pv,dp[0],dp[1],size,last);
    let color = sm_atlas_2tap(pigment,lin,uv,chart.taps,bounds,0.0);
    let mean = sm_atlas_2tap(slope,lin,uv,chart.taps,bounds,0.0);
    let second = sm_atlas_2tap(moments,lin,uv,chart.taps,bounds,0.0);
    // Fold power left beyond the *last available* mip into variance.
    // Attenuating the second moment as well loses the glancing highlight.
    let unresolved = chart.taps.eff_tx/exp2(last);
    let keep = 1.0-smoothstep(1.0,3.0,unresolved);
    let relief = sm_chart_relief(chart,keep*mean.xy,second.xyz);
    let rest_dp = transpose(rest_to_world)*dp;
    let fp_major = sm_fp_major(rest_dp);
    var detail = sm_skin_detail(rest_mm,fp_major,1.0,seed);
    // Auricle grain replaces stretched chart pores. Both its height and
    // its pigment follow the same rest-space feature through head turns.
    let mask = saturate(ear);
    if mask > 0.0 {
        let pitch = 0.54;
        let k = sm_band_keep(fp_major,0.37*pitch,1.6*pitch);
        let grain = 0.5*bcc_noise(rest_mm/pitch,seed+401u);
        let height = 0.042*mask;
        detail.height_mm += height*k*grain.x;
        detail.gradient += (height/pitch)*k*grain.yzw;
        detail.log_mel_blood += mask*k*vec2f(0.12,-0.16)*grain.x;
        detail.variance_trace += 0.29235727*height*height/(pitch*pitch)*(1.0-k*k);
    }
    detail.gradient = rest_to_world*detail.gradient;
    let chart_gain = 1.0-mask;
    let filtered = vec4f(chart_gain*relief.xyz,chart_gain*chart_gain*relief.w);
    return SM_Surface(chart,color,mean.z,filtered,detail);
}

// Inés film. Supply green reflectance at the same material point at the
// working mip and mip + 2.95. Apply to the narrow share before DFG debit.
fn sm_groove_occlusion(fine_g: f32, broad_g: f32) -> f32 {
    let relief = (fine_g-broad_g) / max(0.18, broad_g);
    return 1.0 + 0.88*tanh(10.5*relief);
}

// Sample linear reflectance after pigment conversion. A log-Hb channel
// would invert the sign of the groove and light up its floor.
fn sm_film_groove(albedo: texture_2d<f32>, lin: sampler, uv: vec2f,
                  chart: SM_Chart, bounds: vec4f, lip: f32) -> f32 {
    let fine = sm_atlas_2tap(albedo,lin,uv,chart.taps,bounds,0.0).g;
    let broad = sm_atlas_2tap(albedo,lin,uv,chart.taps,bounds,2.95).g;
    let relief = (fine-broad)/max(0.18,broad);
    let furrows = clamp(1.0 + 0.83*tanh(9.0*relief),0.22,1.83);
    return mix(sm_groove_occlusion(fine,broad),furrows,saturate(lip));
}

fn sm_melanin_darkness(melanin: f32, oblique_gain: f32) -> f32 {
    return saturate(max(oblique_gain,smoothstep(0.06,0.22,melanin)));
}

// Direct GGX widths for an unresolved patch. Oil has already set the
// narrow population's area in sm_prepare_film. Limit its effect on width.
fn sm_skin_alpha(zone: vec2f, oil: f32, dark_mask: f32) -> vec2f {
    let sebum = smoothstep(0.1,0.9,saturate(oil));
    let floor_n = mix(0.19,0.225,saturate(dark_mask));
    let narrow = max(floor_n,zone.x*(1.0-0.14*sebum));
    return vec2f(narrow,min(0.70,max(zone.y,narrow+0.18)));
}

// Supply detail.spec_mul * groove here, and just the atlas groove to
// sm_prepare_film. Both widths track the same film coverage as the DFG
// debit. Mix in wet lip widths afterwards, outside the dry skin floors.
fn sm_skin_alpha_spatial(zone: vec2f, oil: f32, dark_mask: f32, groove: f32) -> vec2f {
    let base = sm_skin_alpha(zone,oil,dark_mask);
    let sebum = smoothstep(0.1,0.9,saturate(oil));
    let dark = saturate(dark_mask);
    // Crisp raised cobblestone domes & pore rims catch living lipid highlights
    // (0.15-0.205) while recessed pore craters & sulci drop dead matte (0.51-0.56).
    let plateau = mix(0.175-0.025*sebum,0.205-0.020*sebum,dark);
    let valley = 0.56-0.05*sebum;
    let raised = smoothstep(1.0,1.44,groove);
    let recessed = 1.0-smoothstep(0.26,1.0,groove);
    let shift = raised*min(0.0,plateau-base.x) + recessed*max(0.0,valley-base.x);
    let narrow = base.x+shift;
    let broad = min(0.70,max(narrow+0.18,base.y+0.65*shift));
    return vec2f(narrow,broad);
}

fn sm_tzone_f0_mul(tzone_f0: f32, tzone_mask: f32, dark_mask: f32) -> f32 {
    let cap = mix(1.15,1.07,saturate(dark_mask));
    return mix(1.0,clamp(tzone_f0,0.0,cap),saturate(tzone_mask));
}

// Coupled expression-driven malar/canthal skin appearance residual (Humanoit
// adaptation). Returns (d_log_hb, d_alpha_narrow, oil_mul); exact identity
// (0.0, 0.0, 1.0) at neutral (smile == 0 or squint == 0) and outside mask_malar.
fn sm_expr_skin_delta(smile: f32, squint: f32, mask_malar: f32) -> vec3f {
    let interaction = saturate(smile) * saturate(squint) * saturate(mask_malar);
    return vec3f(0.10*interaction, 0.04*interaction, 1.0 - 0.18*interaction);
}

// Preserve full dielectric Fresnel luminance across all melanin levels so
// dark skin retains natural grazing sheen and diffuse DFG debit matches
// specular. Keep only a subtle unit-luminance substrate tint for warmth.
fn sm_grazing_spec_rolloff(n: vec3f, view: vec3f, rho: vec3f, dark_mask: f32) -> vec3f {
    let d = saturate(dark_mask);
    let x = 1.0-saturate(dot(n,view));
    let g = x*x*x;
    let lw = vec3f(0.2126,0.7152,0.0722);
    let raw = clamp(rho/max(dot(rho,lw),1e-4),vec3f(0.65),vec3f(1.35));
    let chroma = raw/dot(raw,lw);
    return mix(vec3f(1.0),chroma,(0.04+0.10*g)*d+0.02*g);
}

// Returns the SH increment to add once. At oblique angles a high-melanin
// surface responds in its own hue, including for a signed SH residual.
// For irradiance pass white or a weak unit-luminance guide. Burley applies
// pigment at exit. Keep the ramp through grazing and the initial slope at 0.98.
fn sm_ines_sidelight_sh(diffuse: vec3f, sh: vec3f, view_head_x: f32, dark_mask: f32) -> vec3f {
    let oblique = smoothstep(0.45,0.85,abs(view_head_x))*saturate(dark_mask);
    let lw = vec3f(0.299,0.587,0.114);
    let guide = diffuse/max(1.0,dot(diffuse,lw));
    let lum = dot(sh,lw);
    return mix(sh, guide * (0.40*tanh(lum*2.45)), oblique);
}

// Gentle high-threshold C1 rational shoulder for secondary film/lip glare only.
// Preserves exact linear dielectric Fresnel energy below knee = 0.85 so diffuse
// DFG debit matches primary GGX specular and unbiased glints stay zero-mean.
fn sm_ines_rational_clip(spec: vec3f, k: f32) -> vec3f {
    let s = max(spec,vec3f(0.0));
    let ke = 0.25*max(k,0.0);
    let knee = vec3f(0.85);
    let over = max(s-knee,vec3f(0.0));
    return min(s,knee) + over/(1.0 + ke*over);
}

struct SM_Lobe {
    to_local: mat3x3f,
    v: vec3f,
    alpha: f32,
    compensation: f32,
    albedo: f32,
}

struct SM_Skin {
    narrow: SM_Lobe,
    broad: SM_Lobe,
    n_micro: vec3f,
    n_wide: vec3f,
    f0: f32,
    narrow_share: f32,
    diffuse_pass: f32,
}

fn sm_lobe(n: vec3f, view: vec3f, alpha: f32, trace: f32,
           f0: f32, lut: texture_2d<f32>) -> SM_Lobe {
    let frame = transpose(openpbr_frame(n, vec3f(1,0,0)));
    let v = frame * view;
    // The input is a slope width. OpenPBR accepts perceptual roughness.
    let r = min(1.0, openpbr_fold_slope_variance(sqrt(alpha), trace));
    let dfg = dfg_lookup(lut, saturate(v.z), r).rg;
    let comp = energy_compensation(dfg, vec3f(f0)).x;
    let albedo = select(0.0, saturate((f0*dfg.x + dfg.y)*comp), v.z > 0.0);
    return SM_Lobe(frame, v, r*r, comp, albedo);
}

// Prepare once per view. n_deep retains the large form and filtered folds.
// relief = sm_chart_relief(...) or (physical gradient, variance trace).
// Supply the two *mesh* normal changes per pixel, independent of relief.
// alpha_xy = (narrow,broad) before filtering. Oil and groove set coverage.
fn sm_prepare(n_deep: vec3f, view: vec3f, relief: vec4f, portrait: SM_Breakup,
              dn: vec3f, dm: vec3f, alpha_xy: vec2f, oil: f32, groove: f32,
              lut: texture_2d<f32>) -> SM_Skin {
    return sm_prepare_film(n_deep,view,relief,portrait,dn,dm,alpha_xy,oil,groove,lut,1.0,0.30);
}

fn sm_prepare_film(n_deep: vec3f, view: vec3f, relief: vec4f, portrait: SM_Breakup,
                   dn: vec3f, dm: vec3f, alpha_xy: vec2f, oil: f32, groove: f32,
                   lut: texture_2d<f32>, f0_mul: f32, broad_gain: f32) -> SM_Skin {
    let gradient = relief.xyz + portrait.gradient;
    let tangent = gradient - n_deep*dot(n_deep,gradient);
    let n0 = normalize(n_deep - tangent);
    let nf = n0 - n_deep;
    // Deep macro folds already live in n_deep; keep SM_PEGIM=2.0 active across
    // crisp pore rims & diamond micro-grooves while clamping only extreme >35 deg spikes.
    let crease = smoothstep(0.32, 0.68, length(nf));
    let gain = mix(vec2f(SM_PEGIM,broad_gain), vec2f(1), crease);
    let narrow = normalize(n_deep + gain.x*nf);
    let broad = normalize(n_deep + gain.y*nf);
    // Leave room for dry pore floors before folding subpixel variance.
    let alpha = clamp(alpha_xy, vec2f(0.08,0.28), vec2f(0.54,0.70));
    // dn and dm span full pixels. Integrate each linear normal ramp
    // over [-1/2,1/2] before OpenPBR halves the covariance trace.
    // Treating the endpoint differences as RMS made curved skin waxy.
    let curvature = min(0.36, (dot(dn,dn)+dot(dm,dm))/12.0);
    let missing = max(0.0,relief.w) + portrait.variance_trace;
    let trace = curvature + gain*gain*missing;
    let sebum = saturate(oil);
    let f0 = 0.028 * f0_mul * (0.8 + 0.4*sebum);
    let pay = mix(0.34 + 0.30*sebum, 0.8, 0.5*smoothstep(0.1,0.9,sebum));
    // Keep the calibrated valley response. On a raised bank, distribute
    // extra oil over the remaining dry area with a unit-slope shoulder.
    // A hard clamp to one erased the broad lobe across whole clusters.
    let film = max(0.0,portrait.spec_mul*groove);
    let extra = pay*max(0.0,film-1.0);
    let share = pay*min(1.0,film) + (1.0-pay)*extra/(1.0-pay+extra);
    let sharp = sm_lobe(narrow, view, alpha.x, trace.x, f0, lut);
    let wide = sm_lobe(broad, view, alpha.y, trace.y, f0, lut);
    // One dielectric population split by area. Debit exactly the same two
    // compensated directional integrals and shares used for reflection.
    let debit = mix(wide.albedo, sharp.albedo, share);
    return SM_Skin(sharp, wide, n0, n_deep, f0, share, 1.0-debit);
}

fn sm_projected_ggx(lobe: SM_Lobe, light: vec3f, f0: f32) -> f32 {
    let l = lobe.to_local * light;
    return max(l.z,0.0) * eval_multiscatter_ggx(lobe.v, l, vec2f(lobe.alpha),
                                               vec3f(f0), vec3f(lobe.compensation)).x;
}

// Narrow and broad f*cos respectively. Multiply both by incident RGB and
// integrate over lights. Each normal already supplied its own projection.
fn sm_eval_specular(skin: SM_Skin, light: vec3f) -> vec2f {
    return vec2f(skin.narrow_share * sm_projected_ggx(skin.narrow, light, skin.f0),
                 (1.0-skin.narrow_share) * sm_projected_ggx(skin.broad, light, skin.f0));
}

// Seven Gaussian bands, sigma = (0, .12, .25, .5, 1, 2, 4) mm.
// Nobody's Burley fit is tabulated by diffusion length d, not radius 6d.
const SM_D_MM = array<f32,8>(0.07, 0.10, 0.14, 0.20, 0.28, 0.36, 0.44, 0.72);
const SM_LOCAL = array<vec3f,8>(
    vec3f(.248,.580,.055), vec3f(.179,.484,.114), vec3f(.129,.393,.122),
    vec3f(.091,.293,.138), vec3f(.065,.215,.134), vec3f(.051,.169,.117),
    vec3f(.041,.140,.100), vec3f(.026,.088,.066));
const SM_SPATIAL = array<vec4f,8>(
    vec4f(.117,0,0,0), vec4f(.223,0,0,0), vec4f(.323,.027,.007,0),
    vec4f(.326,.138,.015,0), vec4f(.296,.226,.064,0),
    vec4f(.275,.249,.139,.001), vec4f(.255,.250,.198,.015),
    vec4f(.180,.235,.265,.140));

fn sm_burley_d_mm(blood: f32) -> vec3f {
    let ratio = clamp(blood,0.004,0.15)/0.02;
    return vec3f(0.36,0.128,0.096) * pow(vec3f(ratio),vec3f(-0.13,-0.37,-0.27));
}

fn sm_burley_weights(d: f32) -> array<f32,7> {
    var i = 0u;
    for (var j = 1u; j < 7u; j++) {
        if d > SM_D_MM[j] { i = j; }
    }
    let t = saturate(log(max(d,SM_D_MM[0])/SM_D_MM[i]) / log(SM_D_MM[i+1u]/SM_D_MM[i]));
    let a = mix(SM_LOCAL[i], SM_LOCAL[i+1u], t);
    let b = mix(SM_SPATIAL[i], SM_SPATIAL[i+1u], t);
    // Rounded fit rows need renormalization (e.g. the red row sums to 1.001).
    let inv = 1.0 / (dot(a,vec3f(1)) + dot(b,vec4f(1)));
    let near = a*inv;
    let far = b*inv;
    return array<f32,7>(near.x,near.y,near.z,far.x,far.y,far.z,far.w);
}

fn sm_burley_kernel(blood: f32) -> array<vec3f,7> {
    let d = sm_burley_d_mm(blood);
    let r = sm_burley_weights(d.x);
    let g = sm_burley_weights(d.y);
    let b = sm_burley_weights(d.z);
    // Write complete RGB bands. Some CPU interpreters cannot assign
    // a dynamically indexed vector component inside an array element.
    var weights: array<vec3f,7>;
    for (var i = 0u; i < 7u; i++) {
        weights[i] = vec3f(r[i],g[i],b[i]);
    }
    return weights;
}

// Accumulate incident RGB at each of these three cosines for local bands.
// w = 0 everywhere. A tangent or back light receives no Lambert wrap.
fn sm_burley_cosines(skin: SM_Skin, light: vec3f) -> vec3f {
    let mid = normalize(mix(skin.n_micro, skin.n_wide, 0.6));
    return max(vec3f(0), vec3f(dot(skin.n_micro,light), dot(mid,light),
                               dot(skin.n_wide,light)));
}

// Source plate for broad bands. Store validity-premultiplied linear RGB
// and valid mass. Keep specular, through-light and vellus on separate plates.
fn sm_burley_source(albedo: vec3f, irradiance: vec3f, validity: f32) -> vec4f {
    return vec4f(sqrt(saturate(albedo))*irradiance, 1.0) * saturate(validity);
}

// Single-pass alternative to a prefiltered pyramid. Four-point normal
// quadrature per axis integrates each Gaussian directly from the same
// source. Supply a linear clamp sampler and an island-isolated source.
fn sm_burley_gather(plate: texture_2d<f32>, linear_clamp: sampler, uv: vec2f,
                    uv_per_mm: mat2x2f, center_source: vec3f) -> array<vec3f,4> {
    let nodes = vec4f(-2.33441422,-0.74196378,0.74196378,2.33441422);
    let mass = vec4f(0.045875855,0.454124145,0.454124145,0.045875855);
    let sigma = vec4f(0.5,1,2,4);
    var broad: array<vec3f,4>;
    for (var band = 0u; band < 4u; band++) {
        var sum = vec4f(0);
        for (var y = 0u; y < 4u; y++) {
            for (var x = 0u; x < 4u; x++) {
                let delta = uv_per_mm * (sigma[band] * vec2f(nodes[x],nodes[y]));
                sum += mass[x]*mass[y] * textureSampleLevel(plate, linear_clamp, uv+delta, 0.0);
            }
        }
        broad[band] = select(center_source, sum.rgb/max(sum.a,1e-6), sum.a > 1e-6);
    }
    return broad;
}

// local = three unpigmented irradiances. broad = four normalized filtered
// sqrt(A)*E samples from sm_burley_gather or the same Gaussian pyramid.
// Debit the exit once. A constant field returns diffuse_pass * A * E / pi.
fn sm_burley_diffuse(skin: SM_Skin, albedo: vec3f, blood: f32,
                     local: array<vec3f,3>, broad: array<vec3f,4>) -> vec3f {
    let w = sm_burley_kernel(blood);
    let root = sqrt(saturate(albedo));
    let fine = w[0]*local[0] + w[1]*local[1] + w[2]*local[2];
    let wide = w[3]*broad[0] + w[4]*broad[1] + w[5]*broad[2] + w[6]*broad[3];
    return (skin.diffuse_pass/OP_PI) * root * (root*fine + wide);
}

// Nobody kizarik. Each jittered centre is either an Hb patch or a
// melanin patch. Signed strength avoids changing the mean complexion.
// Radius + jitter < 1, so eight centres cover the entire support in 3D.
fn sm_blotches(p: vec3f, seed: u32) -> vec2f {
    let x = fract(p);
    let cell = bitcast<vec3u>(vec3i(floor(p)));
    var delta = vec2f(0);
    for (var i = 0u; i < 8u; i++) {
        let corner = (vec3u(i) >> vec3u(0,1,2)) & vec3u(1);
        let key = (cell+corner)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
        let h = hash_u(key.x ^ key.y ^ key.z ^ seed);
        let jitter = vec3f((vec3u(h) >> vec3u(0,8,16)) & vec3u(255));
        let d = x - vec3f(corner) - 0.44*(jitter/255.0-0.5);
        let q = saturate(1.0-dot(d,d)/(0.72*0.72));
        let strength = (f32(h >> 26u)-31.5)/31.5;
        let pigment = select(vec2f(0,1),vec2f(1,0.2),((h >> 24u) & 3u) == 0u);
        delta += pigment * (strength*sm_quintic(q));
    }
    return delta;
}

// Returns increments in natural log melanin and blood. age_w is the
// partition of unity over successive age keys. Keep the large complexion
// field continuous. Only high bands switch in 6 mm patches.
fn sm_kizarik(rest_mm: vec3f, age_w: vec4f, seed: u32) -> vec2f {
    let warp = 0.90*bcc_noise(rest_mm/1.9,seed+17u).yzw
             + 0.35*bcc_noise(rest_mm/0.7,seed+31u).yzw;
    let p = rest_mm + warp;
    let keys = vec4f(0,1,2,3);
    let phase = dot(keys,age_w);
    let threshold = saturate(0.5 + 0.85*bcc_noise(rest_mm/6.0,seed+91u).x);
    let t = floor(phase) + smoothstep(0.0,0.45,fract(phase)-0.55*threshold);
    let w = max(vec4f(0),1.0-abs(vec4f(t)-keys));
    // Keep the 17.5 mm complexion landmarks on the same sites for life.
    // Reuse the mature seed so the reference complexion stays unchanged.
    var low = vec2f(0.12,0.18)*bcc_noise(rest_mm/17.5,hash_u(seed+2u)+1u).x;
    var high = vec2f(0);
    for (var i = 0u; i < 4u; i++) {
        if age_w[i] <= 0.0 { continue; }
        let key = hash_u(seed+i);
        low += age_w[i]*0.21*sm_blotches(p/10.0,key);
        if w[i] > 0.0 {
            high += w[i]*(0.23*sm_blotches(p/5.0,key+2u)
                        + 0.18*sm_blotches(p/2.6,key+3u));
        }
    }
    // Only the independent sub-8 mm patches need equal-power blending.
    return low + high*inverseSqrt(max(dot(w,w),1e-6));
}

// R = wet coverage, G = sweat fraction, B = thick pool fraction.
// The fourth component attenuates the dry reflection just outside a
// shoreline. Sample the dikis-padded mask in physical millimetres.
struct SM_Wetness {
    coverage: f32,
    sweat: f32,
    pool: f32,
    dry_pass: f32,
}

fn sm_nem(mask: texture_2d<f32>, lin: sampler, uv: vec2f, uv_per_mm: mat2x2f) -> SM_Wetness {
    let center = saturate(textureSampleLevel(mask,lin,uv,0.0).rgb);
    var axis = vec2f(1,0);
    var inner = 0.0;
    var outer = 0.0;
    // Uniform disc in area. The inner three taps cover the first 4.5 mm.
    let rotate = mat2x2f(vec2f(-0.73736888,0.67549029),vec2f(-0.67549029,-0.73736888));
    for (var i = 0u; i < 12u; i++) {
        let r = 9.0*sqrt((f32(i)+0.5)/12.0);
        let wet = saturate(textureSampleLevel(mask,lin,saturate(uv+uv_per_mm*(r*axis)),0.0).r);
        if i < 3u { inner += wet; }
        outer += wet;
        axis = rotate*axis;
    }
    // Feather only contrast across the edge. A half-wet constant field
    // must retain exactly half its coverage with no dry fringe.
    let coverage = center.r - 0.75*max(0.0,center.r-inner/3.0);
    let shore = smoothstep(0.0,0.5,outer/12.0-center.r);
    return SM_Wetness(coverage,center.g,coverage*center.b,1.0-shore*mix(0.66,0.25,center.g));
}

// Apply before both halves of the Burley split, including GI feedback.
fn sm_wet_albedo(base: vec3f, wet: SM_Wetness) -> vec3f {
    let exponent = 1.0 + 0.03*wet.coverage*(1.0-0.8*wet.sweat);
    let value = 1.0 - 0.07*wet.coverage*(1.0-0.6*wet.sweat) - 0.05*wet.pool;
    return value * pow(saturate(base),vec3f(exponent));
}

// filmYumru. Return a posed slope and unresolved tangent variance.
// Differentiate the domain warp too, so bumps stay attached during motion.
fn sm_film_yumru(rest_mm: vec3f, dx_mm: vec3f, dy_mm: vec3f,
                 rest_to_world: mat3x3f, seed: u32) -> vec4f {
    let fp_major = sm_fp_major(mat2x3f(dx_mm,dy_mm));
    let warp = bcc_noise(rest_mm/2.4,seed+41u);
    let axis = vec3f(0.34,-0.28,0.19);
    let p = rest_mm + axis*warp.x;
    let pitch = vec2f(1.25,0.62);
    let k = vec2f(sm_band_keep(fp_major,0.37*pitch.x,1.6*pitch.x),
                  sm_band_keep(fp_major,0.37*pitch.y,1.6*pitch.y));
    let slope = 0.42*vec2f(0.8,0.6);
    var grad = vec3f(0);
    for (var i = 0u; i < 2u; i++) {
        grad += 0.5*slope[i]*k[i]*bcc_noise(p/pitch[i],seed+42u+i).yzw;
    }
    grad += warp.yzw*(dot(axis,grad)/2.4);
    let missing = 0.29235727*dot(slope*slope,1.0-k*k);
    return vec4f(rest_to_world*grad,missing);
}

fn sm_siyirma(view: vec3f, to_key: vec3f) -> f32 {
    return 1.0 - smoothstep(0.38,0.62,0.5+0.5*dot(view,to_key));
}

// Replace the narrow population and recompute its directional debit.
// bump is the sm_film_yumru result. Supply pre-gain pore variance,
// mean squared mesh normal change over the two pixel axes and
// (lip mask, upper lip fraction).
fn sm_wet_skin(dry: SM_Skin, wet: SM_Wetness, bump: vec4f, view: vec3f, to_key: vec3f,
               pore_var: f32, mesh_var: f32, film_width: f32, lip_upper: vec2f,
               groove: f32, lut: texture_2d<f32>) -> SM_Skin {
    var skin = dry;
    let n = dry.n_wide;
    let nf = dry.n_micro-n;
    let bridge = smoothstep(0.12,0.30,length(nf));
    let film = wet.coverage;
    let lip = saturate(lip_upper.x);
    let grazing = sm_siyirma(view,to_key);
    let sweat = wet.sweat;
    let gain = (1.6-sweat*mix(0.45,0.65,grazing))*(1.0-sweat*mix(0.30,0.42,grazing));
    let follow = mix(gain,0.60,bridge);
    let fine = mix(follow,0.60,lip);
    let tangent = bump.xyz - n*dot(n,bump.xyz);
    let coat = normalize(n + fine*nf - sweat*tangent);
    let amount = max(film,lip);
    if amount > 0.0 {
        let width = clamp(film_width,0.15,0.26);
        // Same box variance as the dry lobe. Add it once to the wet
        // population before mixing with the already filtered dry one.
        let oil_a2 = width*width;
        let lip_a2 = 0.011 + 0.014*saturate(lip_upper.y);
        let trace = fine*fine*max(0.0,pore_var) + sweat*sweat*bump.w;
        let wet_a2 = mix(oil_a2,lip_a2,lip) + clamp(mesh_var/12.0,0.0,0.18) + 0.5*trace;
        let dry_n = transpose(dry.narrow.to_local)[2];
        let a2 = mix(dry.narrow.alpha*dry.narrow.alpha,wet_a2,amount);
        skin.narrow = sm_lobe(normalize(mix(dry_n,coat,amount)),view,sqrt(a2),0.0,dry.f0,lut);
    }
    // Preserve the green-channel furrows even on a fully wet lip.
    let pay = mix(0.80,0.95,max(grazing,lip));
    skin.narrow_share = saturate(mix(dry.narrow_share*wet.dry_pass,pay*groove,amount));
    skin.diffuse_pass = 1.0 - mix(dry.broad.albedo,skin.narrow.albedo,skin.narrow_share);
    return skin;
}

// Weak key reflections otherwise cover a whole cheek. On the dark side
// break up the rim with sub-mm pools, widening the threshold at distance.
fn sm_film_light(key: vec3f, rim: vec3f, wet: SM_Wetness, key_visibility: f32,
                 rest_mm: vec3f, fp_mm: f32, seed: u32) -> vec3f {
    let key_gain = mix(0.25,1.35,smoothstep(0.03,0.14,key.g));
    let shade = wet.coverage*(1.0-saturate(key_visibility));
    var rim_gain = 1.0;
    if shade > 0.0 {
        let field = 0.5 + 0.5*bcc_noise(rest_mm/0.4,seed+45u).x;
        let width = 0.04 + 0.5*fp_mm/0.4;
        let pools = smoothstep(0.58-width,0.58+width,field);
        let resolved = 1.0-smoothstep(0.2,0.8,fp_mm);
        rim_gain = mix(1.0,mix(0.06,1.9,mix(0.34,pools,resolved)),shade);
    }
    return mix(1.0,key_gain,wet.coverage)*key + rim_gain*rim;
}

// Apply after integration. Only the lipid or lip lobe is compressed.
// The broad stratum corneum veil shifts the underlying diffuse hue.
fn sm_film_finish(diffuse: vec3f, broad: vec3f, coat: vec3f, lip: f32,
                  cavity_ao: f32, gren: f32) -> vec3f {
    let luma = vec3f(0.2126,0.7152,0.0722);
    let y = max(0.0,dot(diffuse,luma));
    let s = max(0.0,dot(broad,luma))*saturate(cavity_ao);
    let veil = saturate(gren)*smoothstep(0.15,0.65,s/(s+y+1e-5));
    let clip_k = mix(SM_INES_CLIP_K,SM_INES_LIP_CLIP_K,saturate(lip));
    let clipped = sm_ines_rational_clip(max(coat,vec3f(0)),clip_k);
    return mix(diffuse,y*SM_GRENK,veil) + broad + clipped;
}

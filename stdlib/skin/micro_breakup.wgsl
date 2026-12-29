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
const SM_PEGIM = 1.6;
const SM_INES_CLIP_K = 4.6;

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
    spec_mul: f32,
}

// kbPortre cluster bands survive the close-up pore fade. BCC gives an
// analytic gradient without chart seams. The softer pigment channel also
// modulates oil, so a light moves across marks fixed to the material.
fn sm_kb_portre(rest_mm: vec3f, dx_mm: vec3f, dy_mm: vec3f, seed: u32) -> SM_Breakup {
    let pitch = vec3f(0.46, 1.05, 2.3);
    let height = 0.30 * vec3f(0.026, 0.100, 0.360);
    let mel = 0.60 * vec3f(0.12, 0.10, 0.28);
    let sp = (dot(dx_mm,dx_mm) + dot(dy_mm,dy_mm))/24.0;
    let fp = sqrt(12.0*sp);
    let band = 1.0 - smoothstep(vec3f(0.30,0.75,1.5), vec3f(0.62,1.5,3.0), vec3f(fp));
    let ratio = pitch*pitch / (pitch*pitch + sp);
    let amplitude = band * ratio * sqrt(ratio);
    var result: SM_Breakup;
    var sheen = 0.0;
    for (var i = 0u; i < 3u; i++) {
        let k = amplitude[i];
        let slope = height[i]/pitch[i];
        // Two tangent axes of 0.5*bcc_noise. Its per-axis derivative
        // variance is 0.25 * 0.49992088 * (frequency*gain)^2 * 65535/65536.
        // A resolved amplitude k accounts for k² of the slope power.
        result.variance_trace += 0.29235727 * slope*slope * (1.0-k*k);
        if k > 0.0 {
            let key = hash_u(seed + 301u + i);
            let p = rest_mm/pitch[i];
            let field = 0.5 * bcc_noise(p, key);
            let offset = vec3f((vec3u(key) >> vec3u(0,8,16)) & vec3u(255u));
            let pigment = grain3(p + offset) - 0.5;
            result.height_mm += k * height[i] * field.x;
            result.gradient += k * slope * field.yzw;
            result.log_mel_blood.x += k * mel[i] * pigment;
            if i == 2u { result.log_mel_blood.y = k * 0.90 * 0.28 * field.x; }
            if i == 1u { sheen += k * 1.6 * (field.x + 0.6*pigment); }
            if i == 0u { sheen += k * 2.0 * pigment; }
        }
    }
    result.spec_mul = clamp(1.0 + 0.35*sheen, 0.25, 2.6);
    return result;
}

// Inés film. Supply green reflectance at the same material point at the
// working mip and mip + 2.95. Apply to the narrow share before DFG debit.
fn sm_groove_occlusion(fine_g: f32, broad_g: f32) -> f32 {
    let relief = (fine_g-broad_g) / max(0.18, broad_g);
    return 1.0 + 0.84*tanh(7.6*relief);
}

// Returns the SH increment to add once. At oblique angles a high-melanin
// surface responds in its own hue, including for a signed SH residual.
fn sm_ines_sidelight_sh(diffuse: vec3f, sh: vec3f, view_head_x: f32, dark_mask: f32) -> vec3f {
    let oblique = smoothstep(0.48, 0.92, abs(view_head_x)) * saturate(dark_mask);
    let lum = dot(sh, vec3f(0.299,0.587,0.114));
    return mix(sh, diffuse * (0.392*tanh(lum*5.75)), oblique);
}

// Optional display rolloff for the integrated lipid/lip highlight only.
// Pass SM_INES_CLIP_K for the calibrated response. Keep transport linear.
fn sm_ines_rational_clip(spec: vec3f, k: f32) -> vec3f {
    return spec / (1.0 + k*spec);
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
    let gradient = relief.xyz + portrait.gradient;
    let tangent = gradient - n_deep*dot(n_deep,gradient);
    let n0 = normalize(n_deep - tangent);
    let nf = n0 - n_deep;
    let crease = smoothstep(0.08, 0.24, length(nf));
    let gain = mix(vec2f(SM_PEGIM,0.30), vec2f(1), crease);
    let narrow = normalize(n_deep + gain.x*nf);
    let broad = normalize(n_deep + gain.y*nf);
    let alpha = clamp(alpha_xy, vec2f(0.22,0.42), vec2f(0.34,0.54));
    // Tokuyoshi–Kaplanyan. OpenPBR halves the trace internally. Only the
    // missing fine band follows the normal gain, never the mesh curvature.
    let curvature = min(0.18, 0.5*(dot(dn,dn)+dot(dm,dm)));
    let missing = max(0.0,relief.w) + portrait.variance_trace;
    let trace = 2.0*curvature + gain*gain*missing;
    let sebum = saturate(oil);
    let f0 = 0.028 * (0.8 + 0.4*sebum);
    let pay = mix(0.34 + 0.30*sebum, 0.8, 0.5*smoothstep(0.1,0.9,sebum));
    let share = saturate(pay * portrait.spec_mul * groove);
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
const SM_D_MM = array<f32,7>(0.07, 0.10, 0.14, 0.20, 0.28, 0.36, 0.44);
const SM_LOCAL = array<vec3f,7>(
    vec3f(.248,.580,.055), vec3f(.179,.484,.114), vec3f(.129,.393,.122),
    vec3f(.091,.293,.138), vec3f(.065,.215,.134), vec3f(.051,.169,.117),
    vec3f(.041,.140,.100));
const SM_SPATIAL = array<vec4f,7>(
    vec4f(.117,0,0,0), vec4f(.223,0,0,0), vec4f(.323,.027,.007,0),
    vec4f(.326,.138,.015,0), vec4f(.296,.226,.064,0),
    vec4f(.275,.249,.139,.001), vec4f(.255,.250,.198,.015));

fn sm_burley_d_mm(blood: f32) -> vec3f {
    let ratio = clamp(blood,0.004,0.15)/0.02;
    return vec3f(0.36,0.128,0.096) * pow(vec3f(ratio),vec3f(-0.13,-0.37,-0.27));
}

fn sm_burley_weights(d: f32) -> array<f32,7> {
    var i = 0u;
    for (var j = 1u; j < 6u; j++) {
        if d > SM_D_MM[j] { i = j; }
    }
    let t = saturate(log(d/SM_D_MM[i]) / log(SM_D_MM[i+1u]/SM_D_MM[i]));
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

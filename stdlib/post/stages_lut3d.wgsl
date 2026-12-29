// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 branchless OKLab / print-emulsion stages and table-backed 33^3 RGB10 LUT3D stage.

// 4=lut_mix
@group(1) @binding(5) var<storage, read> PrintControls: array<f32>;
const OKLAB_WARM_A: f32 = 0.008;
const OKLAB_WARM_B: f32 = 0.014;

// Stripped automatically by naga::compact whenever stage_lut3d_table is unused.
@group(1) @binding(0) var<storage, read> Lut3dGrade: array<u32>;

// Exact D65 OKLab matrices (Ottosson 2020, column-major, matching stdlib/post/lut.wgsl).
const LUT_OKLAB_FROM_SRGB = mat3x3f(
  vec3f(0.4122214708, 0.2119034982, 0.0883024619),
  vec3f(0.5363325363, 0.6806995451, 0.2817188376),
  vec3f(0.0514459929, 0.1073969566, 0.6299787005),
);

const LUT_OKLAB_FROM_LMS = mat3x3f(
  vec3f(0.2104542553, 1.9779984951, 0.0259040371),
  vec3f(0.7936177850, -2.4285922050, 0.7827717662),
  vec3f(-0.0040720468, 0.4505937099, -0.8086757660),
);

const LUT_LMS_FROM_OKLAB = mat3x3f(
  vec3f(1.0, 1.0, 1.0),
  vec3f(0.3963377774, -0.1055613458, -0.0894841775),
  vec3f(0.2158037573, -0.0638541728, -1.2914855480),
);

const LUT_SRGB_FROM_OKLAB_LMS = mat3x3f(
  vec3f(4.0767416621, -1.2684380046, -0.0041960863),
  vec3f(-3.3077115913, 2.6097574011, -0.7034186147),
  vec3f(0.2309699292, -0.3413193965, 1.7076147010),
);

fn lut_stage_luma(c: vec3f) -> f32 {
  return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

fn lut_stage_cbrt_signed(v: vec3f) -> vec3f {
  let a = abs(v);
  let p = pow(max(a, vec3f(1e-6)), vec3f(1.0 / 3.0));
  return select(vec3f(0.0), sign(v) * p, a > vec3f(1e-6));
}

// Branchless photographic soft shoulder at knee = 0.78 (1 / 0.22 = 4.5454545).
fn lut_stage_soft_shoulder(c: vec3f) -> vec3f {
  let peak = max(c.r, max(c.g, c.b));
  let over = max(peak - 0.78, 0.0) * 4.5454545;
  let comp = 0.78 + 0.22 * over / (1.0 + over);
  let scaled = c * (comp / max(peak, 1e-5));
  let roll = smoothstep(0.78, 1.0, comp);
  let rolled = mix(scaled, vec3f(lut_stage_luma(scaled)) * vec3f(1.018, 1.0, 0.972), 0.16 * roll * roll);
  return select(c, rolled, peak > 0.78);
}

// Stage: D65 OKLab gentle perceptual shoulder + subtle warm highlight / cool shadow split-tone.
fn stage_oklab_print(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let lab = LUT_OKLAB_FROM_LMS * lut_stage_cbrt_signed(LUT_OKLAB_FROM_SRGB * c);
  let l_shaped = lab.x / (1.0 + 0.08 * max(lab.x, 0.0));
  let split = smoothstep(0.25, 0.85, lab.x) * 2.0 - 1.0;
  let styled = vec3f(
    l_shaped,
    lab.y * 1.05 + OKLAB_WARM_A * split,
    lab.z * 1.04 + OKLAB_WARM_B * split,
  );
  let lms_ = LUT_LMS_FROM_OKLAB * styled;
  let film = max(LUT_SRGB_FROM_OKLAB_LMS * (lms_ * lms_ * lms_), vec3f(0.0));
  return vec4f(mix(c, film, saturate(PrintControls[4])), p.a);
}

// Stage: Branchless Clean Kodak 2383 Orbital print emulsion in linear display light [0, 1].
// Distilled from cinema_looks.wgsl lookId == 6 with pre-folded blend weights for tight ALU.
fn stage_print_2383(p: vec4f) -> vec4f {
  let lin0 = max(p.rgb, vec3f(0.0));
  let y = lut_stage_luma(lin0);
  let sh_w = 1.0 - smoothstep(0.003, 0.22, y);
  let mid_w = smoothstep(0.012, 0.12, y) * (1.0 - smoothstep(0.48, 0.95, y));
  let hi_w = smoothstep(0.20, 0.85, y);
  let toe = vec3f(0.0006, 0.0012, 0.0028) * exp(y * -26.0);
  let cool_w = saturate((lin0.b - lin0.r * 0.82) / (y + 0.025)) * mid_w;
  let tint = mix(vec3f(1.0), vec3f(0.9104, 0.9680, 1.1024), sh_w)
    * mix(vec3f(1.0), vec3f(1.0126, 1.0000, 0.9874), mid_w)
    * mix(vec3f(1.0), vec3f(1.0275, 1.0055, 0.9670), hi_w)
    * mix(vec3f(1.0), vec3f(0.9640, 1.0000, 1.0450), cool_w);
  let graded = lut_stage_soft_shoulder(lin0 * tint + toe);
  return vec4f(saturate(mix(lin0, graded, saturate(PrintControls[4]))), p.a);
}

// Stage: Branchless Greig Fraser 35mm Dune print curve in linear display light [0, 1].
// Restrained desaturation, cool-slate toe, sand-amber highlight shoulder.
fn stage_print_dune(p: vec4f) -> vec4f {
  let lin0 = max(p.rgb, vec3f(0.0));
  let y = lut_stage_luma(lin0);
  let muted = mix(vec3f(y), lin0, 0.86);
  let sh_w = 1.0 - smoothstep(0.005, 0.26, y);
  let hi_w = smoothstep(0.24, 0.86, y);
  let toe = vec3f(0.0010, 0.0016, 0.0026) * exp(y * -22.0);
  let tint = mix(vec3f(1.0), vec3f(0.9304, 0.9652, 1.0348), sh_w)
    * mix(vec3f(1.0), vec3f(1.0620, 1.0124, 0.9132), hi_w);
  let graded = lut_stage_soft_shoulder(muted * tint + toe);
  return vec4f(saturate(mix(lin0, graded, saturate(PrintControls[4]))), p.a);
}

fn stage_lut3d_cell(p: vec3u) -> vec3f {
  let bits = Lut3dGrade[dot(p, vec3u(1u, 33u, 1089u))];
  return vec3f(vec3u(bits, bits >> 10u, bits >> 20u) & vec3u(1023u)) / 1023.0;
}

// Table-backed 33^3 RGB10 trilinear LUT3D stage (reads read-only Lut3dGrade storage buffer).
fn stage_lut3d_table(p: vec4f) -> vec4f {
  let lin = max(p.rgb, vec3f(0.0));
  let s = select(12.92 * lin, 1.055 * pow(max(lin, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055, lin > vec3f(0.0031308));
  let q = clamp(s, vec3f(0.0), vec3f(1.0)) * 32.0;
  let i = min(vec3u(q), vec3u(31u));
  let d = q - vec3f(i);
  let a = mix(stage_lut3d_cell(i), stage_lut3d_cell(i + vec3u(1u, 0u, 0u)), d.x);
  let b = mix(stage_lut3d_cell(i + vec3u(0u, 1u, 0u)), stage_lut3d_cell(i + vec3u(1u, 1u, 0u)), d.x);
  let e = mix(stage_lut3d_cell(i + vec3u(0u, 0u, 1u)), stage_lut3d_cell(i + vec3u(1u, 0u, 1u)), d.x);
  let f = mix(stage_lut3d_cell(i + vec3u(0u, 1u, 1u)), stage_lut3d_cell(i + vec3u(1u, 1u, 1u)), d.x);
  let out_s = mix(s, mix(mix(a, b, d.y), mix(e, f, d.y), d.z), clamp(PrintControls[4], 0.0, 1.0));
  let out_lin = select(out_s / 12.92, pow(max((out_s + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4)), out_s > vec3f(0.04045));
  return vec4f(max(out_lin, vec3f(0.0)), p.a);
}

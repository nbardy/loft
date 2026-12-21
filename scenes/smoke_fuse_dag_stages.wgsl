// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 `fuse { ... |> ... }` stage library (zero template holes).
// Combines real DI cinema math distilled from stdlib/post/{grade_aov,lut,optics}.wgsl
// with a genuine 5x5 neighborhood halation barrier kernel.

struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

override EXPOSURE_EV: f32 = 0.25;
override HALO_GAIN: f32 = 0.35;

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var Src: texture_2d<f32>;
@group(3) @binding(2) var Dst: texture_storage_2d<rgba16float, write>;

const OKLAB_FROM_SRGB = mat3x3f(
  vec3f(0.4122214708, 0.2119034982, 0.0883024619),
  vec3f(0.5363325363, 0.6806995451, 0.2817188376),
  vec3f(0.0514459929, 0.1073969566, 0.6299787005),
);

const OKLAB_FROM_LMS = mat3x3f(
  vec3f(0.2104542553, 1.9779984951, 0.0259040371),
  vec3f(0.7936177850, -2.4285922050, 0.7827717662),
  vec3f(-0.0040720468, 0.4505937099, -0.8086757660),
);

const LMS_FROM_OKLAB = mat3x3f(
  vec3f(1.0, 1.0, 1.0),
  vec3f(0.3963377774, -0.1055613458, -0.0894841775),
  vec3f(0.2158037573, -0.0638541728, -1.2914855480),
);

const SRGB_FROM_OKLAB_LMS = mat3x3f(
  vec3f(4.0767416621, -1.2684380046, -0.0041960863),
  vec3f(-3.3077115913, 2.6097574011, -0.7034186147),
  vec3f(0.2309699292, -0.3413193965, 1.7076147010),
);

fn dag_luma(c: vec3f) -> f32 {
  return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

fn dag_cbrt_signed(v: vec3f) -> vec3f {
  let a = abs(v);
  let p = pow(max(a, vec3f(1e-6)), vec3f(1.0 / 3.0));
  return select(vec3f(0.0), sign(v) * p, a > vec3f(1e-6));
}

fn dag_srgb_encode(lin: vec3f) -> vec3f {
  let c = max(lin, vec3f(0.0));
  let hi = 1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055;
  return select(12.92 * c, hi, c > vec3f(0.0031308));
}

fn dag_knee(c: vec3f, thresh: f32, clamp_peak: f32) -> vec3f {
  let rgb = max(c, vec3f(0.0));
  let peak = max(rgb.r, max(rgb.g, rgb.b));
  let energy = max(dag_luma(rgb), peak * 0.5);
  let knee = max(thresh * 0.5, 1e-4);
  let soft = clamp(energy - thresh + knee, 0.0, 2.0 * knee);
  let excess = max(energy - thresh, (soft * soft) / (4.0 * knee));
  let contrib = excess / max(energy, 1e-6);
  return min(rgb * contrib, vec3f(max(clamp_peak, 0.0)));
}

// Entry 1: synthetic linear HDR cinema test plate with a bright radial hotspot (> 4.0).
@compute @workgroup_size(8, 8)
fn gen_beauty(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let horizon = smoothstep(0.45, 0.62, uv.y);
  let sky = mix(vec3f(0.10, 0.22, 0.44), vec3f(0.46, 0.36, 0.30), smoothstep(0.0, 0.58, uv.y));
  let ground = mix(vec3f(0.09, 0.07, 0.06), vec3f(0.025, 0.03, 0.04), smoothstep(0.52, 1.0, uv.y));
  let d = uv - vec2f(0.38, 0.35);
  let r2 = dot(d, d);
  let sun_core = vec3f(8.5, 6.2, 3.8) * exp(-r2 / 0.0018);
  let sun_glow = vec3f(1.6, 1.05, 0.55) * exp(-r2 / 0.028);
  let hdr = max(mix(sky, ground, horizon) + sun_core + sun_glow, vec3f(0.0));
  textureStore(BeautyOut, vec2i(gid.xy), vec4f(hdr, 1.0));
}

// Pointwise Stage 1: pure by-value linear exposure scaling.
fn exposure_stage(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * exp2(EXPOSURE_EV), p.a);
}

// Pointwise Stage 2: pure by-value Stage-A pivot contrast + cool steel shadow tint.
fn grade_stage(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let y = max(dag_luma(rgb), 0.0);
  let pivot = 0.34;
  let dark = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
  let rel = max(y, 1e-4) / pivot;
  let target_y = pivot * pow(rel, 1.14);
  let scale = clamp(target_y / max(y, 1e-4), 0.42, 1.35);
  let contrasted = rgb * mix(1.0, scale, dark * 0.85 + 0.15);
  let sh_w = 1.0 - smoothstep(0.02, 0.28, y);
  let graded = contrasted * mix(vec3f(1.0), vec3f(0.86, 0.95, 1.14), clamp(sh_w * 0.28, 0.0, 1.0));
  return vec4f(max(graded, vec3f(0.0)), p.a);
}

// Opaque Neighborhood Barrier: 5x5 radial exponential PSF Vision3 halation blur.
@compute @workgroup_size(8, 8)
fn halation_stage(@builtin(global_invocation_id) gid: vec3u) {
  let dst_dims = textureDimensions(Dst);
  if gid.x >= dst_dims.x || gid.y >= dst_dims.y {
    return;
  }
  let src_dims = vec2i(textureDimensions(Src));
  let max_px = max(src_dims - vec2i(1), vec2i(0));
  let px = vec2i(gid.xy);
  var accum = vec3f(0.0);
  var w_sum = 0.0;
  for (var dy: i32 = -2; dy <= 2; dy = dy + 1) {
    for (var dx: i32 = -2; dx <= 2; dx = dx + 1) {
      let off = vec2f(f32(dx), f32(dy));
      let w = exp(-length(off) / 1.8);
      let sample_px = clamp(px + vec2i(dx, dy), vec2i(0), max_px);
      let raw = textureLoad(Src, sample_px, 0).rgb;
      accum = accum + dag_knee(raw, 1.0, 12.0) * w;
      w_sum = w_sum + w;
    }
  }
  let bloom = accum / max(w_sum, 1e-6);
  let halo = bloom * vec3f(1.0, 0.26, 0.04) * max(HALO_GAIN, 0.0);
  textureStore(Dst, px, vec4f(halo, 1.0));
}

// Pointwise Stage 3: pure by-value OKLab-inspired warmth + film print shoulder.
fn lut_stage(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let lab = OKLAB_FROM_LMS * dag_cbrt_signed(OKLAB_FROM_SRGB * c);
  let l_shaped = lab.x / (1.0 + 0.08 * max(lab.x, 0.0));
  let warm = vec3f(l_shaped, lab.y * 1.06 + 0.008, lab.z * 1.04 + 0.014);
  let lms_ = LMS_FROM_OKLAB * warm;
  let film = max(SRGB_FROM_OKLAB_LMS * (lms_ * lms_ * lms_), vec3f(0.0));
  return vec4f(mix(c, film, 0.55), p.a);
}

// Pointwise Stage 4: branchless OpenDRT Michaelis-Menten + lens vignette + exact sRGB encode.
fn optics_stage(p: vec4f, ctx: PixelCtx) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let m = max(rgb.r, max(rgb.g, rgb.b));
  let contrast = 1.18;
  let s_scale = 0.18 * (pow(0.18, -1.0 / contrast) - 1.0);
  let ts_in = (m * m) / max(m + 0.003, 1e-6);
  let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), contrast);
  let chroma = rgb / max(m, 1e-6);
  let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
  let desat = mix(chroma, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
  let luma_c = dag_luma(desat);
  let shadow_guard = smoothstep(0.0, 0.04, ts);
  let toned = clamp(mix(vec3f(luma_c), desat, mix(0.82, 1.0, shadow_guard)) * ts, vec3f(0.0), vec3f(1.0));
  let d = (ctx.uv - vec2f(0.5)) * vec2f(1.1, 1.0);
  let vig = clamp(1.0 - 0.28 * dot(d, d), 0.65, 1.0);
  return vec4f(dag_srgb_encode(toned * vig), 1.0);
}

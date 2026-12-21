// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 camera sensor readout & display stages (zero template holes, branchless pointwise stages).
//@import "../post/optics.wgsl" as opt

struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

override FOCUS_M: f32 = 4.0;
override PUPIL_M: f32 = 0.02;
override FOV_RAD: f32 = 0.785398;
override EXPOSURE_EV: f32 = 0.0;
override TOE_GAMMA: f32 = 1.06;
override DRT_CONTRAST: f32 = 1.15;
override VIGNETTE_AMT: f32 = 0.08;

@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;

// Opaque Neighborhood Barrier: 5x5 finite-entrance-pupil CoC + dual-variance edge-preserving sensor resolve.
// Mirrors `stdlib/engines/sensor_resolve.wgsl` without `frame.size` dependency; preserves depth in `.w`.
@compute @workgroup_size(8, 8)
fn stage_coc_resolve(@builtin(global_invocation_id) gid: vec3u) {
  let dst_dims = textureDimensions(Dst);
  if gid.x >= dst_dims.x || gid.y >= dst_dims.y {
    return;
  }
  let src_dims = vec2i(textureDimensions(Src));
  let max_px = max(src_dims - vec2i(1), vec2i(0));
  let px = vec2i(gid.xy);
  let c = textureLoad(Src, clamp(px, vec2i(0), max_px), 0);
  let focus = max(FOCUS_M, 0.1);
  let pupil = max(PUPIL_M, 0.0);
  let half_fov = 0.5 * clamp(FOV_RAD, 0.05, 3.0);
  let scale = 0.5 * f32(src_dims.y) / max(tan(half_fov), 1e-4);
  let coc = min(3.0, pupil * scale * abs(1.0 / focus - 1.0 / max(0.1, c.w)));
  // Preserve in-focus detail on textured surfaces. At strong silhouettes
  // keep the broader pixel filter to integrate partially covered edges.
  let variance = vec2f(0.06, 0.30) + vec2f(0.16, 0.17) * coc * coc;
  let a = exp(vec2f(-0.5) / variance);
  let b = a * a * a * a;
  var weights = array<vec2f, 5>(b, a, vec2f(1.0), a, b);
  var fine = vec3f(0.0);
  var broad = vec3f(0.0);
  var low = 1e10;
  var high = 0.0;
  for (var y: i32 = 0; y < 5; y = y + 1) {
    let wy = weights[y];
    for (var x: i32 = 0; x < 5; x = x + 1) {
      let q = vec2i(x - 2, y - 2);
      let tap = max(textureLoad(Src, clamp(px + q, vec2i(0), max_px), 0).rgb, vec3f(0.0));
      let w = weights[x] * wy;
      fine = fine + tap * w.x;
      broad = broad + tap * w.y;
      if abs(q.x) <= 1 && abs(q.y) <= 1 {
        let luma = opt::optics_luma(tap);
        low = min(low, luma);
        high = max(high, luma);
      }
    }
  }
  let total = vec2f(1.0) + 2.0 * (a + b);
  let norm = total * total;
  let contrast = (high - low) / (0.02 + high + low);
  let resolved = mix(fine / norm.x, broad / norm.y, smoothstep(0.32, 0.70, contrast));
  textureStore(Dst, px, vec4f(resolved, c.w));
}

// Pointwise Stage 1: linear scene-referred EV exposure trim.
fn stage_sensor_exposure(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * exp2(EXPOSURE_EV), p.a);
}

// Pointwise Stage 2: branchless photochemical shadow toe compression anchored at 0.18 mid-gray.
fn stage_sensor_toe(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let y = max(opt::optics_luma(rgb), 0.0);
  let gamma = select(1.0, max(TOE_GAMMA, 0.1), TOE_GAMMA > 0.0);
  let rel = max(y, 1e-4) / 0.18;
  let toe_y = 0.18 * pow(rel, gamma);
  let w = 1.0 - smoothstep(0.04, 0.36, y);
  let scale = clamp(toe_y / max(y, 1e-4), 0.35, 1.35);
  return vec4f(max(rgb * mix(1.0, scale, w), vec3f(0.0)), p.a);
}

// Pointwise Stage 3: branchless OpenDRT v1.1 Michaelis-Menten (exact match to optics_opendrt at 100 nits).
fn stage_sensor_opendrt(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let m = max(rgb.r, max(rgb.g, rgb.b));
  let k = clamp(DRT_CONTRAST, 0.5, 2.5);
  let s_scale = 0.18 * (pow(0.18, -1.0 / k) - 1.0);
  let ts_in = (m * m) / max(m + 0.003, 1e-6);
  let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), k);
  let chroma = rgb / max(m, 1e-6);
  let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
  let desat = mix(chroma, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
  let luma_c = opt::optics_luma(desat);
  let shadow_guard = smoothstep(0.0, 0.04, ts);
  let final_c = mix(vec3f(luma_c), desat, mix(0.82, 1.0, shadow_guard));
  let toned = select(vec3f(0.0), clamp(final_c * ts, vec3f(0.0), vec3f(1.0)), m > 0.0);
  return vec4f(toned, p.a);
}

// Pointwise Stage 4: optical vignette + post-DRT sRGB TPDF dither + IEC sRGB decode for linear Swapchain.
fn stage_sensor_present(p: vec4f, ctx: PixelCtx) -> vec4f {
  let ndc = ctx.uv * 2.0 - vec2f(1.0);
  let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
  let lin = max(p.rgb, vec3f(0.0)) * (1.0 - clamp(VIGNETTE_AMT, 0.0, 1.0) * edge);
  let srgb = clamp(
    opt::optics_srgb_encode(lin) + vec3f(opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), 29u)),
    vec3f(0.0),
    vec3f(1.0),
  );
  return vec4f(opt::optics_srgb_decode(srgb), 1.0);
}

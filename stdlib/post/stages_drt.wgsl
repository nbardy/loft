// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 branchless DRT (OpenDRT v1.1 / AgX Punchy / ACES) & Swapchain finish stages.
//@import "optics.wgsl" as opt

// 3=drt_contrast, 5=vignette_amt, 6=agx_punch
@group(1) @binding(5) var<storage, read> PrintControls: array<f32>;
struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

const DRT_PEAK_NITS: f32 = 100.0;
const DITHER_SEED: u32 = 17u;

// Branchless OpenDRT v1.1 Michaelis-Menten (exact match to optics_opendrt for m > 0, 0 branches).
fn stage_opendrt(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let m = max(rgb.r, max(rgb.g, rgb.b));
  let hdr_ratio = max(DRT_PEAK_NITS * 0.01, 1.0);
  let k = clamp(PrintControls[3], 0.5, 2.5);
  let grey_disp = clamp(0.18 * pow(hdr_ratio, 0.13) / hdr_ratio, 0.005, 0.5);
  let s_scale = 0.18 * (pow(grey_disp, -1.0 / k) - 1.0);
  let ts_in = (m * m) / (m + 0.003);
  let ts = pow(max(ts_in / (ts_in + s_scale), 1e-6), k);
  let chroma = rgb / max(m, 1e-6);
  let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
  let desat = mix(chroma, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
  let luma_c = opt::optics_luma(desat);
  let shadow_guard = smoothstep(0.0, 0.04, ts);
  let final_c = mix(vec3f(luma_c), desat, mix(0.82, 1.0, shadow_guard));
  let toned = select(vec3f(0.0), saturate(final_c * ts), m > 0.0);
  return vec4f(toned, p.a);
}

// Branchless scene-linear AgX Punchy (returns display-linear [0, 1], 0 branches).
fn stage_agx_punchy(p: vec4f) -> vec4f {
  return vec4f(opt::optics_agx_punchy(p.rgb, PrintControls[6]), p.a);
}

// Branchless ACES Narkowicz (returns display-linear [0, 1], 0 branches).
fn stage_aces_narkowicz(p: vec4f) -> vec4f {
  let v = max(p.rgb, vec3f(0.0));
  let out_c = clamp((v * (2.51 * v + 0.03)) / max(v * (2.43 * v + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
  return vec4f(out_c, p.a);
}

// Final Swapchain presentation finish: optical vignette + post-DRT sRGB TPDF dither
// + IEC sRGB decode back to linear light for Loft's sRGB Swapchain attachment.
fn stage_finish_swapchain(p: vec4f, ctx: PixelCtx) -> vec4f {
  let ndc = ctx.uv * 2.0 - vec2f(1.0);
  let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
  let lin = max(p.rgb, vec3f(0.0)) * (1.0 - saturate(PrintControls[5]) * edge);
  let srgb = saturate(opt::optics_srgb_encode(lin) + vec3f(opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), DITHER_SEED)));
  return vec4f(opt::optics_srgb_decode(srgb), 1.0);
}

// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 forward-film MSAA4 resolve + optical glare + filmic develop stages (zero template holes).
//@import "../post/optics.wgsl" as opt

// 0=exposure_ev, 1=glare_gain, 2=drt_contrast, 3=vignette_amt
@group(1) @binding(5) var<storage, read> FilmControls: array<f32>;
struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

const GLARE_THRESH: f32 = 0.85;

@group(1) @binding(0) var PlateA: texture_multisampled_2d<f32>;
@group(1) @binding(1) var PlateB: texture_multisampled_2d<f32>;

@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;

@vertex
fn vs_quad(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i & 2u) * 2.0 - 1.0, 0.0, 1.0);
}

fn mean4(plate: texture_multisampled_2d<f32>, p: vec2i) -> vec3f {
  let a = textureLoad(plate, p, 0) + textureLoad(plate, p, 1);
  let b = textureLoad(plate, p, 2) + textureLoad(plate, p, 3);
  return 0.25 * (a + b).rgb;
}

// NaN/Inf-safe dual-exposure MSAA4 linear resolve (exact match to `stdlib/post/forward_film.wgsl`).
@fragment
fn fs_resolve_msaa(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let p = vec2i(pos.xy);
  let a = mean4(PlateA, p);
  let b = mean4(PlateB, p);
  let va = all((bitcast<vec3u>(a) & vec3u(0x7f800000u)) != vec3u(0x7f800000u));
  let vb = all((bitcast<vec3u>(b) & vec3u(0x7f800000u)) != vec3u(0x7f800000u));
  let sum = select(vec3f(0.0), a, va) + select(vec3f(0.0), b, vb);
  return vec4f(sum * select(1.0, 0.5, va && vb), 1.0);
}

// Pointwise Stage 1: linear EV exposure gain.
fn stage_exposure(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * exp2(FilmControls[0]), p.a);
}

// Opaque Neighborhood Barrier: 5x5 dual-lobe optical glare PSF using Jimenez knee breakthrough.
// Writes `.a = 0.0` so `(sharp + glare).a == sharp.a`.
@compute @workgroup_size(8, 8)
fn stage_glare_psf(@builtin(global_invocation_id) gid: vec3u) {
  let dst_dims = textureDimensions(Dst);
  if gid.x >= dst_dims.x || gid.y >= dst_dims.y {
    return;
  }
  let src_dims = vec2i(textureDimensions(Src));
  let max_px = max(src_dims - vec2i(1), vec2i(0));
  let px = vec2i(gid.xy);
  var accum_tight = vec3f(0.0);
  var accum_wide = vec3f(0.0);
  var w_tight_sum = 0.0;
  var w_wide_sum = 0.0;
  for (var dy: i32 = -2; dy <= 2; dy = dy + 1) {
    for (var dx: i32 = -2; dx <= 2; dx = dx + 1) {
      let r = length(vec2f(f32(dx), f32(dy)));
      let w_tight = exp(-r / 1.10);
      let w_wide = exp(-r / 2.35);
      let sample_px = clamp(px + vec2i(dx, dy), vec2i(0), max_px);
      let raw = textureLoad(Src, sample_px, 0).rgb;
      let energy = opt::optics_halation_energy(raw, GLARE_THRESH, 16.0);
      accum_tight = accum_tight + energy * w_tight;
      accum_wide = accum_wide + energy * w_wide;
      w_tight_sum = w_tight_sum + w_tight;
      w_wide_sum = w_wide_sum + w_wide;
    }
  }
  let tight_lobe = accum_tight / max(w_tight_sum, 1e-6);
  let wide_lobe = accum_wide / max(w_wide_sum, 1e-6);
  let combined = 0.45 * tight_lobe + 0.55 * wide_lobe;
  let glare = opt::optics_halation_tint(combined, FilmControls[1], 0.72, 0.52);
  textureStore(Dst, px, vec4f(glare, 0.0));
}

// Pointwise Stage 2: branchless OpenDRT v1.1 Michaelis-Menten (exact match to optics_opendrt at 100 nits).
fn stage_filmic_drt(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let m = max(rgb.r, max(rgb.g, rgb.b));
  let k = clamp(FilmControls[2], 0.5, 2.5);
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

// Pointwise Stage 3: optical vignette + post-DRT sRGB TPDF dither + IEC sRGB decode for linear Swapchain.
fn stage_display_dither(p: vec4f, ctx: PixelCtx) -> vec4f {
  let ndc = ctx.uv * 2.0 - vec2f(1.0);
  let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
  let lin = max(p.rgb, vec3f(0.0)) * (1.0 - clamp(FilmControls[3], 0.0, 1.0) * edge);
  let srgb = clamp(
    opt::optics_srgb_encode(lin) + vec3f(opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), 37u)),
    vec3f(0.0),
    vec3f(1.0),
  );
  return vec4f(opt::optics_srgb_decode(srgb), 1.0);
}

// SPDX-License-Identifier: Apache-2.0
// Standalone Serenity Cinema Wave 3 `fuse { ... |> ... }` stage library (zero template holes).
// Implements the Nocturnal Raking Hybrid x Golden Terminator DI pipeline:
//   - Self-contained orbital linear HDR test plate generator (`gen_serenity_plate`)
//   - Branchless linear exposure & Stage-A hull/background contrast (`stage_exposure`, `stage_ship_stage_a`)
//   - 5x5 radial exponential PSF Vision3 35mm optical halation barrier (`stage_vision3_halation`)
//   - Branchless OpenDRT v1.1 + Nocturnal Raking x Golden Terminator print curve + Swapchain finish
//   - Optional sRGB -> linear decode stage (`stage_srgb_to_linear`) for `fitted_scene_fused.loft`
//@import "../../../stdlib/post/optics.wgsl" as opt

struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

const EXPOSURE_EV: f32 = 0.15;
const SHIP_GAMMA: f32 = 1.18;
const SHADOW_COOL: f32 = 0.42;
const HALO_GAIN: f32 = 0.28;
const HALO_THRESH: f32 = 0.85;
const DRT_CONTRAST: f32 = 1.16;
const LOOK_MIX: f32 = 0.72;
const VIGNETTE_AMT: f32 = 0.10;
const GRAIN_SEED: u32 = 2026u;

@group(3) @binding(0) var PlateOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var Src: texture_2d<f32>;
@group(3) @binding(2) var Dst: texture_storage_2d<rgba16float, write>;

// Deterministic scalar hash in [0, 1) for orbital starfield & ISS-night city clusters.
fn ser_hash1(p: vec2u, seed: u32) -> f32 {
  var n = p.x * 1664525u + p.y * 22695477u + seed * 374761393u;
  n ^= n >> 16u;
  n *= 0x7feb352du;
  n ^= n >> 15u;
  n *= 0x846ca68bu;
  n ^= n >> 16u;
  return f32(n >> 8u) * (1.0 / 16777216.0);
}

// Signed distance to a 2D line segment (used for sculpted hull silhouette & ribs).
fn ser_sd_segment(p: vec2f, a: vec2f, b: vec2f) -> f32 {
  let pa = p - a;
  let ba = b - a;
  let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  return length(pa - ba * h);
}

// Smooth polynomial union for organic hull/nacelle silhouette blending.
fn ser_smin(a: f32, b: f32, k: f32) -> f32 {
  let h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}

// Evaluates the sculpted Firefly-class hull SDF in aspect-corrected centered space.
fn ser_ship_sdf(q: vec2f) -> f32 {
  // Slight banking pitch across center-right so the nose catches the golden terminator.
  let c = q - vec2f(0.14, 0.05);
  let p = vec2f(c.x * 0.96 - c.y * 0.28, c.x * 0.28 + c.y * 0.96);
  // Central mid-fuselage belly & dorsal spine.
  let body = length((p - vec2f(0.02, 0.0)) * vec2f(1.0, 2.35)) - 0.145;
  // Tapered forward neck and rounded cockpit/head bay facing upper-left terminator.
  let neck = ser_sd_segment(p, vec2f(-0.08, -0.005), vec2f(-0.27, -0.025)) - 0.036;
  let head = length((p - vec2f(-0.31, -0.022)) * vec2f(1.0, 1.65)) - 0.068;
  // Flared stern tail housing the glowing molten-amber Firefly drive bulb.
  let stern = length((p - vec2f(0.19, 0.005)) * vec2f(1.0, 1.80)) - 0.092;
  // Port & starboard curved thruster nacelles mounted outboard of the fuselage.
  let pod_top = ser_sd_segment(p, vec2f(0.06, -0.105), vec2f(0.17, -0.128)) - 0.032;
  let pod_bot = ser_sd_segment(p, vec2f(0.06, 0.112), vec2f(0.16, 0.142)) - 0.030;
  let strut_top = ser_sd_segment(p, vec2f(0.02, -0.052), vec2f(0.09, -0.105)) - 0.015;
  let strut_bot = ser_sd_segment(p, vec2f(0.02, 0.055), vec2f(0.09, 0.112)) - 0.015;
  var d = ser_smin(body, neck, 0.035);
  d = ser_smin(d, head, 0.025);
  d = ser_smin(d, stern, 0.040);
  d = min(d, min(pod_top, pod_bot));
  d = ser_smin(d, min(strut_top, strut_bot), 0.015);
  return d;
}

// Entry 1: self-contained Nocturnal Raking Hybrid x Golden Terminator linear HDR test plate.
// Encodes foreground ship hull coverage in `.a` (1.0 on hull, 0.0 on planet/space).
@compute @workgroup_size(8, 8)
fn gen_serenity_plate(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(PlateOut);
  if gid.x >= dims.x || gid.y >= dims.y {
    return;
  }
  let fdims = max(vec2f(dims), vec2f(1.0));
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / fdims;
  let aspect = fdims.x / fdims.y;
  let q = (uv - vec2f(0.5)) * vec2f(aspect, 1.0);

  // 1. Deep orbital space backdrop + deterministic crisp starfield.
  let star_cell = vec2u(floor(uv * vec2f(320.0, 180.0)));
  let s_rand = ser_hash1(star_cell, 91u);
  let s_frac = fract(uv * vec2f(320.0, 180.0)) - vec2f(0.5);
  let s_mask = select(0.0, 1.0, s_rand > 0.992);
  let s_temp = ser_hash1(star_cell, 277u);
  let s_col = mix(vec3f(0.72, 0.84, 1.0), vec3f(1.0, 0.88, 0.72), s_temp);
  let star = s_col * s_mask * exp(-dot(s_frac, s_frac) * 32.0) * (0.65 + 1.45 * ser_hash1(star_cell, 513u));
  var bg = vec3f(0.004, 0.007, 0.018) + star;

  // 2. Curved planet horizon limb (lower-left) with O(1S) emerald airglow & golden terminator flare.
  let planet_center = vec2f(-0.52, 1.34);
  let planet_r = 1.24;
  let pd_vec = q - planet_center;
  let pd = length(pd_vec);
  let p_dir = pd_vec / max(pd, 1e-5);
  let alt = pd - planet_r;
  let planet_mask = 1.0 - smoothstep(-0.003, 0.003, alt);

  // Deep nocturnal ocean hemisphere + subtle cloud veil catching twilight scatter.
  let lat_band = sin(p_dir.x * 16.0 + p_dir.y * 9.0) * cos(p_dir.x * 7.0 - p_dir.y * 12.0);
  let cloud_veil = smoothstep(0.15, 0.82, 0.5 + 0.5 * lat_band);
  let sun_term = smoothstep(-0.20, 0.42, -p_dir.x - p_dir.y * 0.25);
  let ocean = mix(vec3f(0.006, 0.018, 0.048), vec3f(0.04, 0.09, 0.19), sun_term);
  let clouds = mix(vec3f(0.012, 0.024, 0.052), vec3f(0.95, 0.52, 0.22), sun_term * sun_term) * cloud_veil * 0.55;

  // Warm ISS-night city light clusters on the dark shadow hemisphere.
  let city_cell = vec2u(floor(p_dir * 42.0 + vec2f(64.0)));
  let city_f = fract(p_dir * 42.0 + vec2f(64.0)) - vec2f(0.5);
  let c_seed = ser_hash1(city_cell, 709u);
  let c_region = smoothstep(0.25, 0.75, sin(p_dir.x * 8.5 + 1.2) * cos(p_dir.y * 11.0 - 0.6) + 0.55);
  let c_dot = select(0.0, 1.0, c_seed > 0.78) * exp(-dot(city_f, city_f) * 26.0);
  let night_mask = 1.0 - smoothstep(0.02, 0.34, sun_term);
  let city_glow = vec3f(1.85, 0.92, 0.28) * c_dot * c_region * night_mask * (1.0 - smoothstep(-0.18, -0.005, alt) * 0.25);

  let planet_rgb = ocean + clouds + city_glow;

  // Rayleigh sapphire atmosphere & thin O(1S) emerald airglow band above the curved horizon.
  let rayleigh = vec3f(0.14, 0.42, 1.15) * exp(-max(alt, 0.0) / 0.055) * (0.18 + 0.82 * smoothstep(-0.35, 0.45, -p_dir.x));
  let ag_u = (alt - 0.028) / 0.0085;
  let airglow_band = exp(-(ag_u * ag_u));
  let airglow = vec3f(0.08, 0.88, 0.46) * airglow_band * (0.45 + 0.55 * night_mask) * 0.34;

  // Intense golden-amber terminator sunrise flare (> 5.0 linear) hugging the upper-left limb.
  let t_vec = q - vec2f(-0.46, 0.10);
  let t_r2 = dot(t_vec * vec2f(1.0, 2.4), t_vec * vec2f(1.0, 2.4));
  let terminator_core = vec3f(6.8, 3.6, 1.05) * exp(-t_r2 / 0.0042) * smoothstep(-0.015, 0.018, alt);
  let terminator_halo = vec3f(1.75, 0.82, 0.24) * exp(-dot(t_vec, t_vec) / 0.085);
  let lb_u = alt / 0.024;
  let limb_arc = exp(-(lb_u * lb_u)) * smoothstep(-0.12, 0.55, -p_dir.x);
  let limb_gold = vec3f(3.4, 1.55, 0.42) * limb_arc * (0.45 + 0.55 * exp(-t_r2 / 0.06));

  bg = mix(bg + rayleigh + airglow, planet_rgb, planet_mask) + terminator_core + terminator_halo + limb_gold;

  // 3. Sculpted dark-hull Firefly-class silhouette with raking rim bevels & molten drive bulb.
  let d = ser_ship_sdf(q);
  let eps = 0.0025;
  let grad = vec2f(
    ser_ship_sdf(q + vec2f(eps, 0.0)) - ser_ship_sdf(q - vec2f(eps, 0.0)),
    ser_ship_sdf(q + vec2f(0.0, eps)) - ser_ship_sdf(q - vec2f(0.0, eps))
  );
  let g_len = max(length(grad), 1e-6);
  let n2 = grad / g_len;
  let hull_z = sqrt(max(1.0 - clamp((d + 0.11) / 0.11, 0.0, 1.0) * clamp((d + 0.11) / 0.11, 0.0, 1.0), 0.08));
  let n = normalize(vec3f(n2.x * 0.88, -n2.y * 0.88, hull_z));
  let view_dir = vec3f(0.0, 0.0, 1.0);
  let key_dir = normalize(vec3f(-0.84, -0.34, 0.42));
  let fill_dir = normalize(vec3f(0.42, 0.72, 0.55));
  let half_k = normalize(key_dir + view_dir);

  // Subtle metallic hull panel ribs along the rotated ship axis.
  let rc = q - vec2f(0.14, 0.05);
  let rp = vec2f(rc.x * 0.96 - rc.y * 0.28, rc.x * 0.28 + rc.y * 0.96);
  let rib = 0.88 + 0.12 * sin(rp.x * 95.0) * smoothstep(-0.08, 0.02, sin(rp.y * 42.0));
  let albedo = vec3f(0.055, 0.068, 0.095) * rib;

  let ndl = max(dot(n, key_dir), 0.0);
  let ndl_fill = max(dot(n, fill_dir), 0.0);
  let ndh = max(dot(n, half_k), 1e-6);
  let ndv = clamp(dot(n, view_dir), 0.0, 1.0);
  let f1 = 1.0 - ndv;
  let f2 = f1 * f1;
  let fresnel = f2 * f2;
  let rim_bevel = smoothstep(-0.026, -0.001, d) * smoothstep(-0.25, 0.85, dot(n2, vec2f(-0.84, 0.34)));

  // Warm golden terminator raking key + cool indigo earthshine fill + sharp bevel specular (> 6.5 linear).
  let key_light = vec3f(3.8, 2.05, 0.78) * (ndl * 0.55 + pow(ndh, 28.0) * 1.65);
  let spec_rim = vec3f(7.4, 4.6, 1.9) * (rim_bevel * (0.45 + 0.75 * fresnel) + pow(ndh, 64.0) * 0.85);
  let earth_fill = vec3f(0.16, 0.34, 0.72) * (ndl_fill * 0.28 + fresnel * 0.12);
  let cockpit_d = length((rp - vec2f(-0.345, -0.026)) * vec2f(1.8, 3.0));
  let cockpit_glow = vec3f(1.4, 0.78, 0.28) * exp(-cockpit_d * cockpit_d / 0.00055);
  let ship_rgb = albedo * (key_light + earth_fill + vec3f(0.04, 0.05, 0.09)) + spec_rim + cockpit_glow;

  // Blazing molten-amber Firefly drive bulb at the stern (vec3f(11.0, 5.2, 1.4) core).
  let bulb_d = rp - vec2f(0.285, 0.008);
  let bulb_r2 = dot(bulb_d * vec2f(1.25, 0.88), bulb_d * vec2f(1.25, 0.88));
  let bulb_core = vec3f(11.0, 5.2, 1.4) * exp(-bulb_r2 / 0.0014);
  let bulb_plume = vec3f(2.6, 0.95, 0.22) * exp(-dot(bulb_d * vec2f(0.45, 1.8), bulb_d * vec2f(0.45, 1.8)) / 0.009) * smoothstep(-0.02, 0.06, bulb_d.x);
  // Subtle stern spill lighting on the aft hull curves.
  let aft_spill = vec3f(2.4, 0.95, 0.24) * exp(-dot(rp - vec2f(0.24, 0.008), rp - vec2f(0.24, 0.008)) / 0.018);

  let aa = max(1.5 / fdims.y, 0.0015);
  let ship_mask = 1.0 - smoothstep(-aa, aa, d);
  let hdr = max(mix(bg, ship_rgb + aft_spill, ship_mask) + bulb_core + bulb_plume, vec3f(0.0));
  textureStore(PlateOut, vec2i(gid.xy), vec4f(hdr, ship_mask));
}

// Optional Pointwise Stage: sRGB -> linear decode for `fitted_scene_fused.loft` (`Developed` input).
fn stage_srgb_to_linear(p: vec4f) -> vec4f {
  return vec4f(opt::optics_srgb_decode(p.rgb), p.a);
}

// Pointwise Stage 1: branchless linear scene-referred EV exposure scaling preserving hull mask `.a`.
fn stage_exposure(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * exp2(EXPOSURE_EV), p.a);
}

// Pointwise Stage 2: branchless Stage-A foreground/background contrast split using `.a` hull mask.
// Deepens hull shadow density with cool steel tint while preserving luminous terminator/emitters.
fn stage_ship_stage_a(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let y = max(opt::optics_luma(rgb), 0.0);
  let hull = clamp(p.a, 0.0, 1.0);
  let pivot = 0.34;
  let gamma = select(1.0, SHIP_GAMMA, SHIP_GAMMA > 0.0);
  let dark = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
  let target_y = pivot * pow(max(y, 1e-4) / pivot, gamma);
  let scale = clamp(target_y / max(y, 1e-4), 0.38, 1.32);
  // Protect bright speculars/drive emitters and background terminator from compression.
  let emitter_guard = 1.0 - smoothstep(0.65, 2.2, y);
  let hull_w = hull * (0.20 + 0.80 * dark) * emitter_guard;
  let contrasted = rgb * mix(1.0, scale, hull_w * 0.90 + 0.10 * dark * emitter_guard);
  let sh_w = (1.0 - smoothstep(0.02, 0.28, y)) * (0.35 + 0.65 * hull);
  let cool = clamp(max(SHADOW_COOL, 0.0) * sh_w, 0.0, 1.0);
  let graded = contrasted * mix(vec3f(1.0), vec3f(0.84, 0.94, 1.18), cool);
  return vec4f(max(graded, vec3f(0.0)), p.a);
}

// Opaque Neighborhood Barrier: 5x5 radial exponential PSF Vision3 35mm optical halation.
// Keeps `.a = 0.0` so `(base + halo).a == base.a`.
@compute @workgroup_size(8, 8)
fn stage_vision3_halation(@builtin(global_invocation_id) gid: vec3u) {
  ser_halation(gid, HALO_THRESH, HALO_GAIN);
}

@compute @workgroup_size(8, 8)
fn stage_fitted_halation(@builtin(global_invocation_id) gid: vec3u) {
  ser_halation(gid, 0.42, 0.24);
}

fn ser_halation(gid: vec3u, threshold: f32, gain: f32) {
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
      let w = exp(-length(off) / 1.85);
      let sample_px = clamp(px + vec2i(dx, dy), vec2i(0), max_px);
      let raw = textureLoad(Src, sample_px, 0).rgb;
      accum = accum + opt::optics_halation_energy(raw, threshold, 16.0) * w;
      w_sum = w_sum + w;
    }
  }
  let energy = accum / max(w_sum, 1e-6);
  let halo = opt::optics_halation_tint(energy, gain, 0.24, 0.03);
  textureStore(Dst, px, vec4f(halo, 0.0));
}

// Pointwise Stage 3: branchless OpenDRT v1.1 Michaelis-Menten (exact match to optics_opendrt at 100 nits).
fn stage_serenity_opendrt(p: vec4f) -> vec4f {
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
  let final_c = mix(vec3f(luma_c), desat, mix(0.82, 1.0, smoothstep(0.0, 0.04, ts)));
  let toned = select(vec3f(0.0), clamp(final_c * ts, vec3f(0.0), vec3f(1.0)), m > 0.0);
  return vec4f(toned, p.a);
}

// Pointwise Stage 4: branchless Nocturnal Raking x Golden Terminator print emulsion in display-linear light.
// Deep velvet royal-indigo shadow floor, cool steel hull mid-shadows, rose-gold/amber highlights,
// and smooth photographic soft shoulder at 0.78, mixed by LOOK_MIX.
fn stage_nocturnal_terminator_look(p: vec4f) -> vec4f {
  let lin = max(p.rgb, vec3f(0.0));
  let y = opt::optics_luma(lin);
  let shadow_w = 1.0 - smoothstep(0.003, 0.22, y);
  let hi_w = smoothstep(0.20, 0.85, y);
  let mid_w = smoothstep(0.012, 0.12, y) * (1.0 - hi_w);
  let opp = (lin.r - lin.b) / max(y + 0.025, 0.025);
  let warm_m = clamp(opp, 0.0, 1.0);
  let cool_m = clamp(-opp, 0.0, 1.0);
  let toe = vec3f(0.0016, 0.0024, 0.0088) * exp(y * -16.5);
  let sh_t = mix(vec3f(1.0), vec3f(0.71, 0.86, 1.35), clamp(shadow_w * 0.88 + cool_m * 0.22 * mid_w, 0.0, 1.0));
  let mid_t = mix(vec3f(1.0), vec3f(1.18, 1.01, 0.79), mid_w * (0.56 + 0.34 * warm_m));
  let hi_t = mix(vec3f(1.0), vec3f(1.23, 1.03, 0.75), hi_w * 0.90);
  let graded = lin * sh_t * mid_t * hi_t + toe;
  let pk = max(graded.r, max(graded.g, graded.b));
  let over = max(pk - 0.78, 0.0);
  let comp = 0.78 + (0.22 * over) / (0.22 + over);
  let sh = graded * (select(pk, comp, pk > 0.78) / max(pk, 1e-5));
  let out_c = mix(lin, clamp(sh, vec3f(0.0), vec3f(1.0)), clamp(LOOK_MIX, 0.0, 1.0));
  return vec4f(out_c, p.a);
}

// Pointwise Stage 5: elliptical optical vignette + post-print sRGB TPDF dither +
// IEC sRGB decode back to linear display light for Loft's sRGB Swapchain attachment.
fn stage_serenity_finish(p: vec4f, ctx: PixelCtx) -> vec4f {
  let ndc = ctx.uv * 2.0 - vec2f(1.0);
  let vig_coord = ndc * vec2f(0.82, 1.0);
  let edge = smoothstep(0.18, 1.55, dot(vig_coord, vig_coord));
  let lin = max(p.rgb, vec3f(0.0)) * (1.0 - clamp(VIGNETTE_AMT, 0.0, 1.0) * edge);
  let dither = opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), GRAIN_SEED);
  let srgb = clamp(opt::optics_srgb_encode(lin) + vec3f(dither), vec3f(0.0), vec3f(1.0));
  return vec4f(opt::optics_srgb_decode(srgb), 1.0);
}

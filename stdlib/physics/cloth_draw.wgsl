// Multi-Garment GPU Physics Cloth Renderer (standard WGSL; Loft prepends `stdlib/core/prelude.wgsl`).
// Supports:
//   1. `vs_cloth_shadow` / `fs_cloth_shadow`: casts real 2048px shadows directly into `ShadowMap`!
//   2. `vs_cloth_scene`  / `fs_cloth_scene`:  composites directly into `ColorHdr` + `Vis64` + `DepthBuf`
//      with hardware Z-occlusion, 8-tap soft PCF shadows, slubbed medieval 2/2 twill wool weave,
//      Lagarde micro-shadowing, Charlie velvet sheen, backlit moonlight rim translucency,
//      optional Rembrandt lantern key + ash-marsh mist, AND full `beauty`/`normal`/`albedo` AOV support!
//   3. `vs_cloth` / `fs_cloth` + `vs_cloth_present` / `fs_cloth_present`: standalone cloth demo renderer.

struct ClothNode {
  pos: vec4<f32>,    // xyz = world position, w = inv_mass
  prev: vec4<f32>,   // xyz = prev world position, w = sim_time + 1.0
  normal: vec4<f32>, // xyz = smooth unit normal, w = mean-curvature fold-valley crevice AO
  uv_pin: vec4<f32>, // xy = fabric UV, z = garment_id (0=hood, 1=capelet, 2=cloak), w = thickness
}

struct ClothParams {
  dims: vec4<u32>,
  dt_substeps: vec4<f32>,
  wind_grav: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> ClothUniform: array<ClothParams>;
@group(1) @binding(1) var<storage, read> ClothNodes: array<ClothNode>;
@group(3) @binding(0) var ClothColor: texture_2d<f32>;
@group(3) @binding(1) var shadow_tex: texture_depth_2d;
@group(3) @binding(2) var shadow_smp: sampler_comparison;

const CLOTH_PI: f32 = 3.14159265359;
const CLOTH_TAU: f32 = 6.28318530718;
const GARMENT_STRIDE: u32 = 1536u;

fn c_unit_or(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fallback, v * inverseSqrt(max(l2, 1e-20)), l2 > 1e-12);
}

fn c_hash2(p: vec2<f32>) -> f32 {
  let q = fract(vec3<f32>(p.xyx) * 0.1031);
  let r = q + dot(q, q.yzx + 33.33);
  return fract((r.x + r.y) * r.z);
}

fn c_noise2(p: vec2<f32>) -> f32 {
  let cell = floor(p);
  let t = fract(p);
  let u = t * t * (3.0 - 2.0 * t);
  return mix(
    mix(c_hash2(cell), c_hash2(cell + vec2<f32>(1.0, 0.0)), u.x),
    mix(c_hash2(cell + vec2<f32>(0.0, 1.0)), c_hash2(cell + vec2<f32>(1.0, 1.0)), u.x),
    u.y,
  );
}

fn g_dims(g: u32) -> vec2<u32> {
  if g == 0u { return vec2<u32>(44u, 32u); }
  if g == 1u { return vec2<u32>(48u, 28u); }
  return vec2<u32>(48u, 32u);
}

fn g_verts(g: u32) -> u32 {
  let d = g_dims(g);
  return (d.x - 1u) * (d.y - 1u) * 6u;
}

struct ClothVertex {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) tangent: vec3<f32>,
  @location(3) uv: vec2<f32>,
  @location(4) fold_ao: f32,
  @location(5) @interpolate(flat) garment: u32,
}

fn degen_cloth_v() -> ClothVertex {
  return ClothVertex(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), vec2<f32>(0.0), 1.0, 0u);
}

fn fetch_cloth_vertex(vid: u32) -> ClothVertex {
  let v0 = g_verts(0u);
  let v1 = g_verts(1u);
  let v2 = g_verts(2u);
  var g = 0u;
  var local_vid = vid;
  if local_vid >= v0 {
    local_vid -= v0;
    g = 1u;
    if local_vid >= v1 {
      local_vid -= v1;
      g = 2u;
      if local_vid >= v2 {
        return degen_cloth_v();
      }
    }
  }
  let dims = g_dims(g);
  let nu = dims.x;
  let nv = dims.y;
  let base_off = g * GARMENT_STRIDE;
  if base_off + nu * nv > arrayLength(&ClothNodes) {
    return degen_cloth_v();
  }

  let quads_u = nu - 1u;
  let quad_id = local_vid / 6u;
  let corner = local_vid - quad_id * 6u;
  let qx = quad_id % quads_u;
  let qy = quad_id / quads_u;

  // Checkerboard alternating quad diagonal eliminates diagonal fold artifacts.
  var ox = 0u;
  var oy = 0u;
  let alt = ((qx + qy) & 1u) != 0u;
  if !alt {
    if corner == 1u || corner == 4u || corner == 5u { ox = 1u; }
    if corner == 2u || corner == 3u || corner == 5u { oy = 1u; }
  } else {
    if corner == 1u || corner == 2u || corner == 4u { ox = 1u; }
    if corner == 2u || corner == 4u || corner == 5u { oy = 1u; }
  }

  let ix = qx + ox;
  let iy = qy + oy;
  let idx = base_off + ix + iy * nu;
  let node = ClothNodes[idx];
  let p = node.pos.xyz;
  let n = c_unit_or(node.normal.xyz, vec3<f32>(0.0, 1.0, 0.0));
  let fold_ao = clamp(node.normal.w, 0.22, 1.0);

  let xl = select(ix - 1u, 0u, ix == 0u);
  let xr = min(ix + 1u, nu - 1u);
  let tang = c_unit_or(ClothNodes[base_off + xr + iy * nu].pos.xyz - ClothNodes[base_off + xl + iy * nu].pos.xyz, vec3<f32>(1.0, 0.0, 0.0));

  let clip = frame.view_proj * vec4<f32>(p, 1.0);
  return ClothVertex(clip, p, n, tang, node.uv_pin.xy, fold_ao, g);
}

// Tattered gothic scalloped hem cutout for capelet (garment == 1).
fn capelet_tatter_cut(u: f32) -> f32 {
  let uh = u + 0.04 * sin(u * 11.0 + 0.6);
  let tips = 0.095 * (exp(1.08 * sin(uh * 36.0 + 0.35)) - 1.30) * 0.54;
  let notches = 0.048 * (exp(0.96 * sin(uh * 67.0 - 1.05)) - 1.25) * 0.55;
  let fray = 0.016 * sin(uh * 113.0 + 0.8);
  return clamp(0.92 - tips - notches - fray, 0.68, 1.0);
}

// --- 1. Real Shadow-Map Caster Entry Points (writes directly into `ShadowMap`!) ---
@vertex
fn vs_cloth_shadow(@builtin(vertex_index) vid: u32) -> ClothVertex {
  return fetch_cloth_vertex(vid);
}

@fragment
fn fs_cloth_shadow(in: ClothVertex) {
  if frame.cold.x == LOFT_NONCE { discard; }
  if in.garment == 1u && in.uv.y > capelet_tatter_cut(in.uv.x) {
    discard;
  }
}

// --- Shared Medieval Slubbed 2/2 Twill Wool Micro-Bump + BSDF Helpers ---
fn cloth_twill_weave(uv: vec2<f32>, t_u: vec3<f32>, t_v: vec3<f32>, freq: f32, strength: f32) -> vec4<f32> {
  let slub_uv = uv * (freq * 0.14);
  let slub_u = (c_noise2(slub_uv + vec2<f32>(2.3, 7.1)) - 0.5) * 0.22;
  let slub_v = (c_noise2(slub_uv + vec2<f32>(11.7, 3.9)) - 0.5) * 0.22;
  let wu = uv.x * freq + slub_u;
  let wv = uv.y * freq + slub_v;

  let twill_phase = fract(wu + wv * 0.5);
  let twill_angle = CLOTH_TAU * twill_phase;
  let twill_over = 0.5 + 0.5 * sin(twill_angle);
  let warp_top = smoothstep(0.15, 0.85, twill_over);

  let phi_u = CLOTH_TAU * (wu * 2.0);
  let phi_v = CLOTH_TAU * (wv * 2.0);
  let warp_ridge = 0.5 + 0.5 * cos(phi_u);
  let weft_ridge = 0.5 + 0.5 * cos(phi_v);
  let h_weave = mix(weft_ridge * (0.35 + 0.65 * (1.0 - twill_over)), warp_ridge * (0.35 + 0.65 * twill_over), warp_top);

  let d_twill = cos(twill_angle);
  let contrast = warp_ridge - weft_ridge * 0.45;
  let du = -sin(phi_u) * warp_top + d_twill * 0.55 * contrast;
  let dv = -sin(phi_v) * (1.0 - warp_top) + d_twill * 0.275 * contrast;
  let raw_tilt = -(t_u * du + t_v * dv);
  let mag = length(raw_tilt);
  let tilt = raw_tilt * (clamp(mag * strength, 0.0, 0.65) / max(mag, 1e-6));
  return vec4<f32>(tilt, clamp(h_weave, 0.0, 1.0));
}

fn lagarde_ms(ao: f32, n_dot_l: f32) -> f32 {
  return clamp(abs(n_dot_l) + 2.0 * ao * ao - 1.0, 0.0, 1.0);
}

fn charlie_sheen(n: vec3<f32>, v: vec3<f32>, l: vec3<f32>, rough: f32) -> f32 {
  let nl = clamp(dot(n, l), 0.0, 1.0);
  let nv = clamp(dot(n, v), 0.0, 1.0);
  if nl <= 0.0 || nv <= 0.0 { return 0.0; }
  let h = c_unit_or(v + l, n);
  let nh = clamp(dot(n, h), 0.0, 1.0);
  let inv_r = 1.0 / clamp(rough, 0.05, 1.0);
  let sin2_h = max(1.0 - nh * nh, 0.0);
  let d = (2.0 + inv_r) * pow(sin2_h, 0.5 * inv_r) / CLOTH_TAU;
  let vis = 0.25 / max(nl + nv - nl * nv, 1e-4);
  return d * vis * nl;
}

fn cloth_pcf_shadow(p: vec3<f32>, n: vec3<f32>, px: vec2<f32>) -> f32 {
  if frame.cold.z == 0u { return 1.0; }
  let nl = clamp(dot(n, c_unit_or(frame.sun.xyz, vec3<f32>(0.0, 1.0, 0.0))), 0.0, 1.0);
  let bias = frame.sun.w * mix(0.65, 1.65, 1.0 - nl);
  let q = frame.light_vp * vec4<f32>(p + n * bias, 1.0);
  let uv = vec2<f32>(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5);
  if any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0)) || q.z > 1.0 || q.z < 0.0 { return 1.0; }
  let texel = 1.0 / f32(textureDimensions(shadow_tex).x);
  let radius = 2.4 * texel;
  let depth = q.z - 0.00018;
  let ign = fract(52.9829189 * fract(dot(px, vec2<f32>(0.06711056, 0.00583715))));
  let ang0 = ign * CLOTH_TAU;
  var s = 0.0;
  for (var i = 0u; i < 8u; i = i + 1u) {
    let r = sqrt((f32(i) + 0.5) * 0.125) * radius;
    let th = f32(i) * 2.39996323 + ang0;
    s += textureSampleCompareLevel(shadow_tex, shadow_smp, uv + vec2<f32>(cos(th), sin(th)) * r, depth);
  }
  return s * 0.125;
}

// --- 2. Full Scene Composite Entry Points (writes `ColorHdr` + `Vis64` + `DepthBuf`, supports AOVs!) ---
struct SceneClothOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@vertex
fn vs_cloth_scene(@builtin(vertex_index) vid: u32) -> ClothVertex {
  return fetch_cloth_vertex(vid);
}

@fragment
fn fs_cloth_scene(in: ClothVertex) -> SceneClothOut {
  if frame.cold.x == LOFT_NONCE { discard; }
  if in.garment == 1u && in.uv.y > capelet_tatter_cut(in.uv.x) {
    discard;
  }

  let rd = c_unit_or(in.world_pos - frame.eye.xyz, vec3<f32>(0.0, 0.0, -1.0));
  var n = c_unit_or(in.normal, vec3<f32>(0.0, 1.0, 0.0));
  let is_back = dot(n, rd) > 0.0;
  if is_back {
    n = -n;
  }
  let v = -rd;

  // Orthonormal tangent frame aligned with live deformed warp direction.
  let proj_t = in.tangent - n * dot(in.tangent, n);
  var t_u = vec3<f32>(1.0, 0.0, 0.0);
  if dot(proj_t, proj_t) > 1e-6 {
    t_u = normalize(proj_t);
  } else {
    let fb = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(n.x) > 0.85);
    t_u = normalize(fb - n * dot(fb, n));
  }
  let t_v = normalize(cross(n, t_u));

  // Slubbed medieval 2/2 twill weave micro-normal perturbation!
  let weave_freq = select(select(132.0, 108.0, in.garment == 1u), 96.0, in.garment == 0u);
  let weave = cloth_twill_weave(in.uv, t_u, t_v, weave_freq, 0.34);
  let n_s = normalize(n + weave.xyz);
  let h_w = weave.w;
  let vis_tag = vec2<u32>(0xfe000000u | in.garment, 0u);

  // AOV support for `loft-tools` Clay Matcap (`normal`) and `albedo` inspection!
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    // Normal AOV (used by `loft-tools` to synthesize ZBrush/Blender Clay Matcap!)
    return SceneClothOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vis_tag);
  }

  // Garment-specific medieval dark-wool materials (antique-gold hood embroidery, oxblood cloak lapels, damp marsh hem).
  let grime = c_noise2(in.uv * 8.5 + vec2<f32>(f32(in.garment) * 3.7, 1.9));
  let edge_u = min(in.uv.x, 1.0 - in.uv.x);
  var base_col = mix(vec3<f32>(0.005, 0.006, 0.011), vec3<f32>(0.026, 0.028, 0.036), grime * 0.55);
  var trim_w = 0.0;
  var wet_w = 0.0;
  var cavity = 1.0;

  if in.garment == 0u {
    // Hood: darkened interior cavity + antique-bronze embroidered border right behind the front brow edge!
    cavity = select(1.0, 0.28, is_back);
    trim_w = smoothstep(0.032, 0.044, in.uv.y) * (1.0 - smoothstep(0.056, 0.068, in.uv.y)) * select(1.0, 0.0, is_back);
    base_col = mix(base_col, vec3<f32>(0.42, 0.28, 0.10), trim_w * 0.80);
  } else if in.garment == 1u {
    // Capelet: weathered damp tattered lower hem!
    wet_w = smoothstep(0.74, 0.96, in.uv.y + (grime - 0.5) * 0.14);
    base_col = mix(base_col, vec3<f32>(0.012, 0.013, 0.017), wet_w * 0.55);
  } else {
    // Heavy cloak: deep oxblood inner lapel lining along front edges + wet ash-marsh soaked hem!
    let lapel = 1.0 - smoothstep(0.035, 0.058, edge_u);
    wet_w = smoothstep(0.76, 0.98, in.uv.y + (grime - 0.5) * 0.16);
    base_col = mix(base_col, vec3<f32>(0.014, 0.014, 0.016), wet_w * 0.65);
    base_col = mix(base_col, vec3<f32>(0.072, 0.010, 0.013), lapel * 0.88);
  }

  let micro_ao = clamp((0.48 + 0.54 * h_w) * in.fold_ao * cavity, 0.14, 1.0);
  let albedo = base_col * micro_ao;
  if aov_mode == 2u {
    return SceneClothOut(vec4<f32>(albedo, 1.0), vis_tag);
  }

  // Chiaroscuro Nocturnal Cinema Lighting (exact match to Boss Heron `boss_light` + swinging lantern key + 2048px soft shadows!).
  let sun = c_unit_or(frame.sun.xyz, normalize(vec3<f32>(-0.62, 0.52, -0.58)));
  let shadow = cloth_pcf_shadow(in.world_pos, n, in.clip.xy);
  let ao_deep = micro_ao * micro_ao * (1.45 - 0.45 * micro_ao);

  // 1. Backlit silver moonlight rim (casts real 2048px soft shadows!)
  let nl_sun = max(dot(n_s, sun), 0.0);
  let ms_sun = lagarde_ms(micro_ao, nl_sun);
  let sun_e = vec3<f32>(3.85, 4.65, 6.20) * (shadow * (0.22 + 0.78 * ms_sun));
  var c = (albedo * (nl_sun / CLOTH_PI) + vec3<f32>(0.08, 0.12, 0.20) * charlie_sheen(n_s, v, sun, 0.62) * (1.0 - trim_w)) * sun_e;

  // 2. Warm amber Rembrandt side-key from the swinging lantern side (+X)
  let warm_key = normalize(vec3<f32>(0.78, 0.26, 0.56));
  let nl_key = max(dot(n_s, warm_key), 0.0);
  let ms_key = lagarde_ms(micro_ao, nl_key);
  let key_e = vec3<f32>(2.45, 1.58, 0.66) * ((0.20 + 0.80 * ms_key) * (0.35 + 0.65 * ao_deep));
  c += (albedo * (nl_key / CLOTH_PI) + vec3<f32>(0.09, 0.08, 0.06) * charlie_sheen(n_s, v, warm_key, 0.65)) * key_e;

  // 3. Restrained cool marsh fill + dark nocturnal hemisphere ambient
  let cool_fill = normalize(vec3<f32>(-0.55, 0.22, 0.80));
  let nl_fill = max(dot(n_s, cool_fill), 0.0);
  c += albedo * (nl_fill / CLOTH_PI) * vec3<f32>(0.58, 0.76, 1.10) * (0.25 + 0.75 * ao_deep);
  let hemi = 0.5 + 0.5 * n_s.y;
  c += albedo * mix(vec3<f32>(0.006, 0.008, 0.012), vec3<f32>(0.018, 0.028, 0.048), hemi) * (2.2 * ao_deep);

  // 4. Backlit moonlight thin-cloth rim translucency glowing softly through wool edges!
  let back_l = max(dot(-n_s, sun), 0.0);
  let fwd_sc = pow(max(dot(v, -sun), 0.0), 3.5);
  let rim = 0.30 + 0.70 * pow(1.0 - max(dot(n_s, v), 0.0), 2.5);
  c += vec3<f32>(0.055, 0.085, 0.145) * ((0.45 * back_l + 0.85 * fwd_sc) * rim * (0.25 + 0.75 * ao_deep));

  // 5. Live swinging lantern point-light warmth + low ash-marsh ground mist (matches `lantern_and_mist`)!
  let t = frame.eye.w;
  let sw_x = 0.042 * sin(t * 2.25 - 0.4) + 0.015 * sin(t * 4.5 + 0.7);
  let sw_z = 0.024 * cos(t * 1.85 + 0.3) + 0.009 * sin(t * 3.7);
  let lan = vec3<f32>(0.68 + sw_x, 1.915 + 0.36 * (sw_x * sw_x + sw_z * sw_z), 0.36 + sw_z);
  let to_l = lan - in.world_pos;
  let d2 = dot(to_l, to_l);
  let l_dir = to_l * inverseSqrt(max(d2, 1e-4));
  let nl_lan = max(dot(n_s, l_dir), 0.0);
  let pulse = 1.0 + 0.11 * sin(t * 6.3) + 0.05 * sin(t * 13.7 + 1.2);
  let lan_col = vec3<f32>(2.65, 1.48, 0.48) * (pulse / (0.20 + d2 * 1.65));
  c += albedo * lan_col * (nl_lan * 0.56 + max((dot(n_s, l_dir) + 0.18) / 1.18, 0.0) * 0.06);
  // Subtle metallic glint on antique-gold embroidered hood trim!
  if trim_w > 0.05 {
    let h_lan = c_unit_or(v + l_dir, n_s);
    c += lan_col * (pow(max(dot(n_s, h_lan), 0.0), 24.0) * trim_w * 0.45);
  }
  let mist_h = smoothstep(0.85, -0.28, in.world_pos.y);
  c += vec3<f32>(0.011, 0.017, 0.028) * (mist_h * mist_h * 0.48);

  return SceneClothOut(vec4<f32>(max(c, vec3<f32>(0.0)), 1.0), vis_tag);
}

// --- 3. Standalone Cloth Demo Entry Points (for `scenes/cloth_physics_demo.loft`) ---
@vertex
fn vs_cloth(@builtin(vertex_index) vid: u32) -> ClothVertex {
  return fetch_cloth_vertex(vid);
}

@fragment
fn fs_cloth(in: ClothVertex) -> @location(0) vec4<f32> {
  if frame.cold.x == LOFT_NONCE { discard; }
  let rd = c_unit_or(in.world_pos - frame.eye.xyz, vec3<f32>(0.0, 0.0, -1.0));
  var n = c_unit_or(in.normal, vec3<f32>(0.0, 1.0, 0.0));
  if dot(n, rd) > 0.0 { n = -n; }
  let v = -rd;
  let proj_t = in.tangent - n * dot(in.tangent, n);
  let t_u = c_unit_or(proj_t, vec3<f32>(1.0, 0.0, 0.0));
  let t_v = normalize(cross(n, t_u));
  let weave = cloth_twill_weave(in.uv, t_u, t_v, 96.0, 0.30);
  let n_s = normalize(n + weave.xyz);
  let ao = clamp((0.50 + 0.50 * weave.w) * in.fold_ao, 0.18, 1.0);
  let sun = normalize(vec3<f32>(0.55, 0.72, 0.42));
  let nl = max(dot(n_s, sun), 0.0);
  let albedo = mix(vec3<f32>(0.08, 0.04, 0.05), vec3<f32>(0.16, 0.06, 0.07), weave.w) * ao;
  let c = albedo * (nl * lagarde_ms(ao, nl) / CLOTH_PI) * vec3<f32>(2.8, 2.5, 2.2)
    + vec3<f32>(0.22, 0.14, 0.16) * charlie_sheen(n_s, v, sun, 0.58) * vec3<f32>(2.0, 1.8, 1.6)
    + albedo * mix(vec3<f32>(0.04, 0.05, 0.08), vec3<f32>(0.18, 0.24, 0.36), 0.5 + 0.5 * n_s.y);
  return vec4<f32>(max(c, vec3<f32>(0.0)), 1.0);
}

fn cloth_aces(x: vec3<f32>) -> vec3<f32> {
  return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3<f32>(0.0), vec3<f32>(1.0));
}

@vertex
fn vs_cloth_present(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4<f32> {
  let uv = vec2<f32>(f32((vi << 1u) & 2u), f32(vi & 2u));
  return vec4<f32>(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_cloth_present(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
  if frame.cold.x == LOFT_NONCE { discard; }
  let sample = textureLoad(ClothColor, vec2<i32>(pos.xy), 0);
  var c = sample.rgb;
  if sample.a < 0.5 {
    let rd = loft_ray(pos.xy);
    c = mix(vec3<f32>(0.04, 0.05, 0.08), vec3<f32>(0.010, 0.016, 0.030), smoothstep(-0.1, 0.7, clamp(rd.y, -0.2, 1.0)));
  }
  return vec4<f32>(cloth_aces(c), 1.0);
}

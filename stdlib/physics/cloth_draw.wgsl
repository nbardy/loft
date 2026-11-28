// Live GPU cloth mesh renderer (standard WGSL; Loft prepends `stdlib/core/prelude.wgsl`).
// Pulls indexed quad triangles directly from `ClothNodes` storage buffer (nu x nv grid ->
// (nu - 1) * (nv - 1) * 6 vertices) with two-sided normal flipping, UV 2/2 twill weave
// micro-normal perturbation, Lagarde micro-shadowing, backlit thin-cloth rim translucency,
// and grazing Charlie velvet sheen.

struct ClothNode {
  pos: vec4<f32>,    // xyz = world position, w = inv_mass
  prev: vec4<f32>,   // xyz = previous world position, w = sim time
  normal: vec4<f32>, // xyz = smooth unit surface normal, w = local patch area
  uv_pin: vec4<f32>, // xy = fabric UV, z = pinned flag, w = collision thickness
}

struct ClothParams {
  dims: vec4<u32>,        // x = nu, y = nv, z = num_colliders, w = solver_iters
  dt_substeps: vec4<f32>, // x = dt, y = damping, z = uv_scale, w = friction
  wind_grav: vec4<f32>,   // xyz = wind vector, w = gravity scalar
}

@group(1) @binding(0) var<storage, read> ClothUniform: array<ClothParams>;
@group(1) @binding(1) var<storage, read> ClothNodes: array<ClothNode>;
@group(3) @binding(0) var ClothColor: texture_2d<f32>;

const CLOTH_PI: f32 = 3.14159265359;
const CLOTH_TAU: f32 = 6.28318530718;

fn cloth_unit_or(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fallback, v * inverseSqrt(max(l2, 1e-20)), l2 > 1e-12);
}

fn cloth_hash2(p: vec2<f32>) -> f32 {
  let q = fract(vec3<f32>(p.xyx) * 0.1031);
  let r = q + dot(q, q.yzx + 33.33);
  return fract((r.x + r.y) * r.z);
}

fn cloth_noise2(p: vec2<f32>) -> f32 {
  let cell = floor(p);
  let t = fract(p);
  let u = t * t * (3.0 - 2.0 * t);
  return mix(
    mix(cloth_hash2(cell), cloth_hash2(cell + vec2<f32>(1.0, 0.0)), u.x),
    mix(cloth_hash2(cell + vec2<f32>(0.0, 1.0)), cloth_hash2(cell + vec2<f32>(1.0, 1.0)), u.x),
    u.y,
  );
}

struct ClothVertex {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) tangent: vec3<f32>,
  @location(3) uv: vec2<f32>,
  @location(4) fold_ao: f32,
}

fn degenerate_cloth_vertex() -> ClothVertex {
  return ClothVertex(
    vec4<f32>(0.0, 0.0, 2.0, 1.0),
    vec3<f32>(0.0),
    vec3<f32>(0.0, 1.0, 0.0),
    vec3<f32>(1.0, 0.0, 0.0),
    vec2<f32>(0.0),
    1.0,
  );
}

@vertex
fn vs_cloth(@builtin(vertex_index) vid: u32) -> ClothVertex {
  let params = ClothUniform[0];
  let nu = params.dims.x;
  let nv = params.dims.y;
  if nu < 2u || nv < 2u {
    return degenerate_cloth_vertex();
  }
  let quads_u = nu - 1u;
  let quads_v = nv - 1u;
  let total_verts = quads_u * quads_v * 6u;
  if vid >= total_verts {
    return degenerate_cloth_vertex();
  }

  let quad_id = vid / 6u;
  let corner = vid - quad_id * 6u;
  let qx = quad_id % quads_u;
  let qy = quad_id / quads_u;

  // Checkerboard alternating quad diagonal prevents anisotropic fold-creasing artifacts.
  var ox = 0u;
  var oy = 0u;
  let alt = ((qx + qy) & 1u) != 0u;
  if !alt {
    // Tri 0: (0,0), (1,0), (0,1); Tri 1: (0,1), (1,0), (1,1)
    if corner == 1u || corner == 4u || corner == 5u { ox = 1u; }
    if corner == 2u || corner == 3u || corner == 5u { oy = 1u; }
  } else {
    // Tri 0: (0,0), (1,0), (1,1); Tri 1: (0,0), (1,1), (0,1)
    if corner == 1u || corner == 2u || corner == 4u { ox = 1u; }
    if corner == 2u || corner == 4u || corner == 5u { oy = 1u; }
  }

  let ix = qx + ox;
  let iy = qy + oy;
  let idx = ix + iy * nu;
  let max_nodes = arrayLength(&ClothNodes);
  if idx >= max_nodes {
    return degenerate_cloth_vertex();
  }

  let node = ClothNodes[idx];
  let p = node.pos.xyz;
  let n = cloth_unit_or(node.normal.xyz, vec3<f32>(0.0, 1.0, 0.0));

  // Live deformed warp tangent along +u and local concave fold-valley crevice AO.
  let xl = select(ix - 1u, 0u, ix == 0u);
  let xr = min(ix + 1u, nu - 1u);
  let yu = select(iy - 1u, 0u, iy == 0u);
  let yd = min(iy + 1u, nv - 1u);
  let idx_l = xl + iy * nu;
  let idx_r = xr + iy * nu;
  let idx_u = ix + yu * nu;
  let idx_d = ix + yd * nu;

  var tangent = vec3<f32>(1.0, 0.0, 0.0);
  var fold_ao = 1.0;
  if max(max(idx_l, idx_r), max(idx_u, idx_d)) < max_nodes {
    let p_l = ClothNodes[idx_l].pos.xyz;
    let p_r = ClothNodes[idx_r].pos.xyz;
    let p_u = ClothNodes[idx_u].pos.xyz;
    let p_d = ClothNodes[idx_d].pos.xyz;
    tangent = cloth_unit_or(p_r - p_l, vec3<f32>(1.0, 0.0, 0.0));

    // Mean-curvature cavity proxy: vertices sitting in inward-curving cloth valleys get soft crevice AO.
    let avg_nb = 0.25 * (p_l + p_r + p_u + p_d);
    let lap = avg_nb - p;
    let edge_ref = max(0.5 * (length(p_r - p_l) + length(p_d - p_u)), 1e-4);
    let concavity = abs(dot(lap, n)) / edge_ref;
    let normal_align = 0.25 * (
      dot(n, cloth_unit_or(ClothNodes[idx_l].normal.xyz, n)) +
      dot(n, cloth_unit_or(ClothNodes[idx_r].normal.xyz, n)) +
      dot(n, cloth_unit_or(ClothNodes[idx_u].normal.xyz, n)) +
      dot(n, cloth_unit_or(ClothNodes[idx_d].normal.xyz, n))
    );
    let valley = clamp(concavity * 1.45 + max(0.0, 1.0 - normal_align) * 0.75, 0.0, 1.0);
    fold_ao = clamp(1.0 - 0.58 * valley, 0.34, 1.0);
  }

  let clip = frame.view_proj * vec4<f32>(p, 1.0);
  return ClothVertex(clip, p, n, tangent, node.uv_pin.xy, fold_ao);
}

// Analytical 2/2 diagonal twill woven wool micro-normal tilt (.xyz) + yarn height (.w in [0, 1]).
fn cloth_twill_weave(uv: vec2<f32>, t_u: vec3<f32>, t_v: vec3<f32>, freq: f32, strength: f32) -> vec4<f32> {
  let slub_uv = uv * (freq * 0.14);
  let slub_u = (cloth_noise2(slub_uv + vec2<f32>(2.3, 7.1)) - 0.5) * 0.18;
  let slub_v = (cloth_noise2(slub_uv + vec2<f32>(11.7, 3.9)) - 0.5) * 0.18;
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

  let h_warp = warp_ridge * (0.35 + 0.65 * twill_over);
  let h_weft = weft_ridge * (0.35 + 0.65 * (1.0 - twill_over));
  let h_weave = mix(h_weft, h_warp, warp_top);

  let d_twill = cos(twill_angle);
  let twill_contrast = warp_ridge - weft_ridge * 0.45;
  let du = -sin(phi_u) * warp_top + d_twill * 0.55 * twill_contrast;
  let dv = -sin(phi_v) * (1.0 - warp_top) + d_twill * 0.275 * twill_contrast;

  let raw_tilt = -(t_u * du + t_v * dv);
  let mag = length(raw_tilt);
  let tilt = raw_tilt * (clamp(mag * strength, 0.0, 0.65) / max(mag, 1e-6));
  return vec4<f32>(tilt, clamp(h_weave, 0.0, 1.0));
}

// Lagarde micro-shadowing (Frostbite / SIGGRAPH): suppresses grazing light inside yarn pores & fold valleys.
fn lagarde_micro_shadow(ao: f32, n_dot_l: f32) -> f32 {
  let aperture = 2.0 * ao * ao;
  return clamp(abs(n_dot_l) + aperture - 1.0, 0.0, 1.0);
}

// Charlie velvet/wool sheen NDF with bounded Neubelt visibility term.
fn charlie_sheen(n: vec3<f32>, v: vec3<f32>, l: vec3<f32>, rough: f32) -> f32 {
  let nl = clamp(dot(n, l), 0.0, 1.0);
  let nv = clamp(dot(n, v), 0.0, 1.0);
  if nl <= 0.0 || nv <= 0.0 {
    return 0.0;
  }
  let h = cloth_unit_or(v + l, n);
  let nh = clamp(dot(n, h), 0.0, 1.0);
  let inv_r = 1.0 / clamp(rough, 0.05, 1.0);
  let sin2_h = max(1.0 - nh * nh, 0.0);
  let d = (2.0 + inv_r) * pow(sin2_h, 0.5 * inv_r) / CLOTH_TAU;
  let vis = 0.25 / max(nl + nv - nl * nv, 1e-4);
  return d * vis * nl;
}

@fragment
fn fs_cloth(in: ClothVertex) -> @location(0) vec4<f32> {
  if frame.cold.x == LOFT_NONCE { discard; }

  // 1. Real two-sided normal flipping against camera ray direction.
  let rd = cloth_unit_or(in.world_pos - frame.eye.xyz, vec3<f32>(0.0, 0.0, -1.0));
  var n = cloth_unit_or(in.normal, vec3<f32>(0.0, 1.0, 0.0));
  if dot(n, rd) > 0.0 {
    n = -n;
  }
  let v = -rd;
  let nv_geom = max(dot(n, v), 1e-4);

  // 2. Orthonormal tangent basis aligned with live deformed cloth warp direction.
  let proj_t = in.tangent - n * dot(in.tangent, n);
  var t_u = vec3<f32>(1.0, 0.0, 0.0);
  if dot(proj_t, proj_t) > 1e-6 {
    t_u = normalize(proj_t);
  } else {
    let fallback = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(n.x) > 0.85);
    t_u = normalize(fallback - n * dot(fallback, n));
  }
  let t_v = normalize(cross(n, t_u));

  // 3. UV 2/2 twill weave micro-normal perturbation + Lagarde micro-shadowing.
  let weave = cloth_twill_weave(in.uv, t_u, t_v, 96.0, 0.28);
  let n_shaded = normalize(n + weave.xyz);
  let h_weave = weave.w;
  let nv_shaded = max(dot(n_shaded, v), 1e-4);

  let micro_ao = clamp((0.46 + 0.54 * h_weave) * in.fold_ao, 0.16, 1.0);
  let sun_dir = cloth_unit_or(frame.sun.xyz, normalize(vec3<f32>(0.48, 0.76, 0.44)));
  let nl_geom = max(dot(n, sun_dir), 0.0);
  let nl = max(dot(n_shaded, sun_dir), 0.0);
  let horizon = smoothstep(0.0, 0.14, nl_geom);
  let micro_shadow = lagarde_micro_shadow(micro_ao, nl);

  // Rich woven dark-slate wool albedo with subtle yarn mottling and selvedge hem edge wear.
  let dye_var = cloth_noise2(in.uv * 11.5 + vec2<f32>(3.1, 8.4));
  let hem_wear = smoothstep(0.76, 0.99, in.uv.y);
  let base_wool = mix(vec3<f32>(0.042, 0.048, 0.064), vec3<f32>(0.088, 0.094, 0.112), dye_var * 0.55 + hem_wear * 0.30);
  let albedo = base_wool * (0.58 + 0.46 * h_weave);

  // 4. Direct key lighting (Lambertian wool + Lagarde micro-shadowing) + grazing Charlie velvet sheen.
  let sun_radiance = vec3<f32>(2.45, 2.32, 2.15);
  let direct_diff = albedo * (nl * horizon * micro_shadow / CLOTH_PI);
  let sheen_tint = vec3<f32>(0.18, 0.22, 0.30) * (0.60 + 0.40 * h_weave);
  let direct_sheen = sheen_tint * (charlie_sheen(n_shaded, v, sun_dir, 0.62) * horizon * micro_shadow);

  // Grazing velvet silhouette fuzz from ambient sky hemisphere.
  let grazing_rim = pow(1.0 - nv_shaded, 3.0);
  let sky_fuzz = sheen_tint * vec3<f32>(0.42, 0.52, 0.72) * (grazing_rim * (0.35 + 0.65 * micro_ao));

  // 5. Backlit thin-cloth rim translucency (light passing through wool edges & inter-yarn pores).
  let back_l = max(dot(-n_shaded, sun_dir), 0.0);
  let forward_scatter = pow(max(dot(v, -sun_dir), 0.0), 3.0);
  let edge_rim = 0.32 + 0.68 * pow(1.0 - nv_geom, 2.2);
  let pore_open = 1.15 - 0.55 * h_weave;
  let trans_tint = vec3<f32>(0.34, 0.24, 0.19);
  let backlit = trans_tint * sun_radiance * ((0.45 * back_l + 0.85 * forward_scatter) * edge_rim * pore_open * 0.36);

  // 6. Cool twilight sky + muted ground hemisphere ambient bounce.
  let hemi = 0.5 + 0.5 * n_shaded.y;
  let sky_col = vec3<f32>(0.12, 0.16, 0.24);
  let ground_col = vec3<f32>(0.032, 0.034, 0.040);
  let ambient = albedo * mix(ground_col, sky_col, hemi) * micro_ao;

  let color = (direct_diff + direct_sheen) * sun_radiance + backlit + sky_fuzz + ambient;
  return vec4<f32>(max(color, vec3<f32>(0.0)), 1.0);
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
  let px = vec2<i32>(pos.xy);
  let sample = textureLoad(ClothColor, px, 0);
  var c = sample.rgb;
  if sample.a < 0.5 {
    let rd = loft_ray(pos.xy);
    let h = clamp(rd.y, -0.2, 1.0);
    let sky = mix(vec3<f32>(0.035, 0.048, 0.072), vec3<f32>(0.010, 0.016, 0.030), smoothstep(-0.1, 0.7, h));
    c = sky;
  }
  return vec4<f32>(cloth_aces(c), 1.0);
}

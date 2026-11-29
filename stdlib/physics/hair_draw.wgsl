// High-Density Procedural Child-Strand Multiplier + Marschner Dual-Lobe Hair Shader.
// Loft prepends `stdlib/core/prelude.wgsl`.
// Pulls 4,032 procedural child strands (96 simulated guides x 42 children x 16 Catmull-Rom segments x 6 verts
// = 387,072 vertices) directly in `vs_hair_scene` / `vs_hair_shadow` from `HairGuideNodes`!
// Features:
//   - Golden-angle disk root distribution + inter-guide neighbor blending (zero bald gaps!)
//   - Root-to-tip cohesive lock clumping + ~10% wispy stray flyaway strands
//   - Multi-frequency helical S-waves & micro-curls + cubic Catmull-Rom spline smoothing
//   - Camera/light-facing tapered ribbon width with perspective-aware anti-aliasing width floor
//   - Cylindrical fiber normal reconstruction across ribbon width (crisp 3D fibers in Clay Matcap!)
//   - Marschner / Kajiya-Kay Dual-Lobe Hair BSDF:
//       * Primary `R` cool-white cuticle specular shifted toward root (`alpha = -6 deg`)
//       * Secondary `TRT` warm auburn-bronze internal-reflection glow shifted toward tip (`+9 deg`)
//       * Backlit `TT` translucent amber-copper rim transmission through wispy silhouettes
//   - Per-strand melanin/pheomelanin variation + root-to-tip self-AO + 2048px soft Vogel-disk PCF shadows
//   - Full `ColorHdr` + `Vis64` + `DepthBuf` hardware Z-test + `aov_mode` (`normal`, `albedo`, `beauty`)!

struct HairGuideNode {
  pos: vec4<f32>,         // xyz = world position, w = segment rest length
  prev: vec4<f32>,        // xyz = previous world position, w = sim_time + 1.0
  tangent: vec4<f32>,     // xyz = smooth unit root->tip tangent, w = local self-occlusion AO
  strand_info: vec4<f32>, // x = s in [0, 1], y = strand_id, z = zone_id, w = total_strand_len
}

@group(1) @binding(0) var<storage, read> HairGuideNodes: array<HairGuideNode>;
@group(3) @binding(0) var shadow_tex: texture_depth_2d;
@group(3) @binding(1) var shadow_smp: sampler_comparison;

const HAIR_PI: f32 = 3.14159265359;
const HAIR_TAU: f32 = 6.28318530718;
const NUM_GUIDES: u32 = 96u;
const VERTS_PER_GUIDE: u32 = 16u;
const CHILDREN_PER_GUIDE: u32 = 42u;
const SEGS_PER_STRAND: u32 = 16u;
const VERTS_PER_CHILD: u32 = 96u; // 16 segments * 6 vertices
const TOTAL_HAIR_STRANDS: u32 = 4032u; // 96 * 42

fn hd_unit_or(v: vec3<f32>, fb: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fb, v * inverseSqrt(max(l2, 1e-20)), l2 > 1e-12);
}

fn hd_hash(n: u32) -> f32 {
  var x = n * 747796405u + 2891336453u;
  x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
  x = (x >> 22u) ^ x;
  return f32(x & 0x00ffffffu) / 16777216.0;
}

fn hd_sstep(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

// Catmull-Rom spline position + analytical derivative along a 16-vertex guide strand!
struct SplineSample {
  pos: vec3<f32>,
  tang: vec3<f32>,
  ao: f32,
  zone: f32,
}

fn sample_guide_spline(guide_id: u32, s_in: f32) -> SplineSample {
  let base = guide_id * VERTS_PER_GUIDE;
  let s = clamp(s_in, 0.0, 1.0);
  let fidx = s * f32(VERTS_PER_GUIDE - 1u);
  let i1 = min(u32(floor(fidx)), VERTS_PER_GUIDE - 2u);
  let u = clamp(fidx - f32(i1), 0.0, 1.0);

  let i0 = select(i1 - 1u, 0u, i1 == 0u);
  let i2 = min(i1 + 1u, VERTS_PER_GUIDE - 1u);
  let i3 = min(i1 + 2u, VERTS_PER_GUIDE - 1u);

  let n0 = HairGuideNodes[base + i0];
  let n1 = HairGuideNodes[base + i1];
  let n2 = HairGuideNodes[base + i2];
  let n3 = HairGuideNodes[base + i3];

  let p0 = n0.pos.xyz;
  let p1 = n1.pos.xyz;
  let p2 = n2.pos.xyz;
  let p3 = n3.pos.xyz;

  let u2 = u * u;
  let u3 = u2 * u;

  let pos = 0.5 * (
    (2.0 * p1)
    + (-p0 + p2) * u
    + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2
    + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3
  );

  // Smooth Catmull-Rom tangent blended with simulated central-difference tangent
  let dpos = 0.5 * (
    (-p0 + p2)
    + (4.0 * p0 - 10.0 * p1 + 8.0 * p2 - 2.0 * p3) * u
    + (-3.0 * p0 + 9.0 * p1 - 9.0 * p2 + 3.0 * p3) * u2
  );
  let t_sim = hd_unit_or(mix(n1.tangent.xyz, n2.tangent.xyz, u), vec3<f32>(0.0, -1.0, 0.0));
  let tang = hd_unit_or(mix(t_sim, hd_unit_or(dpos, t_sim), 0.65), t_sim);
  let ao = mix(n1.tangent.w, n2.tangent.w, u);
  return SplineSample(pos, tang, ao, n1.strand_info.z);
}

// Lightweight live head-ellipsoid keep-out in vertex shader so displaced child roots never poke into face/forehead!
fn hair_child_head_guard(p: vec3<f32>, t: f32) -> vec3<f32> {
  let b = 0.5 - 0.5 * cos(t * 1.25);
  let pivot = vec3<f32>(0.0, 1.620 + 0.008 * b, 0.015 + 0.003 * b);
  let yaw = 0.22 * sin(t * 0.68 - 0.35) + 0.040 * sin(t * 1.42 + 0.60);
  let pitch = -0.050 * sin(t * 0.54 + 0.90) + 0.020 * sin(t * 1.18);
  let roll = 0.075 * sin(t * 0.62 + 0.45);

  let r1 = loft_rot_y(p - pivot, -yaw);
  let r2 = loft_rot_x(r1, -pitch);
  let pl = loft_rot_z(r2, -roll);

  // Push outside cranium ellipsoid if penetrating
  let c_sk = vec3<f32>(0.0, 0.105, -0.012);
  let r_sk = vec3<f32>(0.095, 0.115, 0.111);
  let q = (pl - c_sk) / r_sk;
  let ql = length(q);
  var pl_out = pl;
  if ql < 1.0 && ql > 1e-5 {
    pl_out = c_sk + (q / ql) * r_sk;
  }
  // Push outside face/cheek ellipsoid + front-face parting corridor so eyes & nose stay clearly framed!
  let c_fc = vec3<f32>(0.0, 0.046, 0.052);
  let r_fc = vec3<f32>(0.088, 0.114, 0.104);
  let qf = (pl_out - c_fc) / r_fc;
  let qfl = length(qf);
  if qfl < 1.0 && qfl > 1e-5 {
    // Bias push laterally outward from the nose bridge so hair drapes past cheekbones instead of poking straight forward!
    let sx = select(-1.0, 1.0, pl_out.x >= 0.012);
    let q_bias = hd_unit_or(vec3<f32>(qf.x + sx * 0.65, qf.y * 0.55, qf.z * 0.45), vec3<f32>(sx, 0.0, 0.2));
    pl_out = c_fc + q_bias * r_fc;
  }

  let w1 = loft_rot_z(pl_out, roll);
  let w2 = loft_rot_x(w1, pitch);
  return pivot + loft_rot_y(w2, yaw);
}

struct HairVertex {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) tangent: vec3<f32>,
  @location(2) binormal: vec3<f32>,
  @location(3) face_n: vec3<f32>,
  @location(4) strand_uv: vec2<f32>,  // x = across ribbon [-1, 1], y = root->tip s in [0, 1]
  @location(5) self_ao: f32,
  @location(6) @interpolate(flat) strand_id: u32,
  @location(7) @interpolate(flat) mel_seed: f32,
}

fn degen_hair_v() -> HairVertex {
  return HairVertex(
    vec4<f32>(0.0, 0.0, 2.0, 1.0),
    vec3<f32>(0.0),
    vec3<f32>(0.0, -1.0, 0.0),
    vec3<f32>(1.0, 0.0, 0.0),
    vec3<f32>(0.0, 0.0, 1.0),
    vec2<f32>(0.0),
    1.0,
    0u,
    0.5,
  );
}

fn build_hair_vertex(vid: u32, is_shadow: bool) -> HairVertex {
  if arrayLength(&HairGuideNodes) < NUM_GUIDES * VERTS_PER_GUIDE {
    return degen_hair_v();
  }
  let strand_id = vid / VERTS_PER_CHILD;
  if strand_id >= TOTAL_HAIR_STRANDS {
    return degen_hair_v();
  }
  let local_v = vid - strand_id * VERTS_PER_CHILD;
  let seg_id = local_v / 6u;
  let corner = local_v - seg_id * 6u;

  // Triangle strip quad corners:
  // tri 0: (seg, -1), (seg, +1), (seg+1, +1)
  // tri 1: (seg, -1), (seg+1, +1), (seg+1, -1)
  let is_next = (corner == 2u || corner == 4u || corner == 5u);
  let side_sign = select(-1.0, 1.0, corner == 1u || corner == 2u || corner == 4u);
  let v_step = seg_id + select(0u, 1u, is_next);
  let s_raw = f32(v_step) / f32(SEGS_PER_STRAND);

  let guide_id = strand_id / CHILDREN_PER_GUIDE;
  let child_idx = strand_id - guide_id * CHILDREN_PER_GUIDE;

  // Deterministic per-child hashes for clumping, length taper, helical curl, flyaways, and melanin tint!
  let h0 = hd_hash(strand_id * 19u + 7u);
  let h1 = hd_hash(strand_id * 37u + 13u);
  let h2 = hd_hash(strand_id * 71u + 23u);
  let h3 = hd_hash(strand_id * 107u + 41u);
  let is_flyaway = child_idx >= 38u; // ~10% airy stray wispy flyaways!

  // Staggered organic strand length so tips feather instead of ending in a blunt scissor cut.
  let len_scale = select(mix(0.76, 1.00, h2), mix(0.68, 1.00, h2), is_flyaway);
  let s_eval = s_raw * len_scale;

  // Sample primary guide via smooth Catmull-Rom spline + soft neighbor blend for seamless scalp fill!
  let sp = sample_guide_spline(guide_id, s_eval);
  let nb_guide = select(guide_id + 1u, guide_id - 1u, (guide_id & 1u) != 0u || guide_id + 1u >= NUM_GUIDES);
  let sp_nb = sample_guide_spline(nb_guide, s_eval);
  let same_zone = abs(sp.zone - sp_nb.zone) < 0.5;
  let nb_w = select(0.0, 0.24 * h0 * (1.0 - 0.55 * s_raw), same_zone);

  var p_base = mix(sp.pos, sp_nb.pos, nb_w);
  let t_base = hd_unit_or(mix(sp.tang, sp_nb.tang, nb_w), sp.tang);

  // True Parallel-Transported Bishop Frame (zero-torsion fiber bundle connection from root -> tip!).
  // Eliminates 90-degree gimbal-flip ribbon twists when curved strands cross |t.y| > 0.90!
  let root_t = hd_unit_or(HairGuideNodes[guide_id * VERTS_PER_GUIDE].tangent.xyz, vec3<f32>(0.0, -1.0, 0.0));
  let init_ref = select(vec3<f32>(0.0, 0.0, 1.0), vec3<f32>(1.0, 0.0, 0.0), abs(root_t.z) > 0.85);
  var ax_u = hd_unit_or(cross(init_ref, root_t), vec3<f32>(1.0, 0.0, 0.0));
  var prev_t = root_t;
  let f_step = clamp(s_eval * f32(VERTS_PER_GUIDE - 1u), 0.0, f32(VERTS_PER_GUIDE - 1u));
  let max_j = min(u32(ceil(f_step)), VERTS_PER_GUIDE - 1u);
  for (var j = 1u; j <= max_j; j++) {
    let cur_t = select(
      hd_unit_or(HairGuideNodes[guide_id * VERTS_PER_GUIDE + j].tangent.xyz, prev_t),
      t_base,
      j == max_j,
    );
    let b_ax = cross(prev_t, cur_t);
    let bl = length(b_ax);
    if bl > 1e-5 {
      let axis = b_ax / bl;
      let ct = clamp(dot(prev_t, cur_t), -1.0, 1.0);
      ax_u = ax_u * ct + cross(axis, ax_u) * bl + axis * dot(axis, ax_u) * (1.0 - ct);
    }
    ax_u = hd_unit_or(ax_u - cur_t * dot(ax_u, cur_t), ax_u);
    prev_t = cur_t;
  }
  let ax_v = cross(t_base, ax_u);

  // Golden-angle disk distribution around guide root (zero grid artifacts!).
  let disk_r = sqrt((f32(child_idx) + 0.5) / f32(CHILDREN_PER_GUIDE));
  let disk_ang = f32(child_idx) * 2.39996323 + hd_hash(guide_id * 13u + 5u) * HAIR_TAU;
  let clump_rad = select(0.018, 0.013, sp.zone < 0.5); // fine scalp emergence, zero floating crown stairs
  let root_off_u = cos(disk_ang) * disk_r * clump_rad;
  let root_off_v = sin(disk_ang) * disk_r * clump_rad;

  // Root-to-tip lock clumping curve: full scalp spread at root -> cohesive sculpted locks -> feathered tips!
  let clump_tight = select(
    mix(1.0, 0.26, pow(s_raw, 0.72)) * (1.0 - 0.35 * hd_sstep(0.82, 1.0, s_raw)),
    mix(1.0, 1.48, hd_sstep(0.12, 0.95, s_raw)),
    is_flyaway,
  );

  // Smooth sub-Nyquist silky helical S-waves (zero sawtooth kinks across 16 Catmull-Rom segments!).
  let g_phase = hd_hash(guide_id * 43u + 17u) * HAIR_TAU;
  let wave_env = hd_sstep(0.08, 0.38, s_raw);
  let macro_ang = s_raw * 5.2 + g_phase;
  let micro_ang = s_raw * (6.5 + 3.0 * h1) + h0 * HAIR_TAU;
  let macro_amp = select(0.0085, 0.013, is_flyaway) * wave_env;
  let micro_amp = select(0.0020, 0.0042, is_flyaway) * wave_env;

  let off_u = root_off_u * clump_tight + cos(macro_ang) * macro_amp + cos(micro_ang) * micro_amp;
  let off_v = root_off_v * clump_tight + sin(macro_ang) * macro_amp + sin(micro_ang) * micro_amp;

  // Tangent modulation from helical curl derivative so Marschner highlights shimmer smoothly across waves!
  let d_macro = 5.2 * macro_amp;
  let d_micro = (6.5 + 3.0 * h1) * micro_amp;
  let t_curl = hd_unit_or(
    t_base
      + ax_u * (-sin(macro_ang) * d_macro - sin(micro_ang) * d_micro) * 0.85
      + ax_v * (cos(macro_ang) * d_macro + cos(micro_ang) * d_micro) * 0.85,
    t_base,
  );

  // Gently embed root 5mm into the scalp & fade out over first 12% so strands grow organically from the part!
  let root_embed = -t_base * (0.005 * (1.0 - hd_sstep(0.0, 0.14, s_raw)));
  var p_world = p_base + ax_u * off_u + ax_v * off_v + root_embed;
  // Keep child strands strictly outside head/face/cheek ellipsoid (only beyond root emergence!)
  if s_raw > 0.06 {
    p_world = hair_child_head_guard(p_world, frame.eye.w);
  }

  // Camera/light-facing ribbon binormal & tapered width with smooth root emergence (ZERO flat chopped roots!)
  let view_dir = select(
    hd_unit_or(frame.eye.xyz - p_world, vec3<f32>(0.0, 0.0, 1.0)),
    hd_unit_or(frame.sun.xyz, vec3<f32>(0.6, 0.6, 0.5)),
    is_shadow,
  );
  let binorm = hd_unit_or(cross(t_curl, view_dir), ax_u);
  let face_n = hd_unit_or(cross(binorm, t_curl), view_dir);

  let root_taper = mix(0.18, 1.0, hd_sstep(0.0, 0.14, s_raw));
  let base_half_w = mix(0.0024, 0.00048, pow(s_raw, 1.32)) * root_taper * select(1.0, 0.62, is_flyaway);
  let cam_dist = length(frame.eye.xyz - p_world);
  // Perspective-aware minimum half-width (also tapered at root so no square crown stubs!)
  let min_aa_w = select(cam_dist * 0.00058 * root_taper * (1.0 - 0.55 * hd_sstep(0.84, 1.0, s_raw)), 0.0012 * root_taper, is_shadow);
  let half_w = max(base_half_w, min_aa_w);

  let p_rib = p_world + binorm * (side_sign * half_w);
  let clip = frame.view_proj * vec4<f32>(p_rib, 1.0);

  // Inner-clump micro-AO (children tucked near clump core are slightly deeper/richer than outer strands!).
  let clump_ao = mix(0.82, 1.04, disk_r) * select(1.0, 1.08, is_flyaway);
  let self_ao = clamp(sp.ao * clump_ao, 0.18, 1.0);

  return HairVertex(
    clip,
    p_rib,
    t_curl,
    binorm,
    face_n,
    vec2<f32>(side_sign, s_raw),
    self_ao,
    strand_id,
    h3,
  );
}

// --- 1. Real 2048px Shadow-Map Caster Entry Points (writes directly into `ShadowMap`!) ---
@vertex
fn vs_hair_shadow(@builtin(vertex_index) vid: u32) -> HairVertex {
  return build_hair_vertex(vid, true);
}

@fragment
fn fs_hair_shadow(in: HairVertex) {
  if frame.cold.x == LOFT_NONCE { discard; }
}

// --- 2. 2048px Soft Vogel-Disk PCF Shadow Sampler ---
fn hair_pcf_shadow(p: vec3<f32>, n: vec3<f32>, px: vec2<f32>) -> f32 {
  if frame.cold.z == 0u { return 1.0; }
  let sun_dir = hd_unit_or(frame.sun.xyz, normalize(vec3<f32>(0.62, 0.56, 0.55)));
  let nl = clamp(abs(dot(n, sun_dir)), 0.0, 1.0);
  let bias = frame.sun.w * mix(0.75, 1.55, 1.0 - nl);
  let q = frame.light_vp * vec4<f32>(p + n * bias, 1.0);
  let uv = vec2<f32>(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5);
  if any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0)) || q.z > 1.0 || q.z < 0.0 {
    return 1.0;
  }
  let texel = 1.0 / f32(textureDimensions(shadow_tex).x);
  let radius = 2.6 * texel;
  let depth = q.z - 0.00032;
  let ign = fract(52.9829189 * fract(dot(px, vec2<f32>(0.06711056, 0.00583715))));
  let ang0 = ign * HAIR_TAU;
  var s = 0.0;
  for (var i = 0u; i < 8u; i = i + 1u) {
    let r = sqrt((f32(i) + 0.5) * 0.125) * radius;
    let th = f32(i) * 2.39996323 + ang0;
    s += textureSampleCompareLevel(shadow_tex, shadow_smp, uv + vec2<f32>(cos(th), sin(th)) * r, depth);
  }
  return s * 0.125;
}

// --- 3. Marschner / Kajiya-Kay Dual-Lobe + Backlit TT Hair Scattering BSDF ---
fn hair_fresnel(cos_t: f32) -> f32 {
  // Hair keratin IOR ~= 1.55 -> F0 ~= 0.0465
  let x = clamp(1.0 - clamp(cos_t, 0.0, 1.0), 0.0, 1.0);
  let x2 = x * x;
  return 0.0465 + 0.9535 * (x2 * x2 * x);
}

fn hair_gaussian(x: f32, beta: f32) -> f32 {
  let inv_b = 1.0 / max(beta, 0.02);
  let u = x * inv_b;
  return exp(-0.5 * u * u);
}

fn marschner_eval(
  t_dir: vec3<f32>,
  n_cyl: vec3<f32>,
  v_dir: vec3<f32>,
  l_dir: vec3<f32>,
  albedo: vec3<f32>,
  trt_tint: vec3<f32>,
  tt_tint: vec3<f32>,
  s_tip: f32,
  ao: f32,
) -> vec3<f32> {
  let sin_ti = clamp(dot(t_dir, l_dir), -0.999, 0.999);
  let sin_tr = clamp(dot(t_dir, v_dir), -0.999, 0.999);
  let theta_i = asin(sin_ti);
  let theta_r = asin(sin_tr);
  let theta_h = 0.5 * (theta_i + theta_r);
  let theta_d = 0.5 * (theta_r - theta_i);
  let cos_td = max(cos(theta_d), 0.12);

  // Azimuthal projection perpendicular to hair fiber tangent `t_dir`
  let l_perp = hd_unit_or(l_dir - t_dir * sin_ti, n_cyl);
  let v_perp = hd_unit_or(v_dir - t_dir * sin_tr, n_cyl);
  let cos_phi = clamp(dot(l_perp, v_perp), -1.0, 1.0);
  let cos_half_phi = sqrt(max(0.5 + 0.5 * cos_phi, 0.0));
  let sin_tl = sqrt(max(1.0 - sin_ti * sin_ti, 0.0));

  // Energy-conserving Marschner cuticle scale tilt alpha ~= -6 deg (-0.105 rad):
  //   - Primary R: crisp cool-white cuticle band shifted toward root
  //   - Secondary TRT: rich warm mahogany/auburn internal-reflection sheen shifted toward tip
  //   - Transmission TT: subtle copper-amber backlit silhouette rim
  let m_r = hair_gaussian(theta_h + 0.105, 0.095);
  let f_r = hair_fresnel(cos_td * cos_half_phi);
  let spec_r = vec3<f32>(0.92, 0.95, 1.00) * (m_r * f_r * cos_half_phi * 0.16);

  let m_trt = hair_gaussian(theta_h - 0.155, 0.185);
  let n_trt = 0.42 + 0.58 * pow(max(cos_phi, 0.0), 2.4);
  let spec_trt = trt_tint * (m_trt * n_trt * (1.0 - f_r) * 0.12);

  let m_tt = hair_gaussian(theta_h - 0.030, 0.175);
  let fwd_az = pow(max(-cos_phi, 0.0), 4.0);
  let tip_trans = 0.35 + 0.75 * s_tip;
  let trans_tt = tt_tint * (m_tt * fwd_az * tip_trans * 0.22);

  // Kajiya-Kay wrapped multi-scattering diffuse body (modulated by cylindrical normal + AO)
  let cyl_wrap = 0.42 + 0.58 * max(dot(n_cyl, l_dir), 0.0);
  let ms_diff = albedo * ((sin_tl * cyl_wrap) / HAIR_PI) * (0.42 + 0.58 * ao);

  return ms_diff + (spec_r + spec_trt) * (0.28 + 0.72 * ao) + trans_tt * (0.35 + 0.65 * ao);
}

// --- 4. Full Scene Composite Entry Points (`ColorHdr` + `Vis64` + `DepthBuf` + AOVs!) ---
struct SceneHairOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@vertex
fn vs_hair_scene(@builtin(vertex_index) vid: u32) -> HairVertex {
  return build_hair_vertex(vid, false);
}

@fragment
fn fs_hair_scene(in: HairVertex) -> SceneHairOut {
  if frame.cold.x == LOFT_NONCE { discard; }

  let t_dir = hd_unit_or(in.tangent, vec3<f32>(0.0, -1.0, 0.0));
  let b_dir = hd_unit_or(in.binormal, vec3<f32>(1.0, 0.0, 0.0));
  let f_n = hd_unit_or(in.face_n, vec3<f32>(0.0, 0.0, 1.0));
  let v_dir = hd_unit_or(frame.eye.xyz - in.world_pos, vec3<f32>(0.0, 0.0, 1.0));

  // Reconstruct true 3D cylindrical fiber normal across ribbon width `u in [-1, 1]`!
  let u = clamp(in.strand_uv.x, -0.98, 0.98);
  let s_tip = clamp(in.strand_uv.y, 0.0, 1.0);
  let cyl_z = sqrt(max(1.0 - u * u, 0.04));
  let n_cyl = hd_unit_or(f_n * cyl_z + b_dir * u, f_n);

  let vis_tag = vec2<u32>(0xfd000000u | (in.strand_id & 0x00ffffffu), 0u);

  // AOV support for `loft-tools` Clay Matcap (`normal`) and `albedo` inspection!
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return SceneHairOut(vec4<f32>(n_cyl * 0.5 + 0.5, 1.0), vis_tag);
  }

  // Per-strand melanin / pheomelanin variation:
  // Deep Espresso-Mahogany -> Rich Burnished Chestnut -> Warm Golden-Auburn highlights!
  let mel = in.mel_seed;
  let root_grad = mix(0.62, 1.12, hd_sstep(0.0, 0.55, s_tip));
  let base_espresso = vec3<f32>(0.036, 0.015, 0.008);
  let base_chestnut = vec3<f32>(0.105, 0.042, 0.018);
  let base_auburn = vec3<f32>(0.185, 0.072, 0.024);
  var albedo = mix(base_espresso, base_chestnut, hd_sstep(0.08, 0.72, mel));
  albedo = mix(albedo, base_auburn, hd_sstep(0.72, 0.98, mel) * 0.75);
  albedo = albedo * root_grad;

  // Saturated warm auburn-bronze TRT secondary reflection & backlit copper-amber TT transmission!
  let trt_tint = mix(vec3<f32>(0.36, 0.14, 0.048), vec3<f32>(0.72, 0.30, 0.095), mel) * (0.78 + 0.35 * s_tip);
  let tt_tint = mix(vec3<f32>(0.52, 0.20, 0.065), vec3<f32>(0.95, 0.44, 0.135), mel);

  // Subtle ribbon-edge cylindrical micro-occlusion makes individual overlapping strands crisp!
  let cyl_ao = 0.76 + 0.24 * cyl_z;
  let ao = clamp(in.self_ao * cyl_ao, 0.16, 1.0);

  if aov_mode == 2u {
    return SceneHairOut(vec4<f32>(albedo * ao, 1.0), vis_tag);
  }

  // 3-Point Cinema Chiaroscuro Studio Lighting (exact match to `scenes/hair_groom_demo.loft`!)
  // 1. Warm Rembrandt Golden Key (casts 2048px soft PCF shadows!)
  let key_dir = hd_unit_or(frame.sun.xyz, normalize(vec3<f32>(0.62, 0.56, 0.55)));
  let shadow = hair_pcf_shadow(in.world_pos, n_cyl, in.clip.xy);
  // Hair self-shadows softly (prevent overly harsh black polka-dots by blending soft transmittance floor 0.24)
  let sh_soft = mix(0.24, 1.0, shadow);
  let key_col = vec3<f32>(3.65, 2.95, 2.25) * sh_soft;
  var c = marschner_eval(t_dir, n_cyl, v_dir, key_dir, albedo, trt_tint, tt_tint, s_tip, ao) * key_col;

  // 2. Cool Crisp Silver-Azure Backlit Rim Light (makes R sheen & TT translucent silhouette blaze!)
  let rim_dir = normalize(vec3<f32>(-0.58, 0.44, -0.68));
  let rim_col = vec3<f32>(3.25, 3.85, 5.15);
  c += marschner_eval(t_dir, n_cyl, v_dir, rim_dir, albedo, trt_tint, tt_tint, s_tip, ao) * rim_col;

  // 3. Soft Studio Slate Fill (keeps shadow-side waves sculptural & readable)
  let fill_dir = normalize(vec3<f32>(-0.72, 0.18, 0.66));
  let fill_col = vec3<f32>(0.68, 0.80, 1.08);
  c += marschner_eval(t_dir, n_cyl, v_dir, fill_dir, albedo, trt_tint * 0.5, tt_tint * 0.3, s_tip, ao) * fill_col;

  // 4. Studio Hemisphere Ambient
  let hemi = 0.5 + 0.5 * n_cyl.y;
  let env_amb = mix(vec3<f32>(0.014, 0.016, 0.022), vec3<f32>(0.048, 0.056, 0.072), hemi);
  c += albedo * env_amb * (0.85 * ao);

  return SceneHairOut(vec4<f32>(max(c, vec3<f32>(0.0)), 1.0), vis_tag);
}

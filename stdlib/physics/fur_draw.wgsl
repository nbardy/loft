// High-Density Procedural Lank Shaggy Cave-Fur Multiplier + Marschner/Anisotropic Mossy-Pelt Shader.
// Loft prepends `stdlib/core/prelude.wgsl`.
// Pulls 9,216 procedural shaggy fur strands (256 simulated guides x 36 children/guide x 10 Catmull-Rom
// segments x 6 verts = 552,960 vertices / 184,320 triangles) directly in `vs_fur_scene` / `vs_fur_shadow`!
// Tuned for the ~1.55m SKINNY, HUNCHED, SPINDLY Cave-Creature Golem:
//   - Long, lank, stringy, tangled cave-dweller hair & damp mossy fur draping off gaunt bones & spindly limbs
//   - Strong wet-matted pointed tuft clumping + 12% wild wispy stray tendrils
//   - Distance-gated inter-guide neighbor blending (zero bridging between spindly arms & ribcage!)
//   - Subterranean Cave Lighting (exact match to `scenes/hairy_golem.loft`):
//       * Cool pale-cyan overhead cave-fissure skylight (`sun`, 2048px soft Vogel-disk PCF shadows!)
//       * Blazing pale-cyan backlit cave-shaft rim lighting making dangling fringes & C-spine mane glow!
//       * Warm bioluminescent amber-fungus under-bounce kissing the hanging forearm & beard tips!
//       * Local pale-amber bioluminescent glow from the large expressive cave-dweller eyes!
//   - Full `ColorHdr` + `Vis64` + `DepthBuf` hardware Z-test + `aov_mode` (`normal`, `albedo`, `beauty`)!

struct FurGuideNode {
  pos: vec4<f32>,       // xyz = world position, w = segment rest length
  prev: vec4<f32>,      // xyz = previous world position, w = sim_time + 1.0
  tangent: vec4<f32>,   // xyz = smooth unit root->tip tangent, w = self-occlusion AO
  tuft_info: vec4<f32>, // x = s in [0, 1], y = global guide id (0..255), z = body_zone (0..5), w = moss_weight [0, 1]
}

@group(1) @binding(0) var<storage, read> FurGuideNodes: array<FurGuideNode>;
@group(3) @binding(0) var shadow_tex: texture_depth_2d;
@group(3) @binding(1) var shadow_smp: sampler_comparison;

const FUR_PI: f32 = 3.14159265359;
const FUR_TAU: f32 = 6.28318530718;
const NUM_GUIDES: u32 = 256u;
const VERTS_PER_GUIDE: u32 = 12u;
const CHILDREN_PER_GUIDE: u32 = 36u;
const SEGS_PER_STRAND: u32 = 10u;
const VERTS_PER_CHILD: u32 = 60u;    // 10 segments * 6 vertices
const TOTAL_FUR_STRANDS: u32 = 9216u; // 256 * 36

fn fd_unit_or(v: vec3<f32>, fb: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fb, v * inverseSqrt(max(l2, 1e-20)), l2 > 1e-12);
}

fn fd_hash(n: u32) -> f32 {
  var x = n * 747796405u + 2891336453u;
  x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
  x = (x >> 22u) ^ x;
  return f32(x & 0x00ffffffu) / 16777216.0;
}

fn fd_sstep(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

struct FurSplineSample {
  pos: vec3<f32>,
  tang: vec3<f32>,
  ao: f32,
  zone: f32,
  moss: f32,
}

fn sample_fur_spline(guide_id: u32, s_in: f32) -> FurSplineSample {
  let base = guide_id * VERTS_PER_GUIDE;
  let s = clamp(s_in, 0.0, 1.0);
  let fidx = s * f32(VERTS_PER_GUIDE - 1u);
  let i1 = min(u32(floor(fidx)), VERTS_PER_GUIDE - 2u);
  let u = clamp(fidx - f32(i1), 0.0, 1.0);

  let i0 = select(i1 - 1u, 0u, i1 == 0u);
  let i2 = min(i1 + 1u, VERTS_PER_GUIDE - 1u);
  let i3 = min(i1 + 2u, VERTS_PER_GUIDE - 1u);

  let n0 = FurGuideNodes[base + i0];
  let n1 = FurGuideNodes[base + i1];
  let n2 = FurGuideNodes[base + i2];
  let n3 = FurGuideNodes[base + i3];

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

  let dpos = 0.5 * (
    (-p0 + p2)
    + (4.0 * p0 - 10.0 * p1 + 8.0 * p2 - 2.0 * p3) * u
    + (-3.0 * p0 + 9.0 * p1 - 9.0 * p2 + 3.0 * p3) * u2
  );
  let t_sim = fd_unit_or(mix(n1.tangent.xyz, n2.tangent.xyz, u), vec3<f32>(0.0, -1.0, 0.0));
  let tang = fd_unit_or(mix(t_sim, fd_unit_or(dpos, t_sim), 0.65), t_sim);
  let ao = mix(n1.tangent.w, n2.tangent.w, u);
  return FurSplineSample(pos, tang, ao, n1.tuft_info.z, n1.tuft_info.w);
}

// Keep displaced child shaggy hair cleanly outside the large luminous pale-amber eyes & above wet rock!
fn fur_child_guard(p_in: vec3<f32>, zone: f32, t: f32) -> vec3<f32> {
  var p = p_in;
  if zone < 0.5 {
    let b = 0.5 - 0.5 * cos(t * 1.15);
    let pivot = vec3<f32>(0.0, 1.24 + 0.018 * 1.10 * b, 0.28 + 0.012 * b);
    let yaw = 0.28 * sin(t * 0.52 - 0.35) + 0.055 * sin(t * 1.18 + 0.60);
    let pitch = -0.055 * sin(t * 0.44 + 0.80) + 0.022 * sin(t * 1.05);
    let roll = 0.085 * sin(t * 0.48 + 0.40);

    let r1 = loft_rot_y(p - pivot, -yaw);
    let r2 = loft_rot_x(r1, -pitch);
    var pl = loft_rot_z(r2, -roll);

    // Protect carved cave-dweller eye sockets so BOTH luminous pale-amber slit eyes peer cleanly through the brow!
    let c_eye = vec3<f32>(0.0, 0.022, 0.098);
    let r_eye = vec3<f32>(0.076, 0.036, 0.044);
    let qe = (pl - c_eye) / r_eye;
    let qel = length(qe);
    if qel < 1.0 && qel > 1e-5 {
      let sx = select(-1.0, 1.0, pl.x >= 0.0);
      let q_out = fd_unit_or(vec3<f32>(qe.x + sx * 0.55, qe.y * 0.7, qe.z * 0.4), vec3<f32>(sx, 0.3, 0.1));
      pl = c_eye + q_out * r_eye;
    }

    let w1 = loft_rot_z(pl, roll);
    let w2 = loft_rot_x(w1, pitch);
    p = pivot + loft_rot_y(w2, yaw);
  }
  p.y = max(p.y, 0.014);
  return p;
}

struct FurVertex {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) tangent: vec3<f32>,
  @location(2) binormal: vec3<f32>,
  @location(3) face_n: vec3<f32>,
  @location(4) strand_uv: vec2<f32>, // x = across ribbon [-1, 1], y = root->tip s in [0, 1]
  @location(5) self_ao: f32,
  @location(6) moss_w: f32,
  @location(7) @interpolate(flat) strand_id: u32,
  @location(8) @interpolate(flat) pelt_seed: f32,
}

fn degen_fur_v() -> FurVertex {
  return FurVertex(
    vec4<f32>(0.0, 0.0, 2.0, 1.0),
    vec3<f32>(0.0),
    vec3<f32>(0.0, -1.0, 0.0),
    vec3<f32>(1.0, 0.0, 0.0),
    vec3<f32>(0.0, 0.0, 1.0),
    vec2<f32>(0.0),
    1.0,
    0.0,
    0u,
    0.5,
  );
}

fn build_fur_vertex(vid: u32, is_shadow: bool) -> FurVertex {
  if arrayLength(&FurGuideNodes) < NUM_GUIDES * VERTS_PER_GUIDE {
    return degen_fur_v();
  }
  let strand_id = vid / VERTS_PER_CHILD;
  if strand_id >= TOTAL_FUR_STRANDS {
    return degen_fur_v();
  }
  let local_v = vid - strand_id * VERTS_PER_CHILD;
  let seg_id = local_v / 6u;
  let corner = local_v - seg_id * 6u;

  let is_next = (corner == 2u || corner == 4u || corner == 5u);
  let side_sign = select(-1.0, 1.0, corner == 1u || corner == 2u || corner == 4u);
  let v_step = seg_id + select(0u, 1u, is_next);
  let s_raw = f32(v_step) / f32(SEGS_PER_STRAND);

  let guide_id = strand_id / CHILDREN_PER_GUIDE;
  let child_idx = strand_id - guide_id * CHILDREN_PER_GUIDE;

  // Deterministic per-child hashes for lank stringy clumping, ragged length, tangled curl & flyaways!
  let h0 = fd_hash(strand_id * 19u + 7u);
  let h1 = fd_hash(strand_id * 37u + 13u);
  let h2 = fd_hash(strand_id * 71u + 23u);
  let h3 = fd_hash(strand_id * 107u + 41u);
  let is_flyaway = h3 > 0.88; // 12% wild wispy stray cave-hair tendrils!

  let len_scale = select(mix(0.64, 1.00, h2), mix(0.76, 1.08, h2), is_flyaway);
  let s_eval = clamp(s_raw * len_scale, 0.0, 1.0);

  // Smooth Catmull-Rom guide + tight distance-gated same-zone neighbor blend (zero bridging across skinny limbs!)
  let sp = sample_fur_spline(guide_id, s_eval);
  let nb_guide = select(guide_id + 1u, guide_id - 1u, (guide_id & 1u) != 0u || guide_id + 1u >= NUM_GUIDES);
  let root_a = FurGuideNodes[guide_id * VERTS_PER_GUIDE].pos.xyz;
  let root_b = FurGuideNodes[nb_guide * VERTS_PER_GUIDE].pos.xyz;
  let sp_nb = sample_fur_spline(nb_guide, s_eval);
  let can_blend = abs(sp.zone - sp_nb.zone) < 0.5 && length(root_a - root_b) < 0.22;
  let nb_w = select(0.0, 0.26 * h0 * (1.0 - 0.65 * s_raw), can_blend);

  let p_base = mix(sp.pos, sp_nb.pos, nb_w);
  let t_base = fd_unit_or(mix(sp.tang, sp_nb.tang, nb_w), sp.tang);
  let moss_interp = mix(sp.moss, sp_nb.moss, nb_w);

  // True Parallel-Transported Bishop Frame (zero-torsion fiber bundle connection from root -> tip!).
  let root_t = fd_unit_or(FurGuideNodes[guide_id * VERTS_PER_GUIDE].tangent.xyz, vec3<f32>(0.0, -1.0, 0.0));
  let init_ref = select(vec3<f32>(0.0, 0.0, 1.0), vec3<f32>(1.0, 0.0, 0.0), abs(root_t.z) > 0.85);
  var ax_u = fd_unit_or(cross(init_ref, root_t), vec3<f32>(1.0, 0.0, 0.0));
  var prev_t = root_t;
  let f_step = clamp(s_eval * f32(VERTS_PER_GUIDE - 1u), 0.0, f32(VERTS_PER_GUIDE - 1u));
  let max_j = min(u32(ceil(f_step)), VERTS_PER_GUIDE - 1u);
  for (var j = 1u; j <= max_j; j++) {
    let cur_t = select(
      fd_unit_or(FurGuideNodes[guide_id * VERTS_PER_GUIDE + j].tangent.xyz, prev_t),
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
    ax_u = fd_unit_or(ax_u - cur_t * dot(ax_u, cur_t), ax_u);
    prev_t = cur_t;
  }
  let ax_v = cross(t_base, ax_u);

  // Tight golden-angle disk root spread tuned to the gaunt ~1.55m spindly frame (dense coverage, zero bloat!)
  let disk_r = sqrt((f32(child_idx) + 0.5) / f32(CHILDREN_PER_GUIDE));
  let disk_ang = f32(child_idx) * 2.39996323 + fd_hash(guide_id * 13u + 5u) * FUR_TAU;
  let is_head = sp.zone < 0.5;
  let is_dorsal = sp.zone > 0.5 && sp.zone < 1.5;
  let is_limb = sp.zone > 2.5 && sp.zone < 3.5 || sp.zone > 4.5;
  let clump_rad = select(select(select(0.054, 0.040, is_limb), 0.062, is_dorsal), 0.024, is_head);
  let root_off_u = cos(disk_ang) * disk_r * clump_rad;
  let root_off_v = sin(disk_ang) * disk_r * clump_rad;

  // Strong damp/matted cave-dweller stringy clumping (locks gather sharply into lank pointed damp tendrils!)
  let clump_tight = select(
    mix(1.0, 0.10, pow(s_raw, 0.72)) * (1.0 - 0.48 * fd_sstep(0.74, 1.0, s_raw)),
    mix(1.0, 1.56, fd_sstep(0.10, 0.92, s_raw)),
    is_flyaway,
  );

  // Smooth sub-Nyquist damp cave-dweller waves (zero sawtooth kinks across 10 Catmull-Rom segments!)
  let g_phase = fd_hash(guide_id * 43u + 17u) * FUR_TAU;
  let wave_env = fd_sstep(0.08, 0.38, s_raw);
  let macro_ang = s_raw * 4.6 + g_phase;
  let micro_ang = s_raw * (5.8 + 2.8 * h1) + h0 * FUR_TAU;
  let scale_sz = select(select(1.0, 0.78, is_limb), 0.58, is_head);
  let macro_amp = select(0.010, 0.016, is_flyaway) * scale_sz * wave_env;
  let micro_amp = select(0.0028, 0.0062, is_flyaway) * scale_sz * wave_env;

  let off_u = root_off_u * clump_tight + cos(macro_ang) * macro_amp + cos(micro_ang) * micro_amp;
  let off_v = root_off_v * clump_tight + sin(macro_ang) * macro_amp + sin(micro_ang) * micro_amp;

  let d_macro = 4.6 * macro_amp;
  let d_micro = (5.8 + 2.8 * h1) * micro_amp;
  let t_curl = fd_unit_or(
    t_base
      + ax_u * (-sin(macro_ang) * d_macro - sin(micro_ang) * d_micro) * 0.80
      + ax_v * (cos(macro_ang) * d_macro + cos(micro_ang) * d_micro) * 0.80,
    t_base,
  );

  // Gently embed root 6mm into the cave-creature's skin so strands grow organically instead of chopped floating ends!
  let root_embed = -t_base * (0.006 * (1.0 - fd_sstep(0.0, 0.14, s_raw)));
  var p_world = p_base + ax_u * off_u + ax_v * off_v + root_embed;
  p_world = fur_child_guard(p_world, sp.zone, frame.eye.w);

  // Camera/light-facing ribbon binormal & sleek organic tapered fur blades (pointed root emerge + tip!)
  let view_dir = select(
    fd_unit_or(frame.eye.xyz - p_world, vec3<f32>(0.0, 0.0, 1.0)),
    fd_unit_or(frame.sun.xyz, vec3<f32>(0.36, 0.84, 0.41)),
    is_shadow,
  );
  let binorm = fd_unit_or(cross(t_curl, view_dir), ax_u);
  let face_n = fd_unit_or(cross(binorm, t_curl), view_dir);

  let root_w = select(select(select(0.0040, 0.0034, is_limb), 0.0044, is_dorsal), 0.0024, is_head);
  let tip_w = select(0.00050, 0.00038, is_head);
  let root_taper = mix(0.14, 1.0, fd_sstep(0.0, 0.16, s_raw));
  let base_half_w = mix(root_w, tip_w, pow(s_raw, 1.18)) * root_taper * select(1.0, 0.58, is_flyaway);
  let cam_dist = length(frame.eye.xyz - p_world);
  let min_aa_w = select(cam_dist * 0.00052 * root_taper * (1.0 - 0.62 * fd_sstep(0.76, 1.0, s_raw)), 0.0012 * root_taper, is_shadow);
  let half_w = max(base_half_w, min_aa_w);

  let p_rib = p_world + binorm * (side_sign * half_w);
  let clip = frame.view_proj * vec4<f32>(p_rib, 1.0);

  let clump_ao = mix(0.76, 1.06, disk_r) * select(1.0, 1.10, is_flyaway);
  let self_ao = clamp(sp.ao * clump_ao, 0.16, 1.0);
  let child_moss = clamp(moss_interp * mix(0.45, 1.25, disk_r) * mix(0.65, 1.15, h1), 0.0, 1.0);

  return FurVertex(
    clip,
    p_rib,
    t_curl,
    binorm,
    face_n,
    vec2<f32>(side_sign, s_raw),
    self_ao,
    child_moss,
    strand_id,
    h3,
  );
}

// --- 1. Real 2048px Shadow-Map Caster Entry Points (writes directly into `ShadowMap`!) ---
@vertex
fn vs_fur_shadow(@builtin(vertex_index) vid: u32) -> FurVertex {
  return build_fur_vertex(vid, true);
}

@fragment
fn fs_fur_shadow(in: FurVertex) {
  if frame.cold.x == LOFT_NONCE { discard; }
}

// --- 2. 2048px Soft Vogel-Disk PCF Shadow Sampler ---
fn fur_pcf_shadow(p: vec3<f32>, n: vec3<f32>, px: vec2<f32>) -> f32 {
  if frame.cold.z == 0u { return 1.0; }
  let sun_dir = fd_unit_or(frame.sun.xyz, normalize(vec3<f32>(0.36, 0.84, 0.41)));
  let nl = clamp(abs(dot(n, sun_dir)), 0.0, 1.0);
  let bias = frame.sun.w * mix(0.85, 1.65, 1.0 - nl);
  let q = frame.light_vp * vec4<f32>(p + n * bias, 1.0);
  let uv = vec2<f32>(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5);
  if any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0)) || q.z > 1.0 || q.z < 0.0 {
    return 1.0;
  }
  let texel = 1.0 / f32(textureDimensions(shadow_tex).x);
  let radius = 2.6 * texel;
  let depth = q.z - 0.00034;
  let ign = fract(52.9829189 * fract(dot(px, vec2<f32>(0.06711056, 0.00583715))));
  let ang0 = ign * FUR_TAU;
  var s = 0.0;
  for (var i = 0u; i < 8u; i = i + 1u) {
    let r = sqrt((f32(i) + 0.5) * 0.125) * radius;
    let th = f32(i) * 2.39996323 + ang0;
    s += textureSampleCompareLevel(shadow_tex, shadow_smp, uv + vec2<f32>(cos(th), sin(th)) * r, depth);
  }
  return s * 0.125;
}

// --- 3. Damp Cave-Pelt + Lichen/Moss Marschner / Anisotropic Dual-Lobe Fur BSDF ---
fn fur_fresnel(cos_t: f32) -> f32 {
  let x = clamp(1.0 - clamp(cos_t, 0.0, 1.0), 0.0, 1.0);
  let x2 = x * x;
  return 0.048 + 0.952 * (x2 * x2 * x);
}

fn fur_gaussian(x: f32, beta: f32) -> f32 {
  let inv_b = 1.0 / max(beta, 0.02);
  let u = x * inv_b;
  return exp(-0.5 * u * u);
}

fn fur_marschner_eval(
  t_dir: vec3<f32>,
  n_cyl: vec3<f32>,
  v_dir: vec3<f32>,
  l_dir: vec3<f32>,
  albedo: vec3<f32>,
  trt_tint: vec3<f32>,
  tt_tint: vec3<f32>,
  s_tip: f32,
  ao: f32,
  moss_amt: f32,
) -> vec3<f32> {
  let sin_ti = clamp(dot(t_dir, l_dir), -0.999, 0.999);
  let sin_tr = clamp(dot(t_dir, v_dir), -0.999, 0.999);
  let theta_i = asin(sin_ti);
  let theta_r = asin(sin_tr);
  let theta_h = 0.5 * (theta_i + theta_r);
  let theta_d = 0.5 * (theta_r - theta_i);
  let cos_td = max(cos(theta_d), 0.12);

  let l_perp = fd_unit_or(l_dir - t_dir * sin_ti, n_cyl);
  let v_perp = fd_unit_or(v_dir - t_dir * sin_tr, n_cyl);
  let cos_phi = clamp(dot(l_perp, v_perp), -1.0, 1.0);
  let cos_half_phi = sqrt(max(0.5 + 0.5 * cos_phi, 0.0));
  let sin_tl = sqrt(max(1.0 - sin_ti * sin_ti, 0.0));

  // Energy-conserving damp cave-pelt Marschner lobes (deep wet charcoal-peat & moss, zero whiteout!).
  let m_r = fur_gaussian(theta_h + 0.098, 0.110);
  let f_r = fur_fresnel(cos_td * cos_half_phi);
  let sheen_col = mix(vec3<f32>(0.76, 0.90, 0.96), vec3<f32>(0.55, 0.82, 0.48), moss_amt * 0.55);
  let spec_r = sheen_col * (m_r * f_r * cos_half_phi * mix(0.14, 0.08, moss_amt));

  let m_trt = fur_gaussian(theta_h - 0.148, 0.210);
  let n_trt = 0.44 + 0.56 * pow(max(cos_phi, 0.0), 2.2);
  let spec_trt = trt_tint * (m_trt * n_trt * (1.0 - f_r) * 0.10);

  let m_tt = fur_gaussian(theta_h - 0.025, 0.185);
  let fwd_az = pow(max(-cos_phi, 0.0), 3.6);
  let tip_trans = 0.32 + 0.72 * s_tip;
  let trans_tt = tt_tint * (m_tt * fwd_az * tip_trans * 0.16);

  let cyl_wrap = 0.42 + 0.58 * max(dot(n_cyl, l_dir), 0.0);
  let ms_diff = albedo * ((sin_tl * cyl_wrap) / FUR_PI) * (0.44 + 0.56 * ao);

  return ms_diff + (spec_r + spec_trt) * (0.30 + 0.70 * ao) + trans_tt * (0.38 + 0.62 * ao);
}

// --- 4. Full Scene Composite Entry Points (`ColorHdr` + `Vis64` + `DepthBuf` + AOVs!) ---
struct SceneFurOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@vertex
fn vs_fur_scene(@builtin(vertex_index) vid: u32) -> FurVertex {
  return build_fur_vertex(vid, false);
}

@fragment
fn fs_fur_scene(in: FurVertex) -> SceneFurOut {
  if frame.cold.x == LOFT_NONCE { discard; }

  let t_dir = fd_unit_or(in.tangent, vec3<f32>(0.0, -1.0, 0.0));
  let b_dir = fd_unit_or(in.binormal, vec3<f32>(1.0, 0.0, 0.0));
  let f_n = fd_unit_or(in.face_n, vec3<f32>(0.0, 0.0, 1.0));
  let v_dir = fd_unit_or(frame.eye.xyz - in.world_pos, vec3<f32>(0.0, 0.0, 1.0));

  let u = clamp(in.strand_uv.x, -0.98, 0.98);
  let s_tip = clamp(in.strand_uv.y, 0.0, 1.0);
  let cyl_z = sqrt(max(1.0 - u * u, 0.04));
  let n_cyl = fd_unit_or(f_n * cyl_z + b_dir * u, f_n);

  let vis_tag = vec2<u32>(0xfc000000u | (in.strand_id & 0x00ffffffu), 0u);

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return SceneFurOut(vec4<f32>(n_cyl * 0.5 + 0.5, 1.0), vis_tag);
  }

  // Damp Cave-Dweller Pelt + Cave-Moss Color Grading:
  // Deep wet charcoal-peat/dark-umber roots -> weathered ash-taupe / grizzled cave-silver tips!
  let seed = in.pelt_seed;
  let root_col = vec3<f32>(0.018, 0.015, 0.013);
  let mid_umber = vec3<f32>(0.064, 0.052, 0.042);
  let tip_taupe = vec3<f32>(0.140, 0.114, 0.088);
  let tip_grizzle = vec3<f32>(0.195, 0.190, 0.178);

  let tip_tone = mix(tip_taupe, tip_grizzle, fd_sstep(0.58, 0.96, seed) * 0.78);
  var albedo = mix(root_col, mid_umber, fd_sstep(0.0, 0.45, s_tip));
  albedo = mix(albedo, tip_tone, fd_sstep(0.32, 0.96, s_tip));
  albedo = albedo * mix(0.74, 1.18, seed);

  // Damp subterranean cave-moss green dusting along the hunched C-spine, crown & upper elbows!
  let moss_prof = clamp(in.moss_w * fd_sstep(0.10, 0.78, s_tip) * (0.65 + 0.35 * max(n_cyl.y, 0.0)), 0.0, 0.92);
  let moss_col = mix(vec3<f32>(0.045, 0.095, 0.036), vec3<f32>(0.078, 0.148, 0.052), fd_sstep(0.35, 0.95, s_tip));
  albedo = mix(albedo, moss_col, moss_prof);

  let trt_base = mix(vec3<f32>(0.22, 0.17, 0.115), vec3<f32>(0.40, 0.31, 0.20), seed) * (0.72 + 0.42 * s_tip);
  let trt_tint = mix(trt_base, vec3<f32>(0.15, 0.34, 0.11), moss_prof * 0.65);
  let tt_base = mix(vec3<f32>(0.34, 0.30, 0.22), vec3<f32>(0.64, 0.60, 0.48), seed);
  let tt_tint = mix(tt_base, vec3<f32>(0.32, 0.56, 0.22), moss_prof * 0.55);

  let cyl_ao = 0.74 + 0.26 * cyl_z;
  let ao = clamp(in.self_ao * cyl_ao, 0.15, 1.0);

  if aov_mode == 2u {
    return SceneFurOut(vec4<f32>(albedo * ao, 1.0), vis_tag);
  }

  // Subterranean Wet Limestone Cavern Lighting (exact match to `scenes/hairy_golem.loft`!)
  // 1. Cool Pale-Cyan Overhead Cave-Fissure Skylight (casts 2048px soft PCF shadows!)
  let key_dir = fd_unit_or(frame.sun.xyz, normalize(vec3<f32>(0.36, 0.84, 0.41)));
  let shadow = fur_pcf_shadow(in.world_pos, n_cyl, in.clip.xy);
  let sh_soft = mix(0.22, 1.0, shadow);
  let key_col = vec3<f32>(2.45, 3.35, 3.85) * sh_soft;
  var c = fur_marschner_eval(t_dir, n_cyl, v_dir, key_dir, albedo, trt_tint, tt_tint, s_tip, ao, moss_prof) * key_col;

  // 2. Dramatic Backlit Pale-Cyan Cave-Shaft Rim (carves every hanging spindly fringe out of dark rock!)
  let rim_dir = normalize(vec3<f32>(-0.48, 0.68, -0.55));
  let rim_col = vec3<f32>(3.60, 5.20, 6.20);
  c += fur_marschner_eval(t_dir, n_cyl, v_dir, rim_dir, albedo, trt_tint, tt_tint, s_tip, ao, moss_prof) * rim_col;

  // 3. Warm Bioluminescent Amber-Fungus Under-Bounce (kisses dangling forearm & beard tips in warm glow!)
  let under_dir = normalize(vec3<f32>(0.42, -0.62, 0.66));
  let under_col = vec3<f32>(1.95, 1.08, 0.32);
  c += fur_marschner_eval(t_dir, n_cyl, v_dir, under_dir, albedo, trt_tint * 0.9, tt_tint * 0.85, s_tip, ao, 0.0) * under_col;

  // 4. Cool Damp Cavern Wall Bounce Fill
  let fill_dir = normalize(vec3<f32>(-0.72, 0.12, 0.68));
  let fill_col = vec3<f32>(0.46, 0.64, 0.78);
  c += fur_marschner_eval(t_dir, n_cyl, v_dir, fill_dir, albedo, trt_tint * 0.45, tt_tint * 0.30, s_tip, ao, moss_prof) * fill_col;

  // 5. Local Bioluminescent Pale-Amber Eye Glow on overhanging wet brow & cheek strands!
  let b_now = 0.5 - 0.5 * cos(frame.eye.w * 1.15);
  let eye_pos = vec3<f32>(0.0, 1.26 + 0.020 * b_now, 0.38 + 0.012 * b_now);
  let to_eye = eye_pos - in.world_pos;
  let d_eye = length(to_eye);
  let eye_att = 1.0 / (1.0 + d_eye * d_eye * 42.0);
  if eye_att > 0.02 {
    let l_eye = fd_unit_or(to_eye, vec3<f32>(0.0, 0.0, 1.0));
    let eye_glow = vec3<f32>(0.85, 0.52, 0.14) * eye_att;
    c += fur_marschner_eval(t_dir, n_cyl, v_dir, l_eye, albedo, trt_tint, tt_tint, s_tip, ao, 0.0) * eye_glow;
  }

  // 6. Subterranean Cavern Hemisphere Ambient (cool cyan skylight above, warm bioluminescent mist below!)
  let hemi = 0.5 + 0.5 * n_cyl.y;
  let env_amb = mix(vec3<f32>(0.032, 0.020, 0.010), vec3<f32>(0.048, 0.082, 0.105), hemi);
  c += albedo * env_amb * (2.4 * ao);

  return SceneFurOut(vec4<f32>(max(c, vec3<f32>(0.0)), 1.0), vis_tag);
}

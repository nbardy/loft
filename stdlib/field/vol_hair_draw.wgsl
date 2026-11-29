// Bishop-Parallel-Transported Catmull-Rom Child Hair Expander & Marschner R/TRT/TT Dual-Lobe Renderer!
// Expands 64 VolField-collided guides -> 1,280 silky Catmull-Rom child strands (20 children/guide x 22 smooth segs = 168,960 verts)!
// Zero gimbal-flip bowtie kinks, smooth cubic curvature, cylindrical normal perturbation, 2048px shadows, and crisp Normal AOV!

struct VolHairNode {
  pos: vec4<f32>,
  prev: vec4<f32>,
  tangent: vec4<f32>,
  bishop_u: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> VolHairNodes: array<VolHairNode>;

const H_GUIDES: u32 = 64u;
const H_VERTS: u32 = 12u;
const H_SEGS: u32 = 22u;
const H_CHILDREN: u32 = 20u;
const H_TOTAL_STRANDS: u32 = H_GUIDES * H_CHILDREN; // 1,280 child strands!
const VERTS_PER_CHILD: u32 = H_SEGS * 6u;           // 132 verts/child -> 168,960 total verts!

struct VolHairVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) tangent: vec3<f32>,
  @location(2) binormal: vec3<f32>,
  @location(3) face_n: vec3<f32>,
  @location(4) uv: vec2<f32>,          // x = side [-1..1], y = s [0..1]
  @location(5) shade_info: vec2<f32>,  // x = child_hue_var, y = clump_ao
}

struct VolHairFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

fn vhd_hash(n: u32) -> f32 {
  var x = n * 747796405u + 2891336453u;
  x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
  x = (x >> 22u) ^ x;
  return f32(x & 0xffffffu) / 16777216.0;
}

fn vhd_unit(v: vec3<f32>, fb: vec3<f32>) -> vec3<f32> {
  let l = length(v);
  return select(fb, v / l, l > 1e-5);
}

fn vhd_catmull(p0: vec3<f32>, p1: vec3<f32>, p2: vec3<f32>, p3: vec3<f32>, u: f32) -> vec3<f32> {
  let u2 = u * u;
  let u3 = u2 * u;
  return 0.5 * (
    (2.0 * p1)
    + (-p0 + p2) * u
    + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2
    + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3
  );
}

fn vhd_catmull_tan(p0: vec3<f32>, p1: vec3<f32>, p2: vec3<f32>, p3: vec3<f32>, u: f32) -> vec3<f32> {
  let u2 = u * u;
  return 0.5 * (
    (-p0 + p2)
    + 2.0 * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u
    + 3.0 * (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u2
  );
}

fn build_vol_hair_vert(vid: u32, is_shadow: bool) -> VolHairVert {
  let child_global = vid / VERTS_PER_CHILD;
  if child_global >= H_TOTAL_STRANDS || arrayLength(&VolHairNodes) < H_GUIDES * H_VERTS {
    return VolHairVert(
      vec4<f32>(0.0, 0.0, 2.0, 1.0),
      vec3<f32>(0.0),
      vec3<f32>(0.0, -1.0, 0.0),
      vec3<f32>(1.0, 0.0, 0.0),
      vec3<f32>(0.0, 0.0, 1.0),
      vec2<f32>(0.0),
      vec2<f32>(0.5, 1.0),
    );
  }

  let guide_id = child_global / H_CHILDREN;
  let child_id = child_global - guide_id * H_CHILDREN;
  let rem = vid - child_global * VERTS_PER_CHILD;
  let seg = rem / 6u;
  let corner = rem - seg * 6u;

  let is_next = (corner == 2u || corner == 4u || corner == 5u);
  let side_sign = select(-1.0, 1.0, corner == 1u || corner == 2u || corner == 4u);
  let step_i = seg + select(0u, 1u, is_next);
  let s = f32(step_i) / f32(H_SEGS);

  // Smooth Catmull-Rom spline evaluation across the 12 guide nodes + linearly blended Bishop frame!
  let gf = clamp(s * f32(H_VERTS - 1u), 0.0, f32(H_VERTS - 1u) - 1e-4);
  let i1 = u32(floor(gf));
  let u = gf - f32(i1);
  let i0 = select(i1 - 1u, 0u, i1 == 0u);
  let i2 = min(i1 + 1u, H_VERTS - 1u);
  let i3 = min(i1 + 2u, H_VERTS - 1u);

  let base_g = guide_id * H_VERTS;
  let n0 = VolHairNodes[base_g + i0];
  let n1 = VolHairNodes[base_g + i1];
  let n2 = VolHairNodes[base_g + i2];
  let n3 = VolHairNodes[base_g + i3];

  let p_center = vhd_catmull(n0.pos.xyz, n1.pos.xyz, n2.pos.xyz, n3.pos.xyz, u);
  let tang = vhd_unit(vhd_catmull_tan(n0.pos.xyz, n1.pos.xyz, n2.pos.xyz, n3.pos.xyz, u), n1.tangent.xyz);
  let u_raw = mix(n1.bishop_u.xyz, n2.bishop_u.xyz, u);
  let ax_u = vhd_unit(u_raw - tang * dot(u_raw, tang), vec3<f32>(1.0, 0.0, 0.0));
  let ax_v = cross(tang, ax_u);

  // Deterministic spiral child placement inside the parallel-transported Bishop cross-section!
  let h1 = vhd_hash(child_global * 13u + 5u);
  let h2 = vhd_hash(child_global * 29u + 17u);
  let h3 = vhd_hash(child_global * 43u + 7u);
  let ang = f32(child_id) * 2.39996323 + n1.prev.w * 6.2831853;
  let disk_r = sqrt((f32(child_id) + 0.5) / f32(H_CHILDREN));
  let is_flyaway = (child_id >= H_CHILDREN - 2u);

  // Lock clumping profile: broad coverage at root -> sculpted tapering lock tip!
  let clump_taper = mix(1.0, 0.16, smoothstep(0.14, 0.96, s));
  let fly_boost = select(1.0, 1.38, is_flyaway);
  let base_r = n1.bishop_u.w * disk_r * clump_taper * fly_boost;

  // Silky helical wave/curl directly inside the zero-torsion Bishop frame (smooth across 22 Catmull-Rom segs!)
  let curl_amp = max(f32({{CURL}}), 0.0) * smoothstep(0.06, 0.88, s) * mix(0.65, 1.30, h1);
  let curl_phase = s * 6.2831853 + h2 * 6.2831853;
  let off_u = cos(ang) * base_r + cos(curl_phase) * curl_amp;
  let off_v = sin(ang) * base_r + sin(curl_phase) * curl_amp;
  let p_world = p_center + ax_u * off_u + ax_v * off_v;

  let t_curl = vhd_unit(tang + (-ax_u * sin(curl_phase) + ax_v * cos(curl_phase)) * (curl_amp * 2.8), tang);

  let view_dir = select(
    vhd_unit(frame.eye.xyz - p_world, vec3<f32>(0.0, 0.0, 1.0)),
    vhd_unit(frame.sun.xyz, vec3<f32>(0.6, 0.6, 0.5)),
    is_shadow,
  );
  let binorm = vhd_unit(cross(t_curl, view_dir), ax_u);
  let face_n = vhd_unit(cross(binorm, t_curl), view_dir);

  let w_param = max(f32({{WIDTH}}), 0.0014);
  let root_taper = mix(0.35, 1.0, smoothstep(0.0, 0.10, s));
  let tip_taper = 1.0 - 0.86 * (s * s);
  let cam_dist = length(frame.eye.xyz - p_world);
  let min_aa = select(cam_dist * 0.00058 * tip_taper, 0.0013 * tip_taper, is_shadow);
  let half_w = max(w_param * root_taper * tip_taper * select(1.0, 0.62, is_flyaway), min_aa);

  let p_rib = p_world + binorm * (side_sign * half_w);
  let clip = frame.view_proj * vec4<f32>(p_rib, 1.0);
  let clump_ao = mix(0.62, 1.04, disk_r) * mix(0.45, 1.0, smoothstep(0.0, 0.45, s));

  return VolHairVert(clip, p_rib, t_curl, binorm, face_n, vec2<f32>(side_sign, s), vec2<f32>(h3, clamp(clump_ao, 0.24, 1.0)));
}

@vertex
fn vs_vol_hair_shadow(@builtin(vertex_index) vid: u32) -> VolHairVert {
  return build_vol_hair_vert(vid, true);
}

@fragment
fn fs_vol_hair_shadow(in: VolHairVert) {
  if frame.cold.x == LOFT_NONCE {
    discard;
  }
}

@vertex
fn vs_vol_hair(@builtin(vertex_index) vid: u32) -> VolHairVert {
  return build_vol_hair_vert(vid, false);
}

@fragment
fn fs_vol_hair(in: VolHairVert) -> VolHairFragOut {
  let tang = vhd_unit(in.tangent, vec3<f32>(0.0, -1.0, 0.0));
  let binorm = vhd_unit(in.binormal, vec3<f32>(1.0, 0.0, 0.0));
  let face_n = vhd_unit(in.face_n, vec3<f32>(0.0, 0.0, 1.0));

  let side = clamp(in.uv.x, -1.0, 1.0);
  let cyl_z = sqrt(max(1.0 - side * side * 0.85, 0.15));
  let n = vhd_unit(face_n * cyl_z + binorm * (side * 0.92), face_n);

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return VolHairFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770003u, 0u));
  }

  let sun = vhd_unit(frame.sun.xyz, normalize(vec3<f32>(0.6, 0.65, 0.45)));
  let view = vhd_unit(frame.eye.xyz - in.world_pos, vec3<f32>(0.0, 0.0, 1.0));
  let s = clamp(in.uv.y, 0.0, 1.0);
  let hue_v = in.shade_info.x;
  let self_ao = in.shade_info.y;

  let root_col = vec3<f32>(f32({{ROOT_R}}), f32({{ROOT_G}}), f32({{ROOT_B}}));
  let tip_col = vec3<f32>(f32({{TIP_R}}), f32({{TIP_G}}), f32({{TIP_B}}));
  let melanin_var = mix(0.80, 1.18, hue_v);
  let hair_col = mix(root_col, tip_col, smoothstep(0.18, 0.94, s)) * melanin_var;

  // Balanced Marschner R (primary) + TRT (colored secondary) + TT (backlit glow) with zero white blowout!
  let h = vhd_unit(sun + view, face_n);
  let t_r = vhd_unit(tang - n * 0.07, tang);
  let t_trt = vhd_unit(tang + n * 0.11, tang);

  let th_r = dot(t_r, h);
  let sin_r = sqrt(max(1.0 - th_r * th_r, 1e-5));
  let spec_r = pow(sin_r, 96.0) * 0.34;

  let th_trt = dot(t_trt, h);
  let sin_trt = sqrt(max(1.0 - th_trt * th_trt, 1e-5));
  let spec_trt = pow(sin_trt, 28.0) * 0.42;

  let tl = dot(tang, sun);
  let sin_tl = sqrt(max(1.0 - tl * tl, 0.0));
  let wrap_nl = max(dot(n, sun) * 0.68 + 0.32, 0.0) * (0.42 + 0.58 * sin_tl);

  let back_dot = max(dot(-sun, view), 0.0);
  let tt_glow = pow(max(back_dot, 1e-5), 4.0) * (0.30 + 0.70 * s) * 0.42;

  let key_c = vec3<f32>(1.82, 1.56, 1.24) * wrap_nl;
  let sky_c = vec3<f32>(0.22, 0.32, 0.50) * ((0.5 + 0.5 * n.y) * 0.48 * self_ao);
  let bnc_c = vec3<f32>(0.30, 0.18, 0.12) * (0.24 * self_ao);

  let col = hair_col * (key_c + sky_c + bnc_c + vec3<f32>(tt_glow))
          + vec3<f32>(1.0, 0.94, 0.85) * (spec_r * self_ao)
          + (hair_col * 1.35 + vec3<f32>(0.08, 0.05, 0.03)) * (spec_trt * self_ao);

  return VolHairFragOut(vec4<f32>(max(col, vec3<f32>(0.0)), 1.0), vec2<u32>(0x77770003u, 0u));
}

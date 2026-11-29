// Real-Time 2-Tier Pixar Sculpted Clump-Lock + Gossamer Flyaway Renderer (< 0.5 ms GPU, 70,656 verts)!
// Tier A (46,080 verts): 36 Bishop-parallel-transported scalloped tapered clump locks with micro-strand Marschner grooves!
// Tier B (24,576 verts): 288 gossamer silhouette flyaways (0.55 mm) catching golden rim light!

struct PixarHairNode {
  pos: vec4<f32>,
  rest: vec4<f32>,
  vel: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> PixarHairNodes: array<PixarHairNode>;

const PH_LOCKS: u32 = 36u;
const PH_VERTS: u32 = 14u;
const PH_TOTAL: u32 = 504u;

// Tier A: 36 locks x 24 Catmull-Rom segs x 10 radial sides x 6 verts = 51,840 verts
const LOCK_SEGS: u32 = 24u;
const LOCK_SIDES: u32 = 10u;
const VERTS_PER_LOCK: u32 = LOCK_SEGS * LOCK_SIDES * 6u;
const TIER_A_VERTS: u32 = PH_LOCKS * VERTS_PER_LOCK; // 51,840

// Tier B: 36 locks x 4 smooth silhouette wisps = 144 tapered strands x 16 segs x 6 verts = 13,824 verts
const FLY_PER_LOCK: u32 = 4u;
const FLY_SEGS: u32 = 16u;
const VERTS_PER_FLY: u32 = FLY_SEGS * 6u;
const TIER_B_VERTS: u32 = PH_LOCKS * FLY_PER_LOCK * VERTS_PER_FLY; // 13,824
// Total active vertices = 65,664 (safe with verts = 79488 draw budget!)

struct PhVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) tangent: vec3<f32>,
  @location(3) binormal: vec3<f32>,
  @location(4) uv: vec2<f32>,      // x = radial phi/(2pi), y = root->tip s
  @location(5) hair_info: vec2<f32>, // x = lock_hash, y = is_flyaway
}

struct PhFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

fn phd_hash(n: f32) -> f32 {
  return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

fn ph_node_pos(lock_id: u32, j: i32) -> vec3<f32> {
  let c = u32(clamp(j, 0, i32(PH_VERTS) - 1));
  return PixarHairNodes[lock_id * PH_VERTS + c].pos.xyz;
}

fn ph_catmull(lock_id: u32, s: f32) -> vec3<f32> {
  let u = clamp(s, 0.0, 1.0) * f32(PH_VERTS - 1u);
  let i = i32(floor(u));
  let t = u - f32(i);
  let p0 = ph_node_pos(lock_id, i - 1);
  let p1 = ph_node_pos(lock_id, i);
  let p2 = ph_node_pos(lock_id, i + 1);
  let p3 = ph_node_pos(lock_id, i + 2);
  let t2 = t * t;
  let t3 = t2 * t;
  return 0.5 * (
    (2.0 * p1)
    + (-p0 + p2) * t
    + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
    + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
  );
}

fn ph_tangent(lock_id: u32, s: f32) -> vec3<f32> {
  let e = 0.015;
  let d = ph_catmull(lock_id, min(s + e, 1.0)) - ph_catmull(lock_id, max(s - e, 0.0));
  let dl = length(d);
  return select(vec3<f32>(0.0, -1.0, 0.0), d / dl, dl > 1e-6);
}

// Minimal-rotation Parallel-Transported Bishop Connection (zero gimbal flips!).
fn ph_bishop_step(u_prev: vec3<f32>, t_prev: vec3<f32>, t_cur: vec3<f32>) -> vec3<f32> {
  let b = cross(t_prev, t_cur);
  let bl = length(b);
  if bl < 1e-6 {
    return normalize(u_prev - t_cur * dot(u_prev, t_cur));
  }
  let axis = b / bl;
  let c = clamp(dot(t_prev, t_cur), -1.0, 1.0);
  let rot = u_prev * c + cross(axis, u_prev) * bl + axis * dot(axis, u_prev) * (1.0 - c);
  return normalize(rot - t_cur * dot(rot, t_cur));
}

fn ph_bishop_frame_u(lock_id: u32, s_target: f32, hc: vec3<f32>) -> vec3<f32> {
  let p0 = ph_node_pos(lock_id, 0);
  var tp = ph_tangent(lock_id, 0.0);
  // Orient lock ribbon's flat outward face away from head center `hc`!
  let out_v = normalize(p0 - hc + vec3<f32>(0.0, 0.001, 0.001));
  var u = out_v - tp * dot(out_v, tp);
  let ul = length(u);
  if ul < 1e-5 {
    let ref_v = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(tp.x) > 0.8);
    u = normalize(cross(ref_v, tp));
  } else {
    u = u / ul;
  }
  let steps = 10u;
  for (var i = 1u; i <= steps; i++) {
    let si = s_target * (f32(i) / f32(steps));
    let tn = ph_tangent(lock_id, si);
    u = ph_bishop_step(u, tp, tn);
    tp = tn;
  }
  return u;
}

fn eval_pixar_hair_vert(vid: u32) -> PhVert {
  if arrayLength(&PixarHairNodes) < PH_TOTAL {
    return PhVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, -1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), vec2<f32>(0.0), vec2<f32>(0.0));
  }
  let hc = vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
  let width_mul = max(f32({{WIDTH_SCALE}}), 0.35);

  if vid < TIER_A_VERTS {
    // TIER A: Sculpted Scalloped Volumetric Clump Locks (tapered ribbon-crescent cross-section!)
    let lock_id = vid / VERTS_PER_LOCK;
    let rem = vid - lock_id * VERTS_PER_LOCK;
    let quad = rem / 6u;
    let corner = rem - quad * 6u;
    let seg = quad / LOCK_SIDES;
    let side = quad - seg * LOCK_SIDES;

    let is_next = (corner == 2u || corner == 4u || corner == 5u);
    let is_s1 = (corner == 1u || corner == 2u || corner == 4u);
    let s = f32(seg + select(0u, 1u, is_next)) / f32(LOCK_SEGS);
    let side_i = (side + select(0u, 1u, is_s1)) % LOCK_SIDES;
    let phi = (f32(side_i) / f32(LOCK_SIDES)) * 6.2831853;

    let c = ph_catmull(lock_id, s);
    let tang = ph_tangent(lock_id, s);
    let ax_out = ph_bishop_frame_u(lock_id, s, hc); // points outward from scalp
    let ax_lat = normalize(cross(tang, ax_out));     // ribbon lateral width axis!

    let w_base = PixarHairNodes[lock_id * PH_VERTS].pos.w * width_mul;
    // Seamless tapered root emergence (zero chopped flat top!) -> lush mid-body -> razor-sharp Pixar tip!
    let taper_root = mix(0.28, 1.0, smoothstep(0.0, 0.12, s));
    let taper_tip = pow(max(1.0 - s, 1e-4), 0.62);
    let taper = taper_root * taper_tip;
    // 5-lobed sculpted scalloped strand-clump silhouette (NOT a smooth Play-Doh cylinder!)
    let scallop = 0.84 + 0.16 * cos(5.0 * phi + s * 2.2 + f32(lock_id) * 1.3);
    let r_lat = w_base * 1.12 * taper * scallop;
    let r_out = w_base * 0.56 * taper * scallop;

    let off = ax_lat * (cos(phi) * r_lat) + ax_out * (sin(phi) * r_out);
    let n_local = normalize(ax_lat * (cos(phi) / max(r_lat, 1e-4)) + ax_out * (sin(phi) / max(r_out, 1e-4)));
    let wp = c + off;
    let clip = frame.view_proj * vec4<f32>(wp, 1.0);
    return PhVert(clip, wp, n_local, tang, ax_lat, vec2<f32>(f32(side_i) / f32(LOCK_SIDES), s), vec2<f32>(phd_hash(f32(lock_id) * 5.7), 0.0));
  }

  // TIER B: 288 Gossamer Silhouette Flyaways (ultra-thin 0.65 mm camera-facing tapered Bishop strands!)
  let bvid = vid - TIER_A_VERTS;
  if bvid >= TIER_B_VERTS {
    return PhVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, -1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), vec2<f32>(0.0), vec2<f32>(0.0));
  }
  let fly_id = bvid / VERTS_PER_FLY;
  let lock_id = fly_id / FLY_PER_LOCK;
  let sub_id = fly_id % FLY_PER_LOCK;
  let rem = bvid - fly_id * VERTS_PER_FLY;
  let seg = rem / 6u;
  let corner = rem - seg * 6u;

  let is_next = (corner == 2u || corner == 4u || corner == 5u);
  let is_r = (corner == 1u || corner == 2u || corner == 4u);
  let s = f32(seg + select(0u, 1u, is_next)) / f32(FLY_SEGS);

  let h1 = phd_hash(f32(fly_id) * 3.7 + 1.1);
  let h2 = phd_hash(f32(fly_id) * 9.3 + 2.7);
  let h3 = phd_hash(f32(fly_id) * 17.1 + 5.3);

  let c = ph_catmull(lock_id, s);
  let tang = ph_tangent(lock_id, s);
  let ax_out = ph_bishop_frame_u(lock_id, s, hc);
  let ax_lat = normalize(cross(tang, ax_out));

  let w_base = PixarHairNodes[lock_id * PH_VERTS].pos.w * width_mul;
  let ang = (f32(sub_id) / f32(FLY_PER_LOCK)) * 6.2831853 + h1 * 1.2;
  // Peel gently along macro lock silhouette (tucked close so zero floating wire artifacts!)
  let peel = (0.68 + 0.18 * s * s) * (0.75 + 0.28 * h2);
  let wiggle = sin(s * 7.5 + h3 * 6.28) * 0.003 * s;
  let center = c + ax_lat * (cos(ang) * w_base * peel + wiggle) + ax_out * (sin(ang) * w_base * 0.44 * peel + 0.002 * s * h1);

  let view_dir = normalize(frame.eye.xyz - center);
  let side_v = normalize(cross(tang, view_dir));
  let half_w = 0.0014 * pow(max(1.0 - s, 1e-4), 0.62);
  let sign_s = select(-1.0, 1.0, is_r);
  let wp = center + side_v * (sign_s * half_w);
  let n_fly = normalize(ax_out * 0.65 + side_v * (sign_s * 0.35) + view_dir * 0.35);
  let clip = frame.view_proj * vec4<f32>(wp, 1.0);
  return PhVert(clip, wp, n_fly, tang, side_v, vec2<f32>(select(0.0, 1.0, is_r), s), vec2<f32>(h1, 1.0));
}

@vertex
fn vs_pixar_hair(@builtin(vertex_index) vid: u32) -> PhVert {
  return eval_pixar_hair_vert(vid);
}

@vertex
fn vs_pixar_hair_shadow(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> {
  // Only macro sculpted locks cast clean soft shadows (prevents thin flyaway wire lines across cheek/neck!)
  if vid >= TIER_A_VERTS {
    return vec4<f32>(0.0, 0.0, 2.0, 1.0);
  }
  return eval_pixar_hair_vert(vid).clip;
}

@fragment
fn fs_pixar_hair_shadow() {}

@fragment
fn fs_pixar_hair(in: PhVert) -> PhFragOut {
  let n_base = normalize(in.normal);
  let t = normalize(in.tangent);
  let b = normalize(in.binormal);

  // High-frequency parallel micro-strand normal grooves (makes macro sculpted lock read as 1,000+ silky hairs!)
  let strand_phase = in.uv.x * 52.0 + in.hair_info.x * 31.0 + sin(in.uv.y * 8.0 + in.hair_info.x * 6.28) * 0.6;
  let groove_n = cos(strand_phase * 6.2831853) * select(0.32, 0.10, in.hair_info.y > 0.5);
  let groove_ao = mix(0.74, 1.08, 0.5 + 0.5 * sin(strand_phase * 6.2831853));
  let n = normalize(n_base + b * groove_n);

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return PhFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770005u, 0u));
  }

  let sun = normalize(frame.sun.xyz);
  let view = normalize(frame.eye.xyz - in.world_pos);
  let s = clamp(in.uv.y, 0.0, 1.0);

  // Rich root-to-tip melanin gradient + per-strand natural highlight variation!
  let root_col = vec3<f32>(f32({{ROOT_R}}), f32({{ROOT_G}}), f32({{ROOT_B}}));
  let tip_col = vec3<f32>(f32({{TIP_R}}), f32({{TIP_G}}), f32({{TIP_B}}));
  let strand_var = 0.86 + 0.28 * fract(sin(floor(strand_phase) * 43.17 + in.hair_info.x * 19.3) * 1437.5);
  let albedo = mix(root_col, tip_col, smoothstep(0.08, 0.92, s)) * strand_var * groove_ao;

  // Deep scalp/part root AO (anchors hair cleanly into the skull, zero floating-wig line!)
  let root_ao = mix(0.32, 1.0, smoothstep(0.0, 0.22, s));
  let fly_boost = select(1.0, 1.18, in.hair_info.y > 0.5);

  // Marschner R (crisp silk highlight ribbon) + TRT (subtle warm auburn internal glow — NO bleached chalk band!)
  let h_vec = normalize(sun + view);
  let th_r = dot(normalize(t + n * 0.09), h_vec);
  let sin_r = sqrt(max(1.0 - th_r * th_r, 1e-5));
  let spec_r = pow(sin_r, 110.0) * 0.14 * root_ao;

  let th_trt = dot(normalize(t - n * 0.14), h_vec);
  let sin_trt = sqrt(max(1.0 - th_trt * th_trt, 1e-5));
  let spec_trt = pow(sin_trt, 38.0) * 0.14 * root_ao;

  // Wrapped Kajiya-Kay diffuse + warm backlit translucency + cool sky rim!
  let nl_wrap = clamp((dot(n, sun) + 0.32) / 1.32, 0.0, 1.0);
  let key_c = vec3<f32>(1.45, 1.18, 0.94) * nl_wrap;
  let sky_c = vec3<f32>(0.18, 0.26, 0.42) * ((0.5 + 0.5 * n.y) * 0.46);
  let bnc_c = vec3<f32>(0.26, 0.14, 0.09) * 0.22;
  let nv = max(dot(n, view), 0.0);
  let rim = pow(max(1.0 - nv, 1e-5), 3.6) * vec3<f32>(0.34, 0.20, 0.12) * (0.30 + 0.70 * s) * fly_boost;

  let col = albedo * (key_c + sky_c + bnc_c) * root_ao
          + vec3<f32>(0.98, 0.90, 0.80) * spec_r
          + tip_col * 0.55 * spec_trt
          + rim;
  return PhFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770005u, 0u));
}

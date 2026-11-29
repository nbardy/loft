// Parallel-Transported Bishop Frame (1D Fiber Bundle) Side-by-Side Proof Renderer!
// Renders a looping 3D braided curve that deliberately crosses vertical |t.y| > 0.9 twice:
//   USE_BISHOP == 0: Naive `ref_up = select((0,1,0), (1,0,0), |t.y| > 0.9)` -> sharp 90-degree gimbal snap!
//   USE_BISHOP == 1: True Parallel-Transported Bishop Connection R(t_{j-1} -> t_j) -> silky twist-free braid!

struct FiberVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) tangent: vec3<f32>,
  @location(3) uv: vec2<f32>,
  @location(4) @interpolate(flat) strand_k: u32,
}

struct FiberFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

const FIBER_SEGS: u32 = 96u;
const FIBER_SIDES: u32 = 8u;
const FIBER_STRANDS: u32 = 3u;
const VERTS_PER_STRAND: u32 = FIBER_SEGS * FIBER_SIDES * 6u;
const VERTS_PER_BRAID: u32 = VERTS_PER_STRAND * FIBER_STRANDS;

fn fiber_center(s: f32, t_anim: f32, cx: f32) -> vec3<f32> {
  // Open sculpted S-curved ribbon-braid rooted on the stage plinth (s=0 -> s=1, ZERO loop-closure seam!)
  // Deliberately passes through TWO steep vertical climbs (|t.y| > 0.95) where naive ref_up snaps 90 degrees!
  let sway = 0.045 * sin(t_anim * 1.4 + s * 3.8) * s;
  let x = cx + 0.19 * sin(s * 6.2831853) + sway;
  let y = 0.06 + s * 1.16 + 0.05 * sin(s * 9.424778);
  let z = 0.14 * sin(s * 4.712389) * (0.4 + 0.6 * s);
  return vec3<f32>(x, y, z);
}

fn fiber_tangent(s: f32, t_anim: f32, cx: f32) -> vec3<f32> {
  let e = 0.002;
  let d = fiber_center(s + e, t_anim, cx) - fiber_center(s - e, t_anim, cx);
  return normalize(d);
}

// Parallel-transport step: minimal rotation mapping `u_prev` from `t_prev` onto `t_cur` (zero-torsion Bishop connection!).
fn bishop_step(u_prev: vec3<f32>, t_prev: vec3<f32>, t_cur: vec3<f32>) -> vec3<f32> {
  let b = cross(t_prev, t_cur);
  let bl = length(b);
  if bl < 1e-6 {
    return normalize(u_prev - t_cur * dot(u_prev, t_cur));
  }
  let axis = b / bl;
  let c = clamp(dot(t_prev, t_cur), -1.0, 1.0);
  let s = bl;
  let rot = u_prev * c + cross(axis, u_prev) * s + axis * dot(axis, u_prev) * (1.0 - c);
  return normalize(rot - t_cur * dot(rot, t_cur));
}

fn fiber_frame_u(step_i: u32, t_anim: f32, cx: f32, use_bishop: bool) -> vec3<f32> {
  let s = f32(step_i) / f32(FIBER_SEGS);
  let tc = fiber_tangent(s, t_anim, cx);
  if !use_bishop {
    // Naive world-up frame: SNAPS 90 degrees whenever |t.y| crosses 0.90!
    let ref_u = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(tc.y) > 0.90);
    return normalize(cross(ref_u, tc));
  }
  var tp = fiber_tangent(0.0, t_anim, cx);
  var u = normalize(cross(vec3<f32>(0.0, 0.0, 1.0), tp));
  for (var i = 1u; i <= step_i; i++) {
    let si = f32(i) / f32(FIBER_SEGS);
    let tn = fiber_tangent(si, t_anim, cx);
    u = bishop_step(u, tp, tn);
    tp = tn;
  }
  return u;
}

@vertex
fn vs_fiber(@builtin(vertex_index) vid_all: u32) -> FiberVert {
  let braid_id = vid_all / VERTS_PER_BRAID;
  if braid_id >= 2u {
    return FiberVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), vec2<f32>(0.0), 0u);
  }
  let vid = vid_all - braid_id * VERTS_PER_BRAID;
  let strand_k = vid / VERTS_PER_STRAND;
  let rem = vid - strand_k * VERTS_PER_STRAND;
  let quad = rem / 6u;
  let corner = rem - quad * 6u;
  let seg = quad / FIBER_SIDES;
  let side = quad - seg * FIBER_SIDES;

  let is_next = (corner == 2u || corner == 4u || corner == 5u);
  let is_s1 = (corner == 1u || corner == 2u || corner == 4u);
  let step_i = seg + select(0u, 1u, is_next);
  let side_i = (side + select(0u, 1u, is_s1)) % FIBER_SIDES;

  let s = f32(step_i) / f32(FIBER_SEGS);
  let t_anim = frame.eye.w;
  let sep = f32({{SEP_X}});
  let use_bishop = (braid_id == 1u);
  let cx = select(-sep, sep, use_bishop);

  let c = fiber_center(s, t_anim, cx);
  let tang = fiber_tangent(s, t_anim, cx);
  let ax_u = fiber_frame_u(step_i, t_anim, cx, use_bishop);
  let ax_v = cross(tang, ax_u);

  // 3-strand spinning braid inside the transported (ax_u, ax_v) fiber cross-section with graceful tip taper!
  let taper = mix(1.0, 0.42, smoothstep(0.72, 1.0, s));
  let braid_ang = s * 18.849556 + f32(strand_k) * 2.0943951;
  let braid_r = 0.028 * taper;
  let strand_c = c + (ax_u * cos(braid_ang) + ax_v * sin(braid_ang)) * braid_r;

  let phi = (f32(side_i) / f32(FIBER_SIDES)) * 6.2831853;
  let tube_r = 0.0185 * taper;
  let radial = ax_u * cos(phi) + ax_v * sin(phi);
  let wp = strand_c + radial * tube_r;
  let clip = frame.view_proj * vec4<f32>(wp, 1.0);
  return FiberVert(clip, wp, normalize(radial), tang, vec2<f32>(phi / 6.2831853, s), strand_k);
}

@fragment
fn fs_fiber(in: FiberVert) -> FiberFragOut {
  let n = normalize(in.normal);
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return FiberFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770003u, 0u));
  }
  let sun = normalize(frame.sun.xyz);
  let view = normalize(frame.eye.xyz - in.world_pos);
  let t = normalize(in.tangent);

  // Distinct braid strand hues so any 90-degree gimbal snap is INSTANTLY obvious!
  var base = vec3<f32>(0.58, 0.34, 0.14);
  if in.strand_k == 1u { base = vec3<f32>(0.18, 0.44, 0.62); }
  if in.strand_k == 2u { base = vec3<f32>(0.76, 0.62, 0.32); }

  // Kajiya-Kay / Marschner anisotropic tangent specular highlight!
  let h = normalize(sun + view);
  let th = dot(t, h);
  let sin_th = sqrt(max(1.0 - th * th, 0.0));
  let aniso_spec = pow(sin_th, 42.0) * 0.65;

  let nl = max(dot(n, sun), 0.0);
  let sky = (0.5 + 0.5 * n.y) * 0.45;
  let col = base * (vec3<f32>(2.1, 1.85, 1.50) * nl + vec3<f32>(0.25, 0.36, 0.54) * sky + vec3<f32>(0.18))
          + vec3<f32>(1.0, 0.92, 0.80) * aniso_spec;
  return FiberFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770003u, 0u));
}

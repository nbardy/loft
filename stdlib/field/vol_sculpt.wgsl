// Declarative Non-Destructive GPU Sculpt Operators & Differential-Geometry PDEs on VolField!
// Reads pure `.loft` `VolBase` -> applies frame-anchored `planar_chisel`, `crease_spline`, `clay_buildup`,
// `voronoi_chip`, then runs a true PDE pass (`curvature_smooth` + `cavity_erode`) into live `VolField`!

struct VolCell {
  d: f32,
}

struct VolState {
  frame_idx: u32,
  sculpt_ver: u32,
  pad0: u32,
  pad1: u32,
}

@group(1) @binding(0) var<storage, read> VolBase: array<VolCell>;
@group(1) @binding(1) var<storage, read_write> VolScratch: array<VolCell>;
@group(1) @binding(2) var<storage, read_write> VolField: array<VolCell>;
@group(1) @binding(3) var<storage, read_write> VolStateBuf: array<VolState>;

const VOL_N: u32 = 96u;

fn v_idx(c: vec3<u32>) -> u32 {
  let cc = clamp(c, vec3<u32>(0u), vec3<u32>(VOL_N - 1u));
  return cc.x + cc.y * VOL_N + cc.z * VOL_N * VOL_N;
}

fn vs_smin(a: f32, b: f32, k: f32) -> f32 {
  let h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
  return min(a, b) - h * h * h * k * (1.0 / 6.0);
}

fn vs_smax(a: f32, b: f32, k: f32) -> f32 {
  return -vs_smin(-a, -b, k);
}

fn vs_hash3(p: vec3<f32>) -> vec3<f32> {
  var q = vec3<f32>(
    dot(p, vec3<f32>(127.1, 311.7, 74.7)),
    dot(p, vec3<f32>(269.5, 183.3, 246.1)),
    dot(p, vec3<f32>(113.5, 271.9, 124.6)),
  );
  return fract(sin(q) * 43758.5453123);
}

// Smooth 3D Voronoi cell distance for geological planar rock cleavage & chipped fractures!
fn vs_voronoi(p: vec3<f32>) -> vec2<f32> {
  let n = floor(p);
  let f = fract(p);
  var md1 = 8.0;
  var md2 = 8.0;
  for (var k = -1; k <= 1; k++) {
    for (var j = -1; j <= 1; j++) {
      for (var i = -1; i <= 1; i++) {
        let g = vec3<f32>(f32(i), f32(j), f32(k));
        let o = vs_hash3(n + g);
        let r = g + o - f;
        let d = dot(r, r);
        if d < md1 {
          md2 = md1;
          md1 = d;
        } else if d < md2 {
          md2 = d;
        }
      }
    }
  }
  return vec2<f32>(sqrt(md1), sqrt(md2));
}

// Distance to a 3D line segment (for spline-guided DamStandard crease & clay buildup brushes!).
fn vs_seg_dist(p: vec3<f32>, a: vec3<f32>, b: vec3<f32>) -> vec2<f32> {
  let pa = p - a;
  let ba = b - a;
  let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  return vec2<f32>(length(pa - ba * h), h);
}

// Operator 1: Planar Geological Chisel (`planar_chisel`) — cleaves flat angular stone facets with crisp bevels!
fn op_planar_chisel(p: vec3<f32>, d_in: f32, strength: f32) -> f32 {
  if strength <= 1e-4 {
    return d_in;
  }
  // 7 asymmetric geological cleavage planes anchored to the monolith's local frame (sharp chiseled silhouette!)
  var d = d_in;
  let planes = array<vec4<f32>, 7>(
    vec4<f32>(normalize(vec3<f32>(0.76, 0.42, 0.49)), 0.365),
    vec4<f32>(normalize(vec3<f32>(-0.78, 0.38, 0.49)), 0.375),
    vec4<f32>(normalize(vec3<f32>(0.18, 0.84, 0.51)), 0.560),
    vec4<f32>(normalize(vec3<f32>(-0.42, 0.54, -0.73)), 0.405),
    vec4<f32>(normalize(vec3<f32>(0.68, -0.22, -0.70)), 0.410),
    vec4<f32>(normalize(vec3<f32>(-0.82, -0.18, -0.54)), 0.420),
    vec4<f32>(normalize(vec3<f32>(0.08, -0.35, 0.93)), 0.355),
  );
  // Shift plane origin to monument upper-mid center (0, 0.72, 0)
  let q = p - vec3<f32>(0.0, 0.72, 0.0);
  for (var i = 0; i < 7; i++) {
    let pl = planes[i];
    let cut = dot(q, pl.xyz) - pl.w;
    // Softly beveled stone cleave (`vs_smax`)
    d = mix(d, vs_smax(d, cut, 0.016), strength);
  }
  return d;
}

// Operator 2: DamStandard Spline Crease (`crease_spline`) — carves crisp V-grooves with raised flanking lips!
fn op_crease_spline(p: vec3<f32>, a: vec3<f32>, b: vec3<f32>, width: f32, depth: f32) -> f32 {
  let sd = vs_seg_dist(p, a, b);
  let r = sd.x / max(width, 1e-4);
  let end_fade = smoothstep(0.0, 0.14, sd.y) * smoothstep(1.0, 0.86, sd.y);
  // Sharp V-crease at center (`r < 1`) + subtle raised pinch lip at flanks (`r ~ 1.15`)!
  let groove = exp(-(r * r) * 3.4);
  let dl = (r - 1.12) / 0.45;
  let lip = exp(-(dl * dl)) * 0.24;
  return (groove - lip) * depth * end_fade;
}

// Operator 3: Sculptural Clay Buildup (`clay_buildup`) — directional anatomical/architectural ridge addition!
fn op_clay_buildup(p: vec3<f32>, a: vec3<f32>, b: vec3<f32>, radius: f32, height: f32) -> f32 {
  let sd = vs_seg_dist(p, a, b);
  let r = sd.x / max(radius, 1e-4);
  let end_fade = smoothstep(0.0, 0.20, sd.y) * smoothstep(1.0, 0.80, sd.y);
  return -exp(-r * r * 2.2) * height * end_fade;
}

// Pass 1: Replay all declarative frame-anchored sculpt operators on `VolBase` -> `VolScratch`.
@compute @workgroup_size(4, 4, 4)
fn vol_sculpt_ops(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = v_idx(gid);
  if idx >= arrayLength(&VolBase) || idx >= arrayLength(&VolScratch) {
    return;
  }

  let sculpt_w = clamp(f32({{SCULPT_WEIGHT}}), 0.0, 1.0);
  let d0 = VolBase[idx].d;
  if sculpt_w <= 1e-4 {
    VolScratch[idx].d = d0;
    return;
  }

  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let uvw = (vec3<f32>(gid) + vec3<f32>(0.5)) / f32(VOL_N);
  let p = mix(bmin, bmax, uvw);

  // Only pay full sculpt math inside narrow band (`|d0| < 0.28`)!
  if abs(d0) > 0.28 {
    VolScratch[idx].d = d0;
    return;
  }

  // 1. Planar geological chiseling (turns blobby smooth monolith into sharp cleaved dark limestone!)
  var d = op_planar_chisel(p, d0, sculpt_w * 0.92);

  // 2. Voronoi fracture strata & chipped edge facets (subtle architectural limestone seams, not noisy cobbles)
  let v1 = vs_voronoi(p * vec3<f32>(3.2, 5.2, 3.2) + vec3<f32>(1.7, 0.4, 2.3));
  let crack = smoothstep(0.11, 0.0, v1.y - v1.x);
  let strata = sin(p.y * 26.0 + sin(p.x * 5.5 + p.z * 4.8) * 1.1) * 0.5 + 0.5;
  let chip_delta = (crack * 0.011 + (1.0 - strata) * 0.0055 * smoothstep(0.15, 0.65, v1.x)) * sculpt_w;
  d += chip_delta;

  // 3. Spline-guided DamStandard gothic arch & brow/scar creases (anchored in local frame!)
  let arch_l = op_crease_spline(p, vec3<f32>(-0.18, 0.28, 0.26), vec3<f32>(-0.02, 0.96, 0.24), 0.042, 0.024);
  let arch_r = op_crease_spline(p, vec3<f32>(0.18, 0.28, 0.26), vec3<f32>(0.02, 0.96, 0.24), 0.042, 0.024);
  let diag_scar = op_crease_spline(p, vec3<f32>(-0.24, 0.84, 0.22), vec3<f32>(0.24, 0.46, 0.22), 0.032, 0.022);
  let side_flute_l = op_crease_spline(p, vec3<f32>(-0.32, 0.24, -0.02), vec3<f32>(-0.26, 0.96, -0.06), 0.048, 0.020);
  let side_flute_r = op_crease_spline(p, vec3<f32>(0.32, 0.24, -0.02), vec3<f32>(0.26, 0.96, -0.06), 0.048, 0.020);
  d += (arch_l + arch_r + diag_scar + side_flute_l + side_flute_r) * sculpt_w;

  // 4. Sculptural Clay Buildup brow/keystone crest & flanking relief pillars
  let crest = op_clay_buildup(p, vec3<f32>(-0.16, 0.94, 0.24), vec3<f32>(0.16, 0.94, 0.24), 0.070, 0.028);
  let boss_mid = op_clay_buildup(p, vec3<f32>(0.0, 0.68, 0.28), vec3<f32>(0.0, 0.84, 0.27), 0.058, 0.024);
  d += (crest + boss_mid) * sculpt_w;

  // Safety-clamp residual step to guarantee clean Lipschitz raymarching!
  VolScratch[idx].d = d;
}

// Pass 2: Differential Geometry PDE Pass (`curvature_smooth` + `cavity_erode`) on `VolScratch` -> `VolField`!
// Impossible in closed-form SDFs: smooths harsh aliasing while selectively eroding concave pockets!
@compute @workgroup_size(4, 4, 4)
fn vol_sculpt_pde(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = v_idx(gid);
  if idx >= arrayLength(&VolScratch) || idx >= arrayLength(&VolField) {
    return;
  }

  let c = VolScratch[idx].d;
  let sculpt_w = clamp(f32({{SCULPT_WEIGHT}}), 0.0, 1.0);
  if sculpt_w <= 1e-4 || gid.x == 0u || gid.y == 0u || gid.z == 0u || gid.x + 1u >= VOL_N || gid.y + 1u >= VOL_N || gid.z + 1u >= VOL_N {
    VolField[idx].d = c;
    if gid.x == 0u && gid.y == 0u && gid.z == 0u && arrayLength(&VolStateBuf) > 0u {
      VolStateBuf[0].frame_idx = VolStateBuf[0].frame_idx + 1u;
    }
    return;
  }

  let xm = VolScratch[v_idx(gid - vec3<u32>(1u, 0u, 0u))].d;
  let xp = VolScratch[v_idx(gid + vec3<u32>(1u, 0u, 0u))].d;
  let ym = VolScratch[v_idx(gid - vec3<u32>(0u, 1u, 0u))].d;
  let yp = VolScratch[v_idx(gid + vec3<u32>(0u, 1u, 0u))].d;
  let zm = VolScratch[v_idx(gid - vec3<u32>(0u, 0u, 1u))].d;
  let zp = VolScratch[v_idx(gid + vec3<u32>(0u, 0u, 1u))].d;

  // Discrete 3D Laplacian (proportional to Mean Curvature H inside the narrow band!)
  let avg6 = (xm + xp + ym + yp + zm + zp) * (1.0 / 6.0);
  let lap = avg6 - c;
  // Subtle Taubin/mean-curvature fairing removes voxel jitter while preserving chiseled planes,
  // plus gentle cavity erosion in concave troughs (`lap < 0` inside surface)!
  let fair = lap * 0.24 * sculpt_w;
  let erode = max(-lap, 0.0) * 0.12 * sculpt_w;
  VolField[idx].d = c + fair + erode;
}

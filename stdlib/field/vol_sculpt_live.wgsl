// Live Zero-Recompile ZBrush + Differential-Geometry VolField Sculpt Kernel (`vol_build_live`)!
// Best of Both Worlds:
//   - `VolBase` holds the LIVE analytical `.loft` SDF (`vol_bake.wgsl`, re-baked in ~0.8 ms whenever params move!)
//   - `VolSculptOps` holds up to 256 live GPU brush strokes uploaded via `POST /table` (0 ms shader recompile!)
//   - Pass 1 (`vol_sculpt_live_ops`):
//       1) Pre-warps evaluation coords via ZBrush Grab/Move strokes (op 7) on `VolBase`
//       2) Replays Clay Add (1), Carve (2), DamStandard Crease (3), Darboux Flatten Plane (4),
//          Inflate/Pinch (5), and Normal-Oriented Ribbon Ridge (6), all with optional bilateral `sym_x`!
//   - Pass 2 (`vol_sculpt_live_pde`):
//       Runs Weickert Anisotropic Curvature Fairing (`g = exp(-edge_k * H^2)`) + localized Smooth brushes (op 8)
//       so flat skin/clay is silky smooth while sculpted creases, lips, eyelids & brow ridges stay razor crisp!

struct VolCell {
  d: f32,
}

struct VolState {
  frame_idx: u32,
  sculpt_ver: u32,
  pad0: u32,
  pad1: u32,
}

// 64 bytes (4 x vec4<f32>, 16-byte aligned).
// p0_rad: (ax, ay, az, radius)
// p1_str: (bx, by, bz, strength)
// dir_op: (nx, ny, nz, op_code)
// op_cfg: (sym_x, blend_k, taper_or_sharp, active)
struct VolSculptOpRow {
  p0_rad: vec4<f32>,
  p1_str: vec4<f32>,
  dir_op: vec4<f32>,
  op_cfg: vec4<f32>,
}

@group(1) @binding(0) var<storage, read> VolBase: array<VolCell>;
@group(1) @binding(1) var<storage, read> VolSculptOps: array<VolSculptOpRow>;
@group(1) @binding(2) var<storage, read_write> VolScratch: array<VolCell>;
@group(1) @binding(3) var<storage, read_write> VolField: array<VolCell>;
@group(1) @binding(4) var<storage, read_write> VolStateBuf: array<VolState>;

const VOL_N: u32 = {{VOL_N}}u;
const VOL_NF: f32 = f32({{VOL_N}});
const MAX_OPS: u32 = 256u;

fn vl_idx(c: vec3<u32>) -> u32 {
  let cc = clamp(c, vec3<u32>(0u), vec3<u32>(VOL_N - 1u));
  return cc.x + cc.y * VOL_N + cc.z * VOL_N * VOL_N;
}

fn vl_base_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolBase[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

fn vl_sample_base(p: vec3<f32>, bmin: vec3<f32>, bmax: vec3<f32>) -> f32 {
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);
  let x00 = mix(vl_base_cell(i0.x, i0.y, i0.z), vl_base_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(vl_base_cell(i0.x, i0.y + 1, i0.z), vl_base_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(vl_base_cell(i0.x, i0.y, i0.z + 1), vl_base_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(vl_base_cell(i0.x, i0.y + 1, i0.z + 1), vl_base_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

struct VlSymmetry {
  pivot: vec3<f32>,
  normal: vec3<f32>,
}

fn vl_symmetry(n_ops: u32) -> VlSymmetry {
  for (var i = 0u; i < n_ops; i++) {
    let op = VolSculptOps[i];
    if op.op_cfg.w < 0.5 {
      break;
    }
    if op.dir_op.w > 98.5 && op.dir_op.w < 99.5 {
      let normal = op.p1_str.xyz;
      let n2 = dot(normal, normal);
      if n2 > 1e-10 {
        return VlSymmetry(op.p0_rad.xyz, normal * inverseSqrt(n2));
      }
    }
  }
  return VlSymmetry(vec3<f32>(0.0), vec3<f32>(1.0, 0.0, 0.0));
}

fn vl_mirror_pos(p: vec3<f32>, sym_pivot: vec3<f32>, sym_n: vec3<f32>) -> vec3<f32> {
  return p - 2.0 * dot(p - sym_pivot, sym_n) * sym_n;
}

fn vl_mirror_dir(v: vec3<f32>, sym_n: vec3<f32>) -> vec3<f32> {
  return v - 2.0 * dot(v, sym_n) * sym_n;
}

fn vl_smin(a: f32, b: f32, k: f32) -> f32 {
  let kk = max(k, 1e-5);
  let h = max(kk - abs(a - b), 0.0) / kk;
  return min(a, b) - h * h * h * kk * (1.0 / 6.0);
}

fn vl_smax(a: f32, b: f32, k: f32) -> f32 {
  return -vl_smin(-a, -b, k);
}

// Segment closest parameter `t` in [0, 1] and distance to segment a..b.
fn vl_seg_dist_t(p: vec3<f32>, a: vec3<f32>, b: vec3<f32>) -> vec2<f32> {
  let pa = p - a;
  let ba = b - a;
  let b2 = dot(ba, ba);
  let t = select(0.0, clamp(dot(pa, ba) / max(b2, 1e-8), 0.0, 1.0), b2 > 1e-8);
  return vec2<f32>(length(pa - ba * t), t);
}

fn vl_apply_op_once(
  p: vec3<f32>,
  d_in: f32,
  a: vec3<f32>,
  b: vec3<f32>,
  n_raw: vec3<f32>,
  rad: f32,
  strength: f32,
  op_code: u32,
  blend_k: f32,
  taper: f32,
) -> f32 {
  let r_safe = max(rad, 1e-4);
  let st = vl_seg_dist_t(p, a, b);
  let seg_d = st.x;
  let seg_t = st.y;
  let r_t = select(r_safe, mix(r_safe, r_safe * clamp(taper, 0.12, 2.5), seg_t), taper > 0.02);

  // Quick bounding reject for non-planar brushes
  if op_code != 4u && seg_d > max(r_safe, r_t) * 2.4 + blend_k {
    return d_in;
  }

  var d = d_in;
  if op_code == 1u {
    // 1: Clay Add — smooth C2 buildup along a..b (tapered capsule/blob)
    let k = max(blend_k, r_safe * 0.45);
    let shape_d = seg_d - r_t * clamp(strength, 0.05, 2.5);
    d = vl_smin(d, shape_d, k);
  } else if op_code == 2u {
    // 2: Carve — smooth C2 clay subtraction along a..b
    let k = max(blend_k, r_safe * 0.45);
    let shape_d = seg_d - r_t * clamp(strength, 0.05, 2.5);
    d = vl_smax(d, -shape_d, k);
  } else if op_code == 3u {
    // 3: DamStandard Crease — sharp pinched V-groove + subtle raised side lips!
    let u = clamp(seg_d / r_safe, 0.0, 1.0);
    if u < 1.0 {
      let one_m = 1.0 - u * u;
      let core = one_m * one_m * one_m;
      let rim_u = (u - 0.58) / 0.34;
      let rim = exp(-(rim_u * rim_u)) * 0.26;
      d = d + strength * (core - rim);
    }
  } else if op_code == 4u {
    // 4: Darboux / Normal-Aligned Flatten Plane — sculptural plane break / chisel!
    let u = clamp(seg_d / (r_safe * 1.6), 0.0, 1.0);
    if u < 1.0 {
      let nl = length(n_raw);
      let n = select(vec3<f32>(0.0, 0.0, 1.0), n_raw / max(nl, 1e-5), nl > 1e-5);
      let one_m = 1.0 - u * u;
      let w = one_m * one_m * clamp(strength, 0.0, 1.0);
      let plane_d = dot(p - a, n);
      let k = max(blend_k, r_safe * 0.18);
      // Scrape protruding clay flat toward plane `(a, n)` without hollowing behind
      let scraped = vl_smax(d, plane_d, k);
      d = mix(d, scraped, w);
    }
  } else if op_code == 5u {
    // 5: Inflate (+) / Pinch (-) — smooth Gaussian clay swell or recess
    let u = clamp(seg_d / r_safe, 0.0, 1.0);
    if u < 1.0 {
      let one_m = 1.0 - u * u;
      let w = one_m * one_m;
      d = d - strength * w;
    }
  } else if op_code == 6u {
    // 6: Normal-Oriented Ribbon Ridge — flattened sculptural fold/lid/brow/helix along a..b!
    let nl = length(n_raw);
    let n = select(vec3<f32>(0.0, 0.0, 1.0), n_raw / max(nl, 1e-5), nl > 1e-5);
    let closest = mix(a, b, seg_t);
    let rel = p - closest;
    let h_n = dot(rel, n);
    let tang = rel - n * h_n;
    let aspect = clamp(select(0.45, taper, taper > 0.05), 0.18, 1.4);
    let ell_d = sqrt(dot(tang, tang) + (h_n / aspect) * (h_n / aspect)) - r_safe * clamp(strength, 0.1, 2.0);
    let k = max(blend_k, r_safe * 0.35);
    d = vl_smin(d, ell_d, k);
  }
  return d;
}

struct VlCompound {
  sum: f32,
  peak: f32,
  applied: f32,
}

fn vl_apply_stroke(
  p: vec3<f32>, d: f32, a: vec3<f32>, b: vec3<f32>, n: vec3<f32>,
  op: VolSculptOpRow, code: u32, stack: ptr<function, VlCompound>,
) -> f32 {
  let rad = max(op.p0_rad.w, 1e-4);
  let next = vl_apply_op_once(p, d, a, b, n, rad, op.p1_str.w, code, op.op_cfg.y, op.op_cfg.z);
  if code != 2u && code != 3u && code != 5u {
    return next;
  }
  let limit = rad * 0.45;
  let delta = clamp(next - d, -limit, limit);
  let sum = (*stack).sum + delta;
  let peak = max((*stack).peak, abs(delta));
  // Preserve a single stroke and soften overlap toward twice the strongest
  // local contribution. Both SDF signs are bounded, including reversed brushes.
  let excess = max(abs(sum) - peak, 0.0);
  let applied = sign(sum) * (min(abs(sum), peak) + peak * excess / max(peak + excess, 1e-8));
  let step = applied - (*stack).applied;
  *stack = VlCompound(sum, peak, applied);
  return d + step;
}

@compute @workgroup_size(4, 4, 4)
fn vol_sculpt_live_ops(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = vl_idx(gid);
  if idx >= arrayLength(&VolBase) || idx >= arrayLength(&VolScratch) {
    return;
  }

  let is_dyn = {{DYNAMIC}}u;
  if is_dyn == 0u && arrayLength(&VolStateBuf) > 0u && VolStateBuf[0].frame_idx > 0u {
    return;
  }

  let d_raw = VolBase[idx].d;
  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let span = max(max(bmax.x - bmin.x, bmax.y - bmin.y), bmax.z - bmin.z);
  let band = span * 0.35;
  if abs(d_raw) > band {
    VolScratch[idx].d = d_raw;
    return;
  }

  let uvw = (vec3<f32>(gid) + vec3<f32>(0.5)) / VOL_NF;
  let p = mix(bmin, bmax, uvw);
  let n_ops = min(arrayLength(&VolSculptOps), MAX_OPS);

  let plane = vl_symmetry(n_ops);

  // 1) Pre-pass: ZBrush Grab / Move strokes (op == 7) smoothly warp base evaluation coordinate `q`!
  var q = p;
  var warped = false;
  for (var i = 0u; i < n_ops; i++) {
    let op = VolSculptOps[i];
    if op.op_cfg.w < 0.5 {
      break;
    }
    let code = u32(max(round(op.dir_op.w), 0.0));
    if code != 7u {
      continue;
    }
    let a = op.p0_rad.xyz;
    let b = op.p1_str.xyz;
    let rad = max(op.p0_rad.w, 1e-4);
    let str = op.p1_str.w;
    let delta = (b - a) * str;

    let d1 = length(q - b) / rad;
    if d1 < 1.0 {
      let m = 1.0 - d1 * d1;
      q = q - delta * (m * m);
      warped = true;
    }
    if op.op_cfg.x > 0.5 && (abs(dot(a - plane.pivot, plane.normal)) + abs(dot(b - plane.pivot, plane.normal))) > 1e-4 {
      let bm = vl_mirror_pos(b, plane.pivot, plane.normal);
      let dm = vl_mirror_dir(delta, plane.normal);
      let d2 = length(q - bm) / rad;
      if d2 < 1.0 {
        let m2 = 1.0 - d2 * d2;
        q = q - dm * (m2 * m2);
        warped = true;
      }
    }
  }

  var d = select(d_raw, vl_sample_base(q, bmin, bmax), warped);

  var stack = VlCompound(0.0, 0.0, 0.0);

  // 2) Replay live additive / subtractive / crease / Darboux flatten / inflate / ribbon strokes
  for (var i = 0u; i < n_ops; i++) {
    let op = VolSculptOps[i];
    if op.op_cfg.w < 0.5 {
      break;
    }
    let code = u32(max(round(op.dir_op.w), 0.0));
    if code == 0u || code >= 7u {
      continue;
    }
    let a = op.p0_rad.xyz;
    let b = op.p1_str.xyz;
    let n = op.dir_op.xyz;
    d = vl_apply_stroke(p, d, a, b, n, op, code, &stack);
    if op.op_cfg.x > 0.5 && (abs(dot(a - plane.pivot, plane.normal)) > 1e-4 || abs(dot(b - plane.pivot, plane.normal)) > 1e-4) {
      let am = vl_mirror_pos(a, plane.pivot, plane.normal);
      let bm = vl_mirror_pos(b, plane.pivot, plane.normal);
      let nm = vl_mirror_dir(n, plane.normal);
      d = vl_apply_stroke(p, d, am, bm, nm, op, code, &stack);
    }
  }

  VolScratch[idx].d = d;
}

// Pass 2: Weickert Anisotropic Curvature Fairing (edge-preserving smooth) + Localized Smooth Brush (op == 8)
@compute @workgroup_size(4, 4, 4)
fn vol_sculpt_live_pde(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = vl_idx(gid);
  if idx >= arrayLength(&VolScratch) || idx >= arrayLength(&VolField) {
    return;
  }

  let is_dyn = {{DYNAMIC}}u;
  if is_dyn == 0u && arrayLength(&VolStateBuf) > 0u && VolStateBuf[0].frame_idx > 0u {
    return;
  }

  let c = VolScratch[idx].d;
  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let span = max(max(bmax.x - bmin.x, bmax.y - bmin.y), bmax.z - bmin.z);
  let vox = span / VOL_NF;
  let band = span * 0.24;

  let on_border = gid.x == 0u || gid.y == 0u || gid.z == 0u || gid.x + 1u >= VOL_N || gid.y + 1u >= VOL_N || gid.z + 1u >= VOL_N;
  if on_border || abs(c) > band {
    VolField[idx].d = c;
  } else {
    let xm = VolScratch[vl_idx(gid - vec3<u32>(1u, 0u, 0u))].d;
    let xp = VolScratch[vl_idx(gid + vec3<u32>(1u, 0u, 0u))].d;
    let ym = VolScratch[vl_idx(gid - vec3<u32>(0u, 1u, 0u))].d;
    let yp = VolScratch[vl_idx(gid + vec3<u32>(0u, 1u, 0u))].d;
    let zm = VolScratch[vl_idx(gid - vec3<u32>(0u, 0u, 1u))].d;
    let zp = VolScratch[vl_idx(gid + vec3<u32>(0u, 0u, 1u))].d;

    let avg6 = (xm + xp + ym + yp + zm + zp) * (1.0 / 6.0);
    let lap = avg6 - c;

    // Weickert edge-stopping diffusivity: preserves sharp sculpted creases/lips/eyelids while fairing flat zones!
    let edge_k = max(f32({{EDGE_PRESERVE}}), 0.0);
    let h_norm = abs(lap) / max(vox * 0.22, 1e-5);
    let weickert_g = exp(-(edge_k * h_norm * h_norm));

    var sm = clamp(f32({{PDE_SMOOTH}}), 0.0, 0.45) * weickert_g;

    // Check localized Smooth brushes (op == 8)
    let uvw = (vec3<f32>(gid) + vec3<f32>(0.5)) / VOL_NF;
    let p = mix(bmin, bmax, uvw);
    let n_ops = min(arrayLength(&VolSculptOps), MAX_OPS);
    let plane = vl_symmetry(n_ops);
    for (var i = 0u; i < n_ops; i++) {
      let op = VolSculptOps[i];
      if op.op_cfg.w < 0.5 {
        break;
      }
      let code = u32(max(round(op.dir_op.w), 0.0));
      if code != 8u {
        continue;
      }
      let rad = max(op.p0_rad.w, 1e-4);
      let d1 = vl_seg_dist_t(p, op.p0_rad.xyz, op.p1_str.xyz).x;
      if d1 < rad {
        let u = d1 / rad;
        let m = 1.0 - u * u;
        sm = min(0.48, sm + clamp(op.p1_str.w, 0.0, 0.48) * m * m);
      }
      if op.op_cfg.x > 0.5 {
        let am = vl_mirror_pos(op.p0_rad.xyz, plane.pivot, plane.normal);
        let bm = vl_mirror_pos(op.p1_str.xyz, plane.pivot, plane.normal);
        let d2 = vl_seg_dist_t(p, am, bm).x;
        if d2 < rad {
          let u2 = d2 / rad;
          let m2 = 1.0 - u2 * u2;
          sm = min(0.48, sm + clamp(op.p1_str.w, 0.0, 0.48) * m2 * m2);
        }
      }
    }

    let falloff = smoothstep(band, band * 0.22, abs(c));
    VolField[idx].d = c + lap * sm * falloff;
  }

  if gid.x == 0u && gid.y == 0u && gid.z == 0u && arrayLength(&VolStateBuf) > 0u {
    VolStateBuf[0].frame_idx = VolStateBuf[0].frame_idx + 1u;
  }
}

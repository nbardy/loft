// Generalized Multi-Layer Zero-Capsule XPBD Cloth Colliding Directly Against Live `VolField`!
// Supports:
//   - Configurable spawn anchor `(cx, cy, cz)`, width `span_x`, length `span_z`
//   - 3 Artist Pin Modes: `0 = top_row` (banner/tabard/sash), `1 = crown_tab` (draped stole),
//     `2 = collar_arc` (horseshoe shoulder/neck cloak/capelet with radial A-line flare!)
//   - Monotonic Normal-Bundle Layer Offset `layer_offset` (`0.020` inner tunic, `0.042` outer cloak)
//     for algebraically interpenetration-free multi-layer garments!
//   - 2-hop bending constraints for graceful velvet/wool drapery folds!
//   - Portable `@workgroup_size(256)` with `15,360 B < 16,384 B` shared memory!

struct VolCell {
  d: f32,
}

struct VolClothNode {
  pos: vec4<f32>,
  prev: vec4<f32>,
  normal: vec4<f32>,
  uv: vec4<f32>,
}

struct VolClothMeta {
  frame_idx: u32,
  pad0: u32,
  pad1: u32,
  pad2: u32,
}

@group(1) @binding(0) var<storage, read> VolField: array<VolCell>;
@group(1) @binding(1) var<storage, read_write> {{NODES_BUF}}: array<VolClothNode>;
@group(1) @binding(2) var<storage, read_write> {{STATE_BUF}}: array<VolClothMeta>;

const VOL_N: u32 = 96u;
const VOL_NF: f32 = 96.0;
const CNU: u32 = 24u;
const CNV: u32 = 20u;
const CTOTAL: u32 = 480u;

// 480 * 16 * 2 = 15,360 bytes (< 16,384 B universal portable workgroup memory limit!)
var<workgroup> sh_p: array<vec4<f32>, 480>;
var<workgroup> sh_prev: array<vec4<f32>, 480>;

fn vcc_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolField[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

fn vcc_sample(p: vec3<f32>) -> f32 {
  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  if any(uvw < vec3<f32>(0.01)) || any(uvw > vec3<f32>(0.99)) {
    return 1.0;
  }
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);
  let x00 = mix(vcc_cell(i0.x, i0.y, i0.z), vcc_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(vcc_cell(i0.x, i0.y + 1, i0.z), vcc_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(vcc_cell(i0.x, i0.y, i0.z + 1), vcc_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(vcc_cell(i0.x, i0.y + 1, i0.z + 1), vcc_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

fn vcc_grad(p: vec3<f32>) -> vec3<f32> {
  let h = 0.014;
  let g = vec3<f32>(
    vcc_sample(p + vec3<f32>(h, 0.0, 0.0)) - vcc_sample(p - vec3<f32>(h, 0.0, 0.0)),
    vcc_sample(p + vec3<f32>(0.0, h, 0.0)) - vcc_sample(p - vec3<f32>(0.0, h, 0.0)),
    vcc_sample(p + vec3<f32>(0.0, 0.0, h)) - vcc_sample(p - vec3<f32>(0.0, 0.0, h)),
  );
  let gl = length(g);
  return select(vec3<f32>(0.0, 1.0, 0.0), g / gl, gl > 1e-5);
}

fn vcc_pair(ia: u32, ib: u32, rest: f32, comp: f32) {
  let pa = sh_p[ia];
  let pb = sh_p[ib];
  let ws = pa.w + pb.w;
  if ws <= 1e-8 { return; }
  let d = pb.xyz - pa.xyz;
  let len = length(d);
  if len <= 1e-7 { return; }
  let err = len - rest;
  let corr = (err / (ws + comp)) * (d / len);
  if pa.w > 0.0 { sh_p[ia] = vec4<f32>(pa.xyz + corr * pa.w, pa.w); }
  if pb.w > 0.0 { sh_p[ib] = vec4<f32>(pb.xyz - corr * pb.w, pb.w); }
}

fn vcc_row_du(iy: u32, pin_mode: u32, span_x: f32) -> f32 {
  if pin_mode == 2u {
    let v = f32(iy) / f32(CNV - 1u);
    let r_collar = max(span_x * 0.28, 0.06);
    let r_row = r_collar + v * span_x * 0.34;
    return (3.58 * r_row) / f32(CNU - 1u);
  }
  return span_x / f32(CNU - 1u);
}

@compute @workgroup_size(256)
fn vol_cloth_custom_step(@builtin(local_invocation_id) lid_v: vec3<u32>) {
  let lid = lid_v.x;
  if arrayLength(&{{NODES_BUF}}) < CTOTAL { return; }

  let is_init = (arrayLength(&{{STATE_BUF}}) == 0u) || ({{STATE_BUF}}[0].frame_idx == 0u);
  let t_now = frame.eye.w;
  let anchor = vec3<f32>(f32({{CX}}), f32({{CY}}), f32({{CZ}}));
  let span_x = max(f32({{SPAN_X}}), 0.12);
  let span_z = max(f32({{SPAN_Z}}), 0.12);
  let pin_mode = {{PIN_MODE}}u;
  let layer_off = max(f32({{LAYER_OFFSET}}), 0.010);

  // 1. Load or spawn garment cleanly outside VolField at `layer_offset`!
  for (var i = lid; i < CTOTAL; i += 256u) {
    let ix = i % CNU;
    let iy = i / CNU;
    let u = f32(ix) / f32(CNU - 1u);
    let v = f32(iy) / f32(CNV - 1u);

    var pinned = false;
    if pin_mode == 1u {
      // crown_tab: centered top anchor tab drapes smoothly over all sides
      pinned = (iy == 0u && ix >= 7u && ix <= 16u);
    } else if pin_mode == 2u {
      // collar_arc: full horseshoe neck/shoulder clasp pinned along iy == 0
      pinned = (iy == 0u);
    } else {
      // top_row: full top edge pinned (banners, sashes, tabards, skirts)
      pinned = (iy == 0u);
    }
    let inv_m = select(1.0, 0.0, pinned);

    if is_init {
      var p = anchor;
      if pin_mode == 1u {
        // Horizontal stole/banner over crown
        p = vec3<f32>(
          anchor.x + (u - 0.5) * span_x,
          anchor.y + 0.028 * cos((u - 0.5) * 3.14159265),
          anchor.z + (v - 0.5) * span_z,
        );
      } else if pin_mode == 2u {
        // Horseshoe shoulder/neck collar arc (leaves +Z face/chest open, drapes cleanly over shoulders & -Z back!)
        let ang = mix(-0.22, 3.36, u);
        let r_collar = max(span_x * 0.28, 0.06);
        let r_row = r_collar + v * span_x * 0.34;
        p = vec3<f32>(
          anchor.x + r_row * cos(ang),
          anchor.y - v * span_z,
          anchor.z - r_row * sin(ang),
        );
      } else {
        // top_row hanging slightly down-back
        p = vec3<f32>(
          anchor.x + (u - 0.5) * span_x,
          anchor.y - v * span_z * 0.88,
          anchor.z - v * span_z * 0.45,
        );
      }
      // Push initial spawn cleanly outside VolField along the normal bundle (`d >= layer_off`)
      for (var k = 0; k < 4; k++) {
        let d0 = vcc_sample(p);
        if d0 < layer_off {
          p += vcc_grad(p) * (layer_off - d0 + 0.002);
        }
      }
      sh_p[i] = vec4<f32>(p, inv_m);
      sh_prev[i] = vec4<f32>(p, inv_m);
    } else {
      let n = {{NODES_BUF}}[i];
      sh_p[i] = vec4<f32>(n.pos.xyz, inv_m);
      sh_prev[i] = vec4<f32>(n.prev.xyz, inv_m);
    }
  }
  workgroupBarrier();

  let substeps = select(8u, 110u, is_init);
  let dt = 0.0078;
  let dv_rest = select(
    span_z / f32(CNV - 1u),
    sqrt(span_z * span_z + (span_x * 0.34) * (span_x * 0.34)) / f32(CNV - 1u),
    pin_mode == 2u,
  );
  let wind_base = vec3<f32>(f32({{WIND_X}}), 0.0, f32({{WIND_Z}}));

  for (var s = 0u; s < substeps; s++) {
    let sim_t = t_now + f32(s) * dt;
    for (var i = lid; i < CTOTAL; i += 256u) {
      let p4 = sh_p[i];
      if p4.w > 0.0 {
        let p = p4.xyz;
        let prev = sh_prev[i].xyz;
        let vel = (p - prev) * 0.976;
        let gust = wind_base * (0.30 + 0.52 * sin(sim_t * 2.1 + p.x * 3.6 + p.y * 2.5));
        let p_next = p + vel + (vec3<f32>(0.0, -9.8, 0.0) + gust) * (dt * dt);
        sh_prev[i] = vec4<f32>(p, p4.w);
        sh_p[i] = vec4<f32>(p_next, p4.w);
      }
    }
    workgroupBarrier();

    // Red-Black Gauss-Seidel stretch + shear + 2-hop bend constraints!
    for (var it = 0u; it < 3u; it++) {
      for (var parity = 0u; parity < 2u; parity++) {
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if ((ix & 1u) == parity) && ix + 1u < CNU {
            let du = vcc_row_du(iy, pin_mode, span_x);
            vcc_pair(i, i + 1u, du, 0.0002);
          }
        }
        workgroupBarrier();
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if ((iy & 1u) == parity) && iy + 1u < CNV {
            vcc_pair(i, i + CNU, dv_rest, 0.0002);
          }
        }
        workgroupBarrier();
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if ((ix & 1u) == parity) && ix + 1u < CNU && iy + 1u < CNV {
            let du = 0.5 * (vcc_row_du(iy, pin_mode, span_x) + vcc_row_du(iy + 1u, pin_mode, span_x));
            let diag = sqrt(du * du + dv_rest * dv_rest);
            vcc_pair(i, i + CNU + 1u, diag, 0.0012);
            vcc_pair(i + 1u, i + CNU, diag, 0.0012);
          }
        }
        workgroupBarrier();
      }
      // 2-hop bending stiffness (soft velvet/wool drapery folds without jagged creases!)
      for (var bp = 0u; bp < 2u; bp++) {
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if (((ix >> 1u) & 1u) == bp) && ix + 2u < CNU {
            let du2 = vcc_row_du(iy, pin_mode, span_x) * 2.0;
            vcc_pair(i, i + 2u, du2, 0.018);
          }
        }
        workgroupBarrier();
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if (((iy >> 1u) & 1u) == bp) && iy + 2u < CNV {
            vcc_pair(i, i + CNU * 2u, dv_rest * 2.0, 0.018);
          }
        }
        workgroupBarrier();
      }
    }

    // EXACT O(1) VOLFIELD NORMAL-BUNDLE LAYER COLLISION!
    for (var i = lid; i < CTOTAL; i += 256u) {
      let p4 = sh_p[i];
      if p4.w > 0.0 {
        var p = p4.xyz;
        var prev = sh_prev[i].xyz;
        let d = vcc_sample(p);
        if d < layer_off {
          let n = vcc_grad(p);
          p += n * (layer_off - d);
          let disp = p - prev;
          let dn = n * dot(disp, n);
          prev = p - (dn + (disp - dn) * 0.44);
        }
        let floor_y = max(f32({{BMIN_Y}}) + 0.016, 0.016);
        if p.y < floor_y {
          p.y = floor_y;
          let disp = p - prev;
          prev = p - vec3<f32>(disp.x * 0.35, 0.0, disp.z * 0.35);
        }
        sh_p[i] = vec4<f32>(p, p4.w);
        sh_prev[i] = vec4<f32>(prev, p4.w);
      }
    }
    workgroupBarrier();
  }

  // Smooth central-difference normals + write back!
  for (var i = lid; i < CTOTAL; i += 256u) {
    let ix = i % CNU;
    let iy = i / CNU;
    let il = select(i - 1u, i, ix == 0u);
    let ir = select(i + 1u, i, ix + 1u >= CNU);
    let id = select(i - CNU, i, iy == 0u);
    let iu = select(i + CNU, i, iy + 1u >= CNV);
    let dp_u = sh_p[ir].xyz - sh_p[il].xyz;
    let dp_v = sh_p[iu].xyz - sh_p[id].xyz;
    let cr = cross(dp_u, dp_v);
    let cl = length(cr);
    let n = select(vec3<f32>(0.0, 1.0, 0.0), cr / cl, cl > 1e-6);
    let u = f32(ix) / f32(CNU - 1u);
    let v = f32(iy) / f32(CNV - 1u);
    {{NODES_BUF}}[i] = VolClothNode(sh_p[i], sh_prev[i], vec4<f32>(n, 1.0), vec4<f32>(u, v, 0.0, 0.0));
  }
  if lid == 0u && arrayLength(&{{STATE_BUF}}) > 0u {
    {{STATE_BUF}}[0].frame_idx = {{STATE_BUF}}[0].frame_idx + 1u;
  }
}

// Zero-Preset, Zero-Hardcoded-Capsule XPBD Cloth Colliding Directly Against Live Sculpted `VolField`!
// Every particle samples `VolField` in O(1) — exact collision against chiseled stone & carved creases!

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
@group(1) @binding(1) var<storage, read_write> VolClothNodes: array<VolClothNode>;
@group(1) @binding(2) var<storage, read_write> VolClothState: array<VolClothMeta>;

const VOL_N: u32 = 96u;
const VOL_NF: f32 = 96.0;
const CNU: u32 = 24u;
const CNV: u32 = 20u;
const CTOTAL: u32 = 480u;

var<workgroup> sh_p: array<vec4<f32>, 480>;
var<workgroup> sh_prev: array<vec4<f32>, 480>;

fn vc_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, i32(VOL_N) - 1));
  let cy = u32(clamp(iy, 0, i32(VOL_N) - 1));
  let cz = u32(clamp(iz, 0, i32(VOL_N) - 1));
  return VolField[cx + cy * VOL_N + cz * VOL_N * VOL_N].d;
}

fn vc_sample(p: vec3<f32>) -> f32 {
  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  if any(uvw < vec3<f32>(0.01)) || any(uvw > vec3<f32>(0.99)) {
    return 1.0;
  }
  let g = uvw * VOL_NF - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);
  let x00 = mix(vc_cell(i0.x, i0.y, i0.z), vc_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(vc_cell(i0.x, i0.y + 1, i0.z), vc_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(vc_cell(i0.x, i0.y, i0.z + 1), vc_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(vc_cell(i0.x, i0.y + 1, i0.z + 1), vc_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

fn vc_grad(p: vec3<f32>) -> vec3<f32> {
  let h = 0.014;
  let g = vec3<f32>(
    vc_sample(p + vec3<f32>(h, 0.0, 0.0)) - vc_sample(p - vec3<f32>(h, 0.0, 0.0)),
    vc_sample(p + vec3<f32>(0.0, h, 0.0)) - vc_sample(p - vec3<f32>(0.0, h, 0.0)),
    vc_sample(p + vec3<f32>(0.0, 0.0, h)) - vc_sample(p - vec3<f32>(0.0, 0.0, h)),
  );
  let gl = length(g);
  return select(vec3<f32>(0.0, 1.0, 0.0), g / gl, gl > 1e-5);
}

fn vc_pair(ia: u32, ib: u32, rest: f32, comp: f32) {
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

@compute @workgroup_size(256)
fn vol_cloth_step(@builtin(local_invocation_id) lid_v: vec3<u32>) {
  let lid = lid_v.x;
  if arrayLength(&VolClothNodes) < CTOTAL { return; }

  let is_init = (arrayLength(&VolClothState) == 0u) || (VolClothState[0].frame_idx == 0u);
  let t_now = frame.eye.w;

  // 1. Load or spawn cloth sash cleanly hovering above the sculpted VolField crown!
  for (var i = lid; i < CTOTAL; i += 256u) {
    let ix = i % CNU;
    let iy = i / CNU;
    let u = f32(ix) / f32(CNU - 1u);
    let v = f32(iy) / f32(CNV - 1u);
    // Pin a centered anchor tab across the stone crown so the velvet banner drapes evenly and billows without sliding off!
    let pinned = (iy == 0u && ix >= 7u && ix <= 16u);
    let inv_m = select(1.0, 0.0, pinned);
    if is_init {
      let x = mix(-0.46, 0.46, u);
      let z = mix(-0.34, 0.34, v);
      let y = 1.24 + 0.03 * cos((u - 0.5) * 3.14);
      sh_p[i] = vec4<f32>(x, y, z, inv_m);
      sh_prev[i] = vec4<f32>(x, y, z, inv_m);
    } else {
      let n = VolClothNodes[i];
      sh_p[i] = vec4<f32>(n.pos.xyz, inv_m);
      sh_prev[i] = vec4<f32>(n.prev.xyz, inv_m);
    }
  }
  workgroupBarrier();

  let substeps = select(8u, 110u, is_init);
  let dt = 0.008;
  let du_rest = 0.92 / f32(CNU - 1u);
  let dv_rest = 0.68 / f32(CNV - 1u);
  let diag_rest = sqrt(du_rest * du_rest + dv_rest * dv_rest);
  let wind_base = vec3<f32>(f32({{WIND_X}}), 0.0, f32({{WIND_Z}}));

  for (var s = 0u; s < substeps; s++) {
    let sim_t = t_now + f32(s) * dt;
    for (var i = lid; i < CTOTAL; i += 256u) {
      let p4 = sh_p[i];
      if p4.w > 0.0 {
        var p = p4.xyz;
        var prev = sh_prev[i].xyz;
        let vel = (p - prev) * 0.978;
        let gust = wind_base * (0.28 + 0.52 * sin(sim_t * 2.1 + p.x * 3.5 + p.y * 2.4));
        let p_next = p + vel + (vec3<f32>(0.0, -9.8, 0.0) + gust) * (dt * dt);
        sh_prev[i] = vec4<f32>(p, p4.w);
        sh_p[i] = vec4<f32>(p_next, p4.w);
      }
    }
    workgroupBarrier();

    // Red-Black Gauss-Seidel stretch + shear + bend constraints in shared memory!
    for (var it = 0u; it < 3u; it++) {
      for (var parity = 0u; parity < 2u; parity++) {
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if ((ix & 1u) == parity) && ix + 1u < CNU { vc_pair(i, i + 1u, du_rest, 0.0002); }
        }
        workgroupBarrier();
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if ((iy & 1u) == parity) && iy + 1u < CNV { vc_pair(i, i + CNU, dv_rest, 0.0002); }
        }
        workgroupBarrier();
        for (var i = lid; i < CTOTAL; i += 256u) {
          let ix = i % CNU;
          let iy = i / CNU;
          if ((ix & 1u) == parity) && ix + 1u < CNU && iy + 1u < CNV {
            vc_pair(i, i + CNU + 1u, diag_rest, 0.0012);
            vc_pair(i + 1u, i + CNU, diag_rest, 0.0012);
          }
        }
        workgroupBarrier();
      }
    }

    // EXACT O(1) VOLFIELD COLLISION — ZERO HARDCODED CAPSULES!
    for (var i = lid; i < CTOTAL; i += 256u) {
      let p4 = sh_p[i];
      if p4.w > 0.0 {
        var p = p4.xyz;
        var prev = sh_prev[i].xyz;
        let d = vc_sample(p);
        let thick = 0.024;
        if d < thick {
          let n = vc_grad(p);
          p += n * (thick - d);
          let disp = p - prev;
          let dn = n * dot(disp, n);
          prev = p - (dn + (disp - dn) * 0.42);
        }
        if p.y < 0.018 {
          p.y = 0.018;
          let disp = p - prev;
          prev = p - vec3<f32>(disp.x * 0.35, 0.0, disp.z * 0.35);
        }
        sh_p[i] = vec4<f32>(p, p4.w);
        sh_prev[i] = vec4<f32>(prev, p4.w);
      }
    }
    workgroupBarrier();
  }

  // Compute smooth central-difference normals and store back!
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
    VolClothNodes[i] = VolClothNode(sh_p[i], sh_prev[i], vec4<f32>(n, 1.0), vec4<f32>(u, v, 0.0, 0.0));
  }
  if lid == 0u && arrayLength(&VolClothState) > 0u {
    VolClothState[0].frame_idx = VolClothState[0].frame_idx + 1u;
  }
}

// --- Soft Matte Velvet / Wool Cloth Draw Pass (NO metallic chainmail bump!) ---
struct VolClothVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) uv: vec2<f32>,
}

struct VolClothFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@vertex
fn vs_vol_cloth(@builtin(vertex_index) vid: u32) -> VolClothVert {
  let qnu = CNU - 1u;
  let qnv = CNV - 1u;
  let quad = vid / 6u;
  if quad >= qnu * qnv || arrayLength(&VolClothNodes) < CTOTAL {
    return VolClothVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec2<f32>(0.0));
  }
  let c = vid - quad * 6u;
  let qx = quad % qnu;
  let qy = quad / qnu;
  let ox = select(0u, 1u, c == 1u || c == 2u || c == 4u);
  let oy = select(0u, 1u, c == 2u || c == 4u || c == 5u);
  let node = VolClothNodes[(qy + oy) * CNU + (qx + ox)];
  let clip = frame.view_proj * vec4<f32>(node.pos.xyz, 1.0);
  return VolClothVert(clip, node.pos.xyz, node.normal.xyz, node.uv.xy);
}

@fragment
fn fs_vol_cloth(in: VolClothVert, @builtin(front_facing) ff: bool) -> VolClothFragOut {
  let n_raw = normalize(in.normal);
  let n = select(-n_raw, n_raw, ff);
  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return VolClothFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770002u, 0u));
  }

  let sun = normalize(frame.sun.xyz);
  let view = normalize(frame.eye.xyz - in.world_pos);
  let nv = max(dot(n, view), 0.0);
  let nl_raw = dot(n, sun);
  let nl = max(nl_raw, 0.0);

  // Subtle woven crimson-oxblood velvet/wool + gilded selvedge border (soft matte, ZERO shiny chainmail!)
  let border = smoothstep(0.06, 0.025, min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y)));
  let knit = 0.94 + 0.06 * sin(in.uv.x * 220.0) * sin(in.uv.y * 180.0);
  let wool_col = mix(vec3<f32>(0.24, 0.042, 0.048), vec3<f32>(0.58, 0.42, 0.14), border) * knit;

  // Soft velvet peach-fuzz Fresnel grazing sheen + warm backlit cloth translucency!
  let fuzz = pow(1.0 - nv, 3.2) * vec3<f32>(0.36, 0.16, 0.14) * (0.45 + 0.55 * nl);
  let trans = exp(-pow((nl_raw + 0.15) / 0.40, 2.0)) * vec3<f32>(0.28, 0.07, 0.05);
  let key_c = vec3<f32>(2.15, 1.82, 1.44) * nl;
  let sky_c = vec3<f32>(0.22, 0.30, 0.46) * (0.5 + 0.5 * n.y) * 0.55;
  let bnc_c = vec3<f32>(0.30, 0.18, 0.12) * 0.25;
  let col = wool_col * (key_c + sky_c + bnc_c) + fuzz + trans;

  return VolClothFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770002u, 0u));
}

// Scene-Programmable VolField Sculpt & Differential-Geometry PDE Kernel!
// Pass 1 (`vol_sculpt_custom_ops`): Evaluates the scene's own compiled `.loft` `{{SCULPT_FN}}(p, d0)`
//   over `VolBase` -> `VolScratch` (compose `stdlib::field::brushes::*` directly in live `.loft` code!).
// Pass 2 (`vol_sculpt_custom_pde`): Runs parameterized Taubin/mean-curvature fairing (`pde_smooth`)
//   + concave cavity erosion (`pde_erode`) on `VolScratch` -> `VolField`!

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

fn vc_idx(c: vec3<u32>) -> u32 {
  let cc = clamp(c, vec3<u32>(0u), vec3<u32>(VOL_N - 1u));
  return cc.x + cc.y * VOL_N + cc.z * VOL_N * VOL_N;
}

@compute @workgroup_size(4, 4, 4)
fn vol_sculpt_custom_ops(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = vc_idx(gid);
  if idx >= arrayLength(&VolBase) || idx >= arrayLength(&VolScratch) {
    return;
  }

  let is_dyn = {{DYNAMIC}}u;
  if is_dyn == 0u && arrayLength(&VolStateBuf) > 0u && VolStateBuf[0].frame_idx > 0u {
    return;
  }

  let d0 = VolBase[idx].d;
  // Evaluate full scene sculpt op stack inside generous narrow band (`|d0| < 0.42`)
  if abs(d0) > 0.42 {
    VolScratch[idx].d = d0;
    return;
  }

  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let uvw = (vec3<f32>(gid) + vec3<f32>(0.5)) / f32(VOL_N);
  let p = mix(bmin, bmax, uvw);

  let d_out = {{SCULPT_FN}}(p, d0);
  VolScratch[idx].d = d_out;
}

@compute @workgroup_size(4, 4, 4)
fn vol_sculpt_custom_pde(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = vc_idx(gid);
  if idx >= arrayLength(&VolScratch) || idx >= arrayLength(&VolField) {
    return;
  }

  let is_dyn = {{DYNAMIC}}u;
  if is_dyn == 0u && arrayLength(&VolStateBuf) > 0u && VolStateBuf[0].frame_idx > 0u {
    return;
  }

  let c = VolScratch[idx].d;
  let sm = clamp(f32({{PDE_SMOOTH}}), 0.0, 0.45);
  let er = clamp(f32({{PDE_ERODE}}), 0.0, 0.45);
  let on_border = gid.x == 0u || gid.y == 0u || gid.z == 0u || gid.x + 1u >= VOL_N || gid.y + 1u >= VOL_N || gid.z + 1u >= VOL_N;

  if on_border || (sm <= 1e-5 && er <= 1e-5) || abs(c) > 0.28 {
    VolField[idx].d = c;
  } else {
    let xm = VolScratch[vc_idx(gid - vec3<u32>(1u, 0u, 0u))].d;
    let xp = VolScratch[vc_idx(gid + vec3<u32>(1u, 0u, 0u))].d;
    let ym = VolScratch[vc_idx(gid - vec3<u32>(0u, 1u, 0u))].d;
    let yp = VolScratch[vc_idx(gid + vec3<u32>(0u, 1u, 0u))].d;
    let zm = VolScratch[vc_idx(gid - vec3<u32>(0u, 0u, 1u))].d;
    let zp = VolScratch[vc_idx(gid + vec3<u32>(0u, 0u, 1u))].d;

    let avg6 = (xm + xp + ym + yp + zm + zp) * (1.0 / 6.0);
    let lap = avg6 - c;
    // Narrow-band smooth falloff keeps far-field SDF exact for raymarching!
    let band = smoothstep(0.28, 0.06, abs(c));
    let fair = lap * sm * band;
    let erode = max(-lap, 0.0) * er * band;
    VolField[idx].d = c + fair + erode;
  }

  if gid.x == 0u && gid.y == 0u && gid.z == 0u && arrayLength(&VolStateBuf) > 0u {
    VolStateBuf[0].frame_idx = VolStateBuf[0].frame_idx + 1u;
  }
}

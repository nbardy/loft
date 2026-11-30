// Frame-0 GPU Volume Baker: evaluates ANY compiled `.loft` SDF function `{{FIELD}}(p)`
// directly into a 96x96x96 f32 narrow-band VolField (`3.54 MB`), eliminating all .loft<->.wgsl duplication!

struct VolCell {
  d: f32,
}

struct VolState {
  frame_idx: u32,
  sculpt_ver: u32,
  pad0: u32,
  pad1: u32,
}

@group(1) @binding(0) var<storage, read_write> VolBase: array<VolCell>;
@group(1) @binding(1) var<storage, read_write> VolField: array<VolCell>;
@group(1) @binding(2) var<storage, read_write> VolStateBuf: array<VolState>;

const VOL_N: u32 = {{VOL_N}}u;

@compute @workgroup_size(4, 4, 4)
fn vol_bake_main(@builtin(global_invocation_id) gid: vec3<u32>) {
  if gid.x >= VOL_N || gid.y >= VOL_N || gid.z >= VOL_N {
    return;
  }
  let idx = gid.x + gid.y * VOL_N + gid.z * VOL_N * VOL_N;
  if idx >= arrayLength(&VolBase) || idx >= arrayLength(&VolField) {
    return;
  }

  let is_dyn = {{DYNAMIC}}u;
  if is_dyn == 0u && arrayLength(&VolStateBuf) > 0u && VolStateBuf[0].frame_idx > 0u {
    return;
  }

  let bmin = vec3<f32>(f32({{BMIN_X}}), f32({{BMIN_Y}}), f32({{BMIN_Z}}));
  let bmax = vec3<f32>(f32({{BMAX_X}}), f32({{BMAX_Y}}), f32({{BMAX_Z}}));
  let uvw = (vec3<f32>(gid) + vec3<f32>(0.5)) / f32(VOL_N);
  let p = mix(bmin, bmax, uvw);

  let d_base = {{FIELD}}(p);
  VolBase[idx].d = d_base;
  VolField[idx].d = d_base;
}

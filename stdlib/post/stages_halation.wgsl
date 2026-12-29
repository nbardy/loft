// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 Vision3 5x5 radial exponential PSF optical halation barrier.
//@import "optics.wgsl" as opt

// 2=halo_gain
@group(1) @binding(5) var<storage, read> PrintControls: array<f32>;
const HALO_THRESH: f32 = 0.90;
const HALO_CLAMP: f32 = 16.0;
const HALO_GREEN: f32 = 0.24;
const HALO_BLUE: f32 = 0.03;

@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn stage_halation(@builtin(global_invocation_id) gid: vec3u) {
  let dst_dims = textureDimensions(Dst);
  if gid.x >= dst_dims.x || gid.y >= dst_dims.y {
    return;
  }
  let src_dims = vec2i(textureDimensions(Src));
  let max_px = max(src_dims - vec2i(1), vec2i(0));
  let px = vec2i(gid.xy);
  var accum = vec3f(0.0);
  var w_sum = 0.0;
  for (var dy: i32 = -2; dy <= 2; dy = dy + 1) {
    for (var dx: i32 = -2; dx <= 2; dx = dx + 1) {
      let off = vec2f(f32(dx), f32(dy));
      let w = exp(-length(off) / 1.85);
      let sample_px = clamp(px + vec2i(dx, dy), vec2i(0), max_px);
      let raw = textureLoad(Src, sample_px, 0).rgb;
      accum = accum + opt::optics_halation_energy(raw, HALO_THRESH, HALO_CLAMP) * w;
      w_sum = w_sum + w;
    }
  }
  let energy = accum / max(w_sum, 1e-6);
  let halo = opt::optics_halation_tint(energy, PrintControls[2], HALO_GREEN, HALO_BLUE);
  textureStore(Dst, px, vec4f(halo, 0.0));
}

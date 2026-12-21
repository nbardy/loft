// SPDX-License-Identifier: Apache-2.0
// Hero v2.1 barrier-split `fuse -> ColorHdr` post DAG with override specialization.

override GAIN: f32 = 1.1;

@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;

fn expose(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * max(GAIN, 0.0), p.a);
}

fn warm_grade(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  return vec4f(c * vec3f(1.05, 1.00, 0.94), p.a);
}

@compute @workgroup_size(8, 8)
fn blur_halo(@builtin(global_invocation_id) gid: vec3u) {
  let dst_dims = textureDimensions(Dst);
  if gid.x >= dst_dims.x || gid.y >= dst_dims.y { return; }
  let max_px = max(vec2i(textureDimensions(Src)) - vec2i(1), vec2i(0));
  let px = vec2i(gid.xy);
  var sum = vec3f(0.0);
  for (var dy: i32 = -1; dy <= 1; dy = dy + 1) {
    for (var dx: i32 = -1; dx <= 1; dx = dx + 1) {
      let sp = clamp(px + vec2i(dx, dy), vec2i(0), max_px);
      sum = sum + max(textureLoad(Src, sp, 0).rgb - vec3f(0.85), vec3f(0.0));
    }
  }
  textureStore(Dst, px, vec4f((sum / 9.0) * vec3f(0.45, 0.22, 0.08), 1.0));
}

fn soft_shoulder(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  return vec4f(c / (vec3f(1.0) + 0.12 * c), p.a);
}

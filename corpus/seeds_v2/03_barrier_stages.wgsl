// SPDX-License-Identifier: Apache-2.0
// Barrier-split `fuse { |> }` stages with a 3x3 neighborhood `@compute` bloom kernel.

struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var Src: texture_2d<f32>;
@group(3) @binding(2) var Dst: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn gen_plate(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let base = mix(vec3f(0.08, 0.16, 0.30), vec3f(0.32, 0.28, 0.24), uv.y);
  let d = uv - vec2f(0.36, 0.40);
  let core = vec3f(6.5, 4.6, 2.4) * exp(-dot(d, d) / 0.004);
  textureStore(BeautyOut, vec2i(gid.xy), vec4f(max(base + core, vec3f(0.0)), 1.0));
}

fn expose(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * 1.15, p.a);
}

fn lift_gamma(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let shoulder = c / (vec3f(1.0) + 0.18 * c);
  return vec4f(shoulder * vec3f(1.02, 0.99, 0.96), p.a);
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
      let raw = max(textureLoad(Src, sp, 0).rgb - vec3f(0.75), vec3f(0.0));
      sum = sum + raw;
    }
  }
  let bloom = (sum / 9.0) * vec3f(0.55, 0.28, 0.12);
  textureStore(Dst, px, vec4f(bloom, 1.0));
}

fn tone_present(p: vec4f, ctx: PixelCtx) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let mapped = c / (c + vec3f(1.0));
  let d = ctx.uv - vec2f(0.5);
  let vig = clamp(1.0 - 0.25 * dot(d, d), 0.72, 1.0);
  let lin = clamp(mapped * vig, vec3f(0.0), vec3f(1.0));
  return vec4f(pow(max(lin, vec3f(1e-6)), vec3f(1.0 / 2.2)), 1.0);
}

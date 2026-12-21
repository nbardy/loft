// SPDX-License-Identifier: Apache-2.0
// Pipeline override specialization kernel (import-time uppercase + per-pass lowercase overrides).

override GAIN: f32 = 1.0;
override BANDS: u32 = 4u;
override tint_mix: f32 = 0.2;

@group(3) @binding(0) var DstImg: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var SrcImg: texture_2d<f32>;

@compute @workgroup_size(8, 8)
fn render_bands(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(DstImg);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let bands_f = f32(max(BANDS, 1u));
  let q = floor(uv.x * bands_f) / bands_f;
  let warm = vec3f(0.92, 0.56, 0.28);
  let cool = vec3f(0.24, 0.52, 0.86);
  let c = mix(cool, warm, clamp(q + tint_mix * (uv.y - 0.5), 0.0, 1.0)) * max(GAIN, 0.0);
  let mapped = c / (vec3f(1.0) + c);
  textureStore(DstImg, vec2i(gid.xy), vec4f(mapped, 1.0));
}

@vertex
fn vs_quad(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_present(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(SrcImg));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let c = textureLoad(SrcImg, px, 0).rgb;
  return vec4f(pow(clamp(c, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2)), 1.0);
}

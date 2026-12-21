// SPDX-License-Identifier: Apache-2.0
// Companion visual chart shader sharing identical `aces_fit` + `srgb_encode` math with Seed 09 tests.

@group(3) @binding(0) var DstImg: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var SrcImg: texture_2d<f32>;

fn srgb_encode(lin: vec3f) -> vec3f {
  let c = max(lin, vec3f(0.0));
  let hi = 1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055;
  return select(12.92 * c, hi, c > vec3f(0.0031308));
}

fn aces_fit(c: vec3f) -> vec3f {
  let x = max(c, vec3f(0.0));
  let num = x * (2.51 * x + vec3f(0.03));
  let den = x * (2.43 * x + vec3f(0.59)) + vec3f(0.14);
  return clamp(num / den, vec3f(0.0), vec3f(1.0));
}

@compute @workgroup_size(8, 8)
fn gen_chart(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(DstImg);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let ev = exp2(mix(-4.0, 3.0, uv.x));
  let hue = mix(vec3f(0.95, 0.42, 0.24), vec3f(0.24, 0.62, 0.96), uv.y);
  let hdr = hue * ev;
  textureStore(DstImg, vec2i(gid.xy), vec4f(aces_fit(hdr), 1.0));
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
  return vec4f(srgb_encode(clamp(c, vec3f(0.0), vec3f(1.0))), 1.0);
}

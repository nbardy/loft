// SPDX-License-Identifier: Apache-2.0
// Pure 3-stage pointwise post pipeline for `fuse { |> }` + `PixelCtx`.

struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn gen_plate(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(BeautyOut);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let uv = (vec2f(gid.xy) + vec2f(0.5)) / max(vec2f(dims), vec2f(1.0));
  let sky = mix(vec3f(0.12, 0.24, 0.46), vec3f(0.52, 0.42, 0.34), uv.y);
  let d = uv - vec2f(0.42, 0.38);
  let sun = vec3f(4.2, 3.0, 1.8) * exp(-dot(d, d) / 0.008);
  textureStore(BeautyOut, vec2i(gid.xy), vec4f(max(sky + sun, vec3f(0.0)), 1.0));
}

fn expose(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * 1.25, p.a);
}

fn filmic_grade(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let mapped = c / (c + vec3f(0.85));
  return vec4f(mapped * vec3f(1.04, 1.00, 0.94), p.a);
}

fn encode_srgb(p: vec4f, ctx: PixelCtx) -> vec4f {
  let d = ctx.uv - vec2f(0.5);
  let vig = clamp(1.0 - 0.35 * dot(d, d), 0.65, 1.0);
  let lin = clamp(p.rgb * vig, vec3f(0.0), vec3f(1.0));
  return vec4f(pow(max(lin, vec3f(1e-6)), vec3f(1.0 / 2.2)), 1.0);
}

// SPDX-License-Identifier: Apache-2.0
// Standalone @group(0) @binding(0) FrameUniform ABI & camera ray helper for `use wgsl` modules.
// Byte-identical to `stdlib/core/prelude.wgsl` (zero template holes).

struct Frame {
  view_proj: mat4x4<f32>,
  inv_view_proj: mat4x4<f32>,
  eye: vec4<f32>,
  sun: vec4<f32>,
  size: vec4<u32>,
  cold: vec4<u32>,
  light_vp: mat4x4<f32>,
}

@group(0) @binding(0) var<uniform> frame: Frame;

const LOFT_EMPTY: u32 = 0xffffffffu;

// Camera ray through pixel coordinates (pixel units, center at +0.5).
// Reads frame.size, frame.inv_view_proj, and frame.eye.xyz (does NOT read frame.eye.w clock -> Det).
fn loft_ray(px: vec2<f32>) -> vec3<f32> {
  let ndc = vec2<f32>(px.x / f32(frame.size.x) * 2.0 - 1.0, 1.0 - px.y / f32(frame.size.y) * 2.0);
  let far = frame.inv_view_proj * vec4<f32>(ndc, 1.0, 1.0);
  return normalize(far.xyz / far.w - frame.eye.xyz);
}

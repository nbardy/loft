// SPDX-License-Identifier: Apache-2.0
// Standalone WGSL math helper library imported via `//@import` in `smoke_use_wgsl_entry.wgsl`.

fn gain_curve(c: vec3f, gain: f32) -> vec3f {
  let scaled = max(c, vec3f(0.0)) * gain;
  return scaled / (vec3f(1.0) + scaled);
}

fn palette_band(t: f32) -> vec3f {
  let a = vec3f(0.45, 0.50, 0.55);
  let b = vec3f(0.40, 0.38, 0.35);
  let phase = vec3f(0.0, 0.33, 0.67) + vec3f(t);
  return max(a + b * cos(6.2831853 * phase), vec3f(0.0));
}

// SPDX-License-Identifier: Apache-2.0
// Pure WGSL helper library imported via `//@import` in `01_entry.wgsl`.

fn band_rgb(t: f32) -> vec3f {
  let a = vec3f(0.46, 0.50, 0.54);
  let b = vec3f(0.38, 0.36, 0.34);
  let phase = vec3f(0.0, 0.33, 0.67) + vec3f(t);
  return max(a + b * cos(6.2831853 * phase), vec3f(0.0));
}

fn tone_curve(c: vec3f) -> vec3f {
  let v = max(c, vec3f(0.0)) * 1.25;
  return v / (vec3f(1.0) + v);
}

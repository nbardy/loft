// SPDX-License-Identifier: Apache-2.0
// Standalone Seam C real-GPU compute test suite executed via `loft test-gpu --json`.
// Zero `//@import` directives and zero template holes.

@group(0) @binding(0) var<storage, read> test_in: array<f32>;
@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;

fn is_finite_f32(x: f32) -> bool {
  return (bitcast<u32>(x) & 0x7f800000u) != 0x7f800000u;
}

fn record_err(err: f32) {
  if is_finite_f32(err) {
    test_out[1] = max(test_out[1], err);
  }
}

fn fail_assert(id: u32, err: f32, actual: f32, expected: f32) {
  if test_out[0] == 0.0 {
    test_out[0] = f32(id);
    test_out[2] = actual;
    test_out[3] = expected;
  }
  record_err(err);
}

fn check_near(id: u32, actual: f32, expected: f32, tol: f32) {
  if !is_finite_f32(actual) || !is_finite_f32(expected) {
    fail_assert(id, tol + 1.0, actual, expected);
    return;
  }
  let err = abs(actual - expected);
  record_err(err);
  if err > tol {
    fail_assert(id, err, actual, expected);
  }
}

fn check_true(id: u32, cond: bool, actual: f32, expected: f32) {
  if !cond {
    fail_assert(id, abs(actual - expected) + 1.0, actual, expected);
  }
}

fn srgb_encode(lin: vec3f) -> vec3f {
  let c = max(lin, vec3f(0.0));
  let hi = 1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055;
  return select(12.92 * c, hi, c > vec3f(0.0031308));
}

fn srgb_decode(srgb: vec3f) -> vec3f {
  let s = max(srgb, vec3f(0.0));
  let hi = pow(max((s + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4));
  return select(s / 12.92, hi, s > vec3f(0.04045));
}

fn luma709(c: vec3f) -> f32 {
  return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

fn aces_fit(c: vec3f) -> vec3f {
  let x = max(c, vec3f(0.0));
  let num = x * (2.51 * x + vec3f(0.03));
  let den = x * (2.43 * x + vec3f(0.59)) + vec3f(0.14);
  return clamp(num / den, vec3f(0.0), vec3f(1.0));
}

@compute @workgroup_size(1)
fn test_srgb_roundtrip() {
  test_out[4] = f32(arrayLength(&test_in));
  let samples = array<f32, 9>(0.0, 0.001, 0.003, 0.01, 0.05, 0.18, 0.5, 0.85, 1.0);
  for (var i = 0u; i < 9u; i = i + 1u) {
    let x = vec3f(samples[i]);
    let rt = srgb_decode(srgb_encode(x));
    check_near(i + 1u, rt.x, x.x, 1e-4);
  }
}

@compute @workgroup_size(1)
fn test_luma_weights() {
  test_out[4] = f32(arrayLength(&test_in));
  check_near(1u, luma709(vec3f(1.0)), 1.0, 1e-6);
  check_near(2u, luma709(vec3f(0.0)), 0.0, 1e-6);
  check_near(3u, luma709(vec3f(1.0, 0.0, 0.0)), 0.2126, 1e-6);
  check_near(4u, luma709(vec3f(0.0, 1.0, 0.0)), 0.7152, 1e-6);
  check_near(5u, luma709(vec3f(0.0, 0.0, 1.0)), 0.0722, 1e-6);
}

@compute @workgroup_size(1)
fn test_aces_monotonic() {
  test_out[4] = f32(arrayLength(&test_in));
  let pts = array<f32, 6>(0.0, 0.18, 0.5, 1.0, 2.0, 4.0);
  var prev = aces_fit(vec3f(pts[0])).x;
  check_true(1u, prev >= 0.0 && prev <= 1.0, prev, 0.0);
  for (var i = 1u; i < 6u; i = i + 1u) {
    let cur = aces_fit(vec3f(pts[i])).x;
    check_true(10u + i, cur > prev && cur >= 0.0 && cur <= 1.0, cur, prev);
    prev = cur;
  }
  let top = aces_fit(vec3f(10.0)).x;
  check_true(20u, top >= prev && top <= 1.0, top, 1.0);
}

// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 pointwise linear HDR grading stages (zero template holes, branchless).

// 0=exposure_ev, 1=grade_gamma
@group(1) @binding(5) var<storage, read> PrintControls: array<f32>;
const GRADE_PIVOT: f32 = 0.34;
const SHADOW_COOL: f32 = 0.28;
const VIBRANCE_AMT: f32 = 0.12;

fn grade_luma(c: vec3f) -> f32 {
  return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

// Stage 1: Linear scene-referred exposure trim in EV stops.
fn stage_exposure(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * exp2(PrintControls[0]), p.a);
}

// Stage 2: Branchless pivot-anchored linear contrast + cool steel shadow density.
// Matches Stage A tone-shaping intent without branching so clusters stay under cost caps.
fn stage_grade_linear(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let y = max(grade_luma(rgb), 0.0);
  let pivot = max(GRADE_PIVOT, 1e-3);
  let gamma = select(1.0, PrintControls[1], PrintControls[1] > 0.0);
  let dark = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
  let rel = max(y, 1e-4) / pivot;
  let target_y = pivot * pow(rel, gamma);
  let scale = clamp(target_y / max(y, 1e-4), 0.40, 1.35);
  let contrasted = rgb * mix(1.0, scale, dark * 0.85 + 0.15);
  let sh_w = 1.0 - smoothstep(0.02, 0.28, y);
  let cool = clamp(max(SHADOW_COOL, 0.0) * sh_w, 0.0, 1.0);
  let graded = contrasted * mix(vec3f(1.0), vec3f(0.86, 0.95, 1.14), cool);
  return vec4f(max(graded, vec3f(0.0)), p.a);
}

// Optional Stage: Branchless hue-safe selective vibrance in linear light.
fn stage_vibrance(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let y = grade_luma(c);
  let hi = max(c.r, max(c.g, c.b));
  let lo = min(c.r, min(c.g, c.b));
  let sat = (hi - lo) / max(hi, 1e-4);
  let hi_guard = 1.0 - 0.58 * smoothstep(0.58, 1.25, y);
  let gain = 1.0 + VIBRANCE_AMT * (1.0 - sat * 0.72) * hi_guard;
  return vec4f(max(mix(vec3f(y), c, gain), vec3f(0.0)), p.a);
}

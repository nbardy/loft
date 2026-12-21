// SPDX-License-Identifier: Apache-2.0
// Pure WGSL library for directional, depth-gated artistic HDR edge light-wrap (0 bindings, 0 entry points).
//
// Mathematical & contract invariants:
//   - Directional artistic additive delta ONLY (NOT a flux-conserving physical PSF):
//     0 <= delta_c <= clamp(gain, 0, 1) * clamp(tint_c, 0, 1) * max(cap, 0).
//   - Positive excess over center luminance + threshold: uniform fields, equal-luminance
//     taps, dimmer distant taps, invalid depths, and sky receivers produce exact 0.0.
//   - Explicit camera-supplied depth decoding (linear guide, perspective/ortho depth32f, Vis64)
//     using 3-state signed linear depth: z < 0 invalid, z == 0 valid sky, z > 0 finite metres.
//   - Inverse-depth (w = 1/z) affine plane-residual gate rejects continuous sloped planes at
//     interior pixels with a resolved gradient while preserving sharp silhouette steps, 1-px rods, and 1-px sky holes.
//   - Discrete segment guard blocks bright distant donors from jumping over an
//     intervening foreground blocker.
//   - Deterministic f32 fixed antipodal offset pairs with unconditional full-kernel
//     normalization per scale and per chromatic channel (no clock, no frame noise, no dpdx).

struct LightWrapCfg {
  gain: f32,
  depth_thresh: f32,
  inner_px: f32,
  outer_px: f32,
  beta: f32,
  thresh: f32,
  cap: f32,
  chroma_spread: f32,
  tint: vec3f,
  far_sky: f32,
  proj_a: f32,
  proj_b: f32,
  clear_z: f32,
  depth_mode: u32,
}

const LW_INNER_DIRS: array<vec2f, 8> = array<vec2f, 8>(
  vec2f(1.0, 0.0),
  vec2f(-1.0, 0.0),
  vec2f(0.0, 1.0),
  vec2f(0.0, -1.0),
  vec2f(0.70710678, 0.70710678),
  vec2f(-0.70710678, -0.70710678),
  vec2f(0.70710678, -0.70710678),
  vec2f(-0.70710678, 0.70710678),
);

const LW_OUTER_DIRS: array<vec2f, 8> = array<vec2f, 8>(
  vec2f(0.92387953, 0.38268343),
  vec2f(-0.92387953, -0.38268343),
  vec2f(0.38268343, 0.92387953),
  vec2f(-0.38268343, -0.92387953),
  vec2f(-0.38268343, 0.92387953),
  vec2f(0.38268343, -0.92387953),
  vec2f(-0.92387953, 0.38268343),
  vec2f(0.92387953, -0.38268343),
);

fn lw_is_finite(x: f32) -> bool {
  return (bitcast<u32>(x) & 0x7f800000u) != 0x7f800000u;
}

fn lw_safe_f32(x: f32) -> f32 {
  return select(0.0, max(x, 0.0), lw_is_finite(x));
}

fn lw_safe_rgb(c: vec3f) -> vec3f {
  return vec3f(lw_safe_f32(c.r), lw_safe_f32(c.g), lw_safe_f32(c.b));
}

fn lw_luma(c: vec3f) -> f32 {
  return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

// 3-state linear depth decoder: < 0 invalid, == 0 valid sky, > 0 finite distance (m).
fn lw_decode_linear(d_raw: f32, far_sky: f32) -> f32 {
  if !lw_is_finite(d_raw) || d_raw < 0.0 {
    return -1.0;
  }
  if d_raw == 0.0 {
    return 0.0;
  }
  if far_sky > 0.0 && d_raw >= far_sky {
    return 0.0;
  }
  return d_raw;
}

// Explicit camera-supplied depth32f decoder:
//   depth_mode == 0u: standard perspective d = A + B/z, sky when d >= clear_z - 1e-6
//   depth_mode == 1u: reversed/infinite perspective d = A + B/z, sky when d <= clear_z + 1e-6
//   depth_mode == 2u: orthographic affine z = A + B*d, sky when d >= clear_z - 1e-6
fn lw_decode_depth(d_raw: f32, proj_a: f32, proj_b: f32, clear_z: f32, depth_mode: u32) -> f32 {
  if !lw_is_finite(d_raw) || !lw_is_finite(proj_a) || !lw_is_finite(proj_b) || !lw_is_finite(clear_z) {
    return -1.0;
  }
  if depth_mode > 2u || d_raw < 0.0 || d_raw > 1.0 { return -1.0; }
  if depth_mode == 1u {
    if d_raw <= clear_z + 1e-6 {
      return 0.0;
    }
    let denom = d_raw - proj_a;
    if abs(denom) <= 1e-7 {
      return -1.0;
    }
    let z = proj_b / denom;
    if !lw_is_finite(z) || z <= 0.0 {
      return -1.0;
    }
    return z;
  }
  if d_raw >= clear_z - 1e-6 {
    return 0.0;
  }
  if depth_mode == 2u {
    let z = proj_a + proj_b * d_raw;
    if !lw_is_finite(z) || z <= 0.0 {
      return -1.0;
    }
    return z;
  }
  let denom = d_raw - proj_a;
  if abs(denom) <= 1e-7 {
    return -1.0;
  }
  let z = proj_b / denom;
  if !lw_is_finite(z) || z <= 0.0 {
    return -1.0;
  }
  return z;
}

// Stock Vis64 decoder: hit.x == 0xffffffffu is sky (0.0), hit.y is bitcast f32 ray distance.
fn lw_decode_vis64(hit: vec2u) -> f32 {
  if hit.x == 0xffffffffu {
    return 0.0;
  }
  let t = bitcast<f32>(hit.y);
  if !lw_is_finite(t) || t <= 0.0 || t >= 1e5 {
    return -1.0;
  }
  return t;
}

fn lw_inv_depth(z: f32) -> f32 {
  if z <= 0.0 {
    return 0.0;
  }
  return 1.0 / max(z, 1e-4);
}

// Perspective planes are affine in 1/z, orthographic planes in z.
// Both coordinates decrease with distance. Vis64 ray range is approximate.
fn lw_plane(z: f32, ortho: bool) -> f32 {
  return select(lw_inv_depth(z), -z, ortho);
}

fn lw_gradient(c: f32, neg: f32, pos: f32, ortho: bool) -> f32 {
  let a = c - lw_plane(neg, ortho);
  let b = lw_plane(pos, ortho) - c;
  if neg > 0.0 && pos > 0.0 {
    if abs(a-b) < 0.003 * abs(c) { return 0.5 * (a+b); }
    return select(a, b, abs(b) < abs(a));
  }
  // A lone large difference could also be a silhouette.
  if neg > 0.0 && abs(a) < 0.12 * abs(c) { return a; }
  if pos > 0.0 && abs(b) < 0.12 * abs(c) { return b; }
  return 0.0;
}

// Hue-preserving positive excess over center luminance + threshold, strictly bounded in [0, cap].
fn lw_excess_rgb(tap_rgb: vec3f, center_luma: f32, thresh: f32, cap: f32) -> vec3f {
  let c = lw_safe_rgb(tap_rgb);
  let yt = lw_luma(c);
  let excess = max(yt - center_luma - max(thresh, 0.0), 0.0);
  if !(excess > 0.0) || !(cap > 0.0) {
    return vec3f(0.0);
  }
  let exc_rgb = c * (excess / max(yt, 1e-6));
  let peak = max(exc_rgb.r, max(exc_rgb.g, exc_rgb.b));
  if !(peak > 0.0) {
    return vec3f(0.0);
  }
  let c_lim = max(cap, 0.0);
  let scale = c_lim / (c_lim + peak);
  return min(exc_rgb * scale, vec3f(c_lim));
}

// Test ordering separately from the local plane residual. The sky has
// no finite plane coordinate and can donate only to a finite receiver.
fn lw_edge_gate(z0: f32, gw: vec2f, off: vec2i, z: f32, dt_in: f32, ortho: bool) -> f32 {
  if z < 0.0 { return 0.0; }
  if z == 0.0 { return 1.0; }
  let dt = max(dt_in, 0.01);
  if z <= z0 * (1.0 + dt) { return 0.0; }
  let expected = lw_plane(z0, ortho) + dot(gw, vec2f(off));
  let gap = (expected - lw_plane(z, ortho)) / max(abs(expected), 1e-8);
  return smoothstep(0.5*dt, dt, gap) * smoothstep(dt, 2.0*dt, (z-z0)/z0);
}

fn lw_in_bounds(p: vec2i, dims: vec2i) -> bool {
  return p.x >= 0 && p.y >= 0 && p.x < dims.x && p.y < dims.y;
}

fn lw_tap_offset(dir: vec2f, radius_px: f32) -> vec2i {
  let r = max(radius_px, 1.0);
  var off = vec2i(round(dir * r));
  if off.x == 0 && off.y == 0 {
    off = vec2i(select(0, select(-1, 1, dir.x >= 0.0), abs(dir.x) >= abs(dir.y)),
                select(0, select(-1, 1, dir.y >= 0.0), abs(dir.y) > abs(dir.x)));
  }
  return off;
}

fn lw_finalize(inner_rgb: vec3f, outer_rgb: vec3f, cfg: LightWrapCfg) -> vec3f {
  let beta = clamp(cfg.beta, 0.0, 1.0);
  let gain = clamp(cfg.gain, 0.0, 1.0);
  let tint = clamp(cfg.tint, vec3f(0.0), vec3f(1.0));
  let combined = (beta * inner_rgb + (1.0 - beta) * outer_rgb) * tint * gain;
  let bound = min(gain * max(cfg.cap, 0.0), 65000.0);
  return clamp(combined, vec3f(0.0), vec3f(bound));
}

// --- Linear-depth Guide Evaluator (GuideTex.w = linear distance m, 0 or >= far_sky = sky) ---

fn lw_load_linear(guide_tex: texture_2d<f32>, p: vec2i, dims: vec2i, far_sky: f32) -> f32 {
  if !lw_in_bounds(p, dims) {
    return -1.0;
  }
  return lw_decode_linear(textureLoad(guide_tex, p, 0).w, far_sky);
}

fn lw_eval_linear(src_tex: texture_2d<f32>, guide_tex: texture_2d<f32>, px: vec2i, cfg: LightWrapCfg) -> vec3f {
  if !(cfg.gain > 0.0) || !(cfg.cap > 0.0) { return vec3f(0.0); }
  let dims = vec2i(textureDimensions(src_tex));
  let z0 = lw_load_linear(guide_tex, px, dims, cfg.far_sky);
  if z0 <= 0.0 { return vec3f(0.0); }
  let ortho = false;
  let c = lw_plane(z0, ortho);
  let gw = vec2f(
    lw_gradient(c, lw_load_linear(guide_tex, px-vec2i(1,0), dims, cfg.far_sky), lw_load_linear(guide_tex, px+vec2i(1,0), dims, cfg.far_sky), ortho),
    lw_gradient(c, lw_load_linear(guide_tex, px-vec2i(0,1), dims, cfg.far_sky), lw_load_linear(guide_tex, px+vec2i(0,1), dims, cfg.far_sky), ortho)
  );
  let y0 = lw_luma(lw_safe_rgb(textureLoad(src_tex, px, 0).rgb));
  let spread = clamp(cfg.chroma_spread, 0.0, 0.5);
  let channels = select(1u, 3u, spread > 0.0);
  var rings: array<vec3f, 2>;
  for (var r = 0u; r < 2u; r++) {
    for (var ch = 0u; ch < channels; ch++) {
      let scale = select(1.0, 1.0 + (1.0 - f32(ch))*spread, channels == 3u);
      let radius = clamp(select(cfg.inner_px, cfg.outer_px, r == 1u)*scale, 1.0, 32.0);
      var sum = vec3f(0.0);
      var mass = 0.0;
      for (var k = 0u; k < 8u; k++) {
        let off = lw_tap_offset(select(LW_INNER_DIRS[k], LW_OUTER_DIRS[k], r == 1u), radius);
        let weight = exp(-length(vec2f(off))/radius);
        mass += weight;
        let z = lw_load_linear(guide_tex, px+off, dims, cfg.far_sky);
        let gate = lw_edge_gate(z0, gw, off, z, cfg.depth_thresh, ortho);
        if gate <= 0.0 { continue; }
        // Walk every major-axis pixel. Two fractional probes miss thin
        // blockers, including a second layer between receiver and donor.
        let steps = max(abs(off.x), abs(off.y));
        var clear = true;
        for (var j = 1; j < steps; j++) {
          let mid = px + vec2i(round(vec2f(off)*(f32(j)/f32(steps))));
          let d = lw_load_linear(guide_tex, mid, dims, cfg.far_sky);
          if d < 0.0 || (d > 0.0 && (d < z0 || (d > z0*1.01 && (z == 0.0 || d < z*0.99)))) {
            clear = false;
            break;
          }
        }
        if clear {
          sum += weight*gate*lw_excess_rgb(textureLoad(src_tex, px+off, 0).rgb, y0, cfg.thresh, cfg.cap);
        }
      }
      if channels == 1u { rings[r] = sum/mass; }
      else { rings[r][ch] = sum[ch]/mass; }
    }
  }
  return lw_finalize(rings[0], rings[1], cfg);
}

fn lw_load_depth(depth_tex: texture_depth_2d, p: vec2i, dims: vec2i, cfg: LightWrapCfg) -> f32 {
  if !lw_in_bounds(p, dims) {
    return -1.0;
  }
  let d = textureLoad(depth_tex, p, 0);
  return lw_decode_depth(d, cfg.proj_a, cfg.proj_b, cfg.clear_z, cfg.depth_mode);
}

fn lw_eval_depth(src_tex: texture_2d<f32>, depth_tex: texture_depth_2d, px: vec2i, cfg: LightWrapCfg) -> vec3f {
  if !(cfg.gain > 0.0) || !(cfg.cap > 0.0) { return vec3f(0.0); }
  let dims = vec2i(textureDimensions(src_tex));
  let z0 = lw_load_depth(depth_tex, px, dims, cfg);
  if z0 <= 0.0 { return vec3f(0.0); }
  let ortho = cfg.depth_mode == 2u;
  let c = lw_plane(z0, ortho);
  let gw = vec2f(
    lw_gradient(c, lw_load_depth(depth_tex, px-vec2i(1,0), dims, cfg), lw_load_depth(depth_tex, px+vec2i(1,0), dims, cfg), ortho),
    lw_gradient(c, lw_load_depth(depth_tex, px-vec2i(0,1), dims, cfg), lw_load_depth(depth_tex, px+vec2i(0,1), dims, cfg), ortho)
  );
  let y0 = lw_luma(lw_safe_rgb(textureLoad(src_tex, px, 0).rgb));
  let spread = clamp(cfg.chroma_spread, 0.0, 0.5);
  let channels = select(1u, 3u, spread > 0.0);
  var rings: array<vec3f, 2>;
  for (var r = 0u; r < 2u; r++) {
    for (var ch = 0u; ch < channels; ch++) {
      let scale = select(1.0, 1.0 + (1.0 - f32(ch))*spread, channels == 3u);
      let radius = clamp(select(cfg.inner_px, cfg.outer_px, r == 1u)*scale, 1.0, 32.0);
      var sum = vec3f(0.0);
      var mass = 0.0;
      for (var k = 0u; k < 8u; k++) {
        let off = lw_tap_offset(select(LW_INNER_DIRS[k], LW_OUTER_DIRS[k], r == 1u), radius);
        let weight = exp(-length(vec2f(off))/radius);
        mass += weight;
        let z = lw_load_depth(depth_tex, px+off, dims, cfg);
        let gate = lw_edge_gate(z0, gw, off, z, cfg.depth_thresh, ortho);
        if gate <= 0.0 { continue; }
        // Walk every major-axis pixel. Two fractional probes miss thin
        // blockers, including a second layer between receiver and donor.
        let steps = max(abs(off.x), abs(off.y));
        var clear = true;
        for (var j = 1; j < steps; j++) {
          let mid = px + vec2i(round(vec2f(off)*(f32(j)/f32(steps))));
          let d = lw_load_depth(depth_tex, mid, dims, cfg);
          if d < 0.0 || (d > 0.0 && (d < z0 || (d > z0*1.01 && (z == 0.0 || d < z*0.99)))) {
            clear = false;
            break;
          }
        }
        if clear {
          sum += weight*gate*lw_excess_rgb(textureLoad(src_tex, px+off, 0).rgb, y0, cfg.thresh, cfg.cap);
        }
      }
      if channels == 1u { rings[r] = sum/mass; }
      else { rings[r][ch] = sum[ch]/mass; }
    }
  }
  return lw_finalize(rings[0], rings[1], cfg);
}

fn lw_load_vis64(vis_tex: texture_2d<u32>, p: vec2i, dims: vec2i) -> f32 {
  if !lw_in_bounds(p, dims) {
    return -1.0;
  }
  return lw_decode_vis64(textureLoad(vis_tex, p, 0).xy);
}

fn lw_eval_vis64(src_tex: texture_2d<f32>, vis_tex: texture_2d<u32>, px: vec2i, cfg: LightWrapCfg) -> vec3f {
  if !(cfg.gain > 0.0) || !(cfg.cap > 0.0) { return vec3f(0.0); }
  let dims = vec2i(textureDimensions(src_tex));
  let z0 = lw_load_vis64(vis_tex, px, dims);
  if z0 <= 0.0 { return vec3f(0.0); }
  let ortho = false;
  let c = lw_plane(z0, ortho);
  let gw = vec2f(
    lw_gradient(c, lw_load_vis64(vis_tex, px-vec2i(1,0), dims), lw_load_vis64(vis_tex, px+vec2i(1,0), dims), ortho),
    lw_gradient(c, lw_load_vis64(vis_tex, px-vec2i(0,1), dims), lw_load_vis64(vis_tex, px+vec2i(0,1), dims), ortho)
  );
  let y0 = lw_luma(lw_safe_rgb(textureLoad(src_tex, px, 0).rgb));
  let spread = clamp(cfg.chroma_spread, 0.0, 0.5);
  let channels = select(1u, 3u, spread > 0.0);
  var rings: array<vec3f, 2>;
  for (var r = 0u; r < 2u; r++) {
    for (var ch = 0u; ch < channels; ch++) {
      let scale = select(1.0, 1.0 + (1.0 - f32(ch))*spread, channels == 3u);
      let radius = clamp(select(cfg.inner_px, cfg.outer_px, r == 1u)*scale, 1.0, 32.0);
      var sum = vec3f(0.0);
      var mass = 0.0;
      for (var k = 0u; k < 8u; k++) {
        let off = lw_tap_offset(select(LW_INNER_DIRS[k], LW_OUTER_DIRS[k], r == 1u), radius);
        let weight = exp(-length(vec2f(off))/radius);
        mass += weight;
        let z = lw_load_vis64(vis_tex, px+off, dims);
        let gate = lw_edge_gate(z0, gw, off, z, cfg.depth_thresh, ortho);
        if gate <= 0.0 { continue; }
        // Walk every major-axis pixel. Two fractional probes miss thin
        // blockers, including a second layer between receiver and donor.
        let steps = max(abs(off.x), abs(off.y));
        var clear = true;
        for (var j = 1; j < steps; j++) {
          let mid = px + vec2i(round(vec2f(off)*(f32(j)/f32(steps))));
          let d = lw_load_vis64(vis_tex, mid, dims);
          if d < 0.0 || (d > 0.0 && (d < z0 || (d > z0*1.01 && (z == 0.0 || d < z*0.99)))) {
            clear = false;
            break;
          }
        }
        if clear {
          sum += weight*gate*lw_excess_rgb(textureLoad(src_tex, px+off, 0).rgb, y0, cfg.thresh, cfg.cap);
        }
      }
      if channels == 1u { rings[r] = sum/mass; }
      else { rings[r][ch] = sum[ch]/mass; }
    }
  }
  return lw_finalize(rings[0], rings[1], cfg);
}

// SPDX-License-Identifier: Apache-2.0
// Standalone zero-hole `use wgsl` GTAO + 1-bounce GI + joint bilateral resolve (v2).
// Combines `gtao_gi.wgsl` and `gtao_blit.wgsl` into one multi-entry module; per-entry
// `naga::compact` strips unused bindings and overrides automatically.
//@import "../core/frame_uniform.wgsl" as core

@group(1) @binding(0) var HdrRd: texture_2d<f32>;
@group(1) @binding(1) var VisRd: texture_2d<u32>;
@group(1) @binding(2) var GtaoV2Hdr: texture_2d<f32>;

override RADIUS: f32 = 0.25;
override STRENGTH: f32 = 0.72;
override GI_BOUNCE: f32 = 0.28;
override SKY_R: f32 = 0.34;
override SKY_G: f32 = 0.44;
override SKY_B: f32 = 0.62;
override GROUND_R: f32 = 0.24;
override GROUND_G: f32 = 0.17;
override GROUND_B: f32 = 0.12;
override NEIGHBOR_WEIGHT: f32 = 1.0;

@vertex
fn vs_gtao(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  let p = array(vec2<f32>(-1.0, -1.0), vec2<f32>(3.0, -1.0), vec2<f32>(-1.0, 3.0));
  return vec4<f32>(p[i], 0.0, 1.0);
}

// w holds ray distance in metres. Zero marks missing or legacy visibility.
fn gtao_v2_sample(px: vec2<i32>) -> vec4<f32> {
  let hit = textureLoad(VisRd, px, 0).xy;
  let d = bitcast<f32>(hit.y);
  if hit.x == core::LOFT_EMPTY || !(d > 0.0 && d < 1e5) {
    return vec4<f32>(0.0);
  }
  return vec4<f32>(core::frame.eye.xyz + core::loft_ray(vec2<f32>(px) + 0.5) * d, d);
}

fn gtao_v2_tangent(p: vec3<f32>, px: vec2<i32>, stride: vec2<i32>, limit: vec2<i32>) -> vec3<f32> {
  let l = gtao_v2_sample(clamp(px - stride, vec2<i32>(0), limit));
  let r = gtao_v2_sample(clamp(px + stride, vec2<i32>(0), limit));
  let dl = p - l.xyz;
  let dr = r.xyz - p;
  let left = l.w > 0.0 && all(px - stride >= vec2<i32>(0));
  let right = r.w > 0.0 && all(px + stride <= limit);
  if left && (!right || dot(dl, dl) < dot(dr, dr)) {
    return dl;
  }
  return select(vec3<f32>(0.0), dr, right);
}

fn gtao_v2_arc(h: f32, n: f32) -> f32 {
  return 0.25 * (-cos(2.0 * h - n) + cos(n) + 2.0 * h * sin(n));
}

fn gtao_v2_color(pos: vec4<f32>) -> vec4<f32> {
  let limit = vec2<i32>(textureDimensions(HdrRd)) - vec2<i32>(1);
  let px = clamp(vec2<i32>(pos.xy), vec2<i32>(0), limit);
  let hdr = textureLoad(HdrRd, px, 0);
  let center = gtao_v2_sample(px);
  if center.w <= 0.0 {
    return hdr;
  }
  let p = center.xyz;
  let rd = core::loft_ray(pos.xy);
  let view = -rd;
  let cr = cross(
    gtao_v2_tangent(p, px, vec2<i32>(1, 0), limit),
    gtao_v2_tangent(p, px, vec2<i32>(0, 1), limit),
  );
  var n = view;
  if dot(cr, cr) >= 1e-18 {
    n = normalize(cr) * select(-1.0, 1.0, dot(cr, view) >= 0.0);
  }
  let ray_dx = core::loft_ray(pos.xy + vec2<f32>(1.0, 0.0)) - rd;
  let right = normalize(ray_dx - view * dot(ray_dx, view));
  let up = normalize(cross(view, right));
  let radius = max(RADIUS, 1e-3);
  let rad_px = clamp(radius / max(length(ray_dx) * center.w, 1e-5), 3.0, 32.0);
  let ign = fract(52.9829189 * fract(dot(vec2<f32>(px), vec2<f32>(0.06711056, 0.00583715))));
  let jitter = fract(52.9829189 * fract(dot(vec2<f32>(px) + vec2<f32>(17.0, 31.0), vec2<f32>(0.06711056, 0.00583715))));
  var ao_sum = 0.0;
  var ao_norm = 0.0;
  var bent = vec3<f32>(0.0);
  for (var s = 0u; s < 3u; s++) {
    let phi = (ign + f32(s) * 0.33333334) * 3.14159265;
    let dir = vec2<f32>(cos(phi), sin(phi));
    let tangent = right * dir.x - up * dir.y;
    let ortho = normalize(cross(view, tangent));
    let proj = n - ortho * dot(n, ortho);
    let weight = max(length(proj), 1e-5);
    let angle = select(-1.0, 1.0, dot(proj, tangent) >= 0.0) * acos(clamp(dot(proj, view) / weight, -1.0, 1.0));
    var horizon = vec2<f32>(-1.0);
    for (var side = 0u; side < 2u; side++) {
      let sign_dir = select(-dir, dir, side == 1u);
      for (var k = 0u; k < 4u; k++) {
        let u = (f32(k) + 0.45 + 0.35 * jitter) * 0.25;
        let q = gtao_v2_sample(clamp(px + vec2<i32>(round(sign_dir * max(1.0, u * u * rad_px))), vec2<i32>(0), limit));
        let delta = q.xyz - p;
        let d = length(delta);
        if q.w == 0.0 || d < 1e-4 || d > radius * 1.15 { continue; }
        let f = clamp((radius * 1.15 - d) / max(radius * 0.70, 1e-4), 0.0, 1.0);
        horizon[side] = max(horizon[side], mix(-1.0, dot(delta / d, view), f * f));
      }
    }
    // Small 2.3-degree angular bias suppresses ray-march iso-contour self-occlusion on smooth surfaces.
    let h = acos(clamp(horizon, vec2<f32>(-1.0), vec2<f32>(1.0))) + vec2<f32>(0.04);
    let h1 = max(-h.x, angle - 1.57079633);
    let h2 = min(h.y, angle + 1.57079633);
    // Normalize by exact unoccluded slice integral (cos(n) + n*sin(n)) to prevent grazing-angle darkening and variance.
    let unocc = max(cos(angle) + angle * sin(angle), 1e-5);
    ao_sum += weight * max(gtao_v2_arc(h1, angle) + gtao_v2_arc(h2, angle), 0.0);
    ao_norm += weight * unocc;
    let mid = (h1 + h2) * 0.5;
    bent += weight * (view * cos(mid) + tangent * sin(mid));
  }
  let ao = clamp(ao_sum / max(ao_norm, 1e-5), 0.06, 1.0);
  if length(bent) > 1e-4 {
    n = normalize(mix(n, normalize(bent), 0.72));
  }
  let hdr_pos = max(hdr.rgb, vec3<f32>(0.0));
  let hot = smoothstep(1.2, 3.0, dot(hdr_pos, vec3<f32>(0.2126, 0.7152, 0.0722)));
  let visibility = mix(mix(1.0, ao, clamp(STRENGTH, 0.0, 1.0)), 1.0, hot);
  let sky = vec3<f32>(SKY_R, SKY_G, SKY_B);
  let ground = vec3<f32>(GROUND_R, GROUND_G, GROUND_B);
  let gi = mix(ground, sky, 0.5 + 0.5 * n.y) * (0.28 + 0.72 * visibility) * (1.0 - hot);
  let albedo = hdr_pos / (vec3<f32>(1.0) + hdr_pos);
  return vec4<f32>(max(hdr.rgb * visibility + albedo * gi * max(GI_BOUNCE, 0.0), vec3<f32>(0.0)), hdr.a);
}

@fragment
fn fs_gtao(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
  return gtao_v2_color(pos);
}

@fragment
fn fs_gtao_blit(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
  let dims = vec2<i32>(textureDimensions(GtaoV2Hdr));
  let px = clamp(vec2<i32>(pos.xy), vec2<i32>(0), dims - vec2<i32>(1));
  let center = textureLoad(GtaoV2Hdr, px, 0);
  let hit = textureLoad(VisRd, px, 0).xy;
  let z = bitcast<f32>(hit.y);
  if hit.x == core::LOFT_EMPTY || !(z > 0.0 && z < 1e5) {
    return center;
  }

  let rec709 = vec3<f32>(0.2126, 0.7152, 0.0722);
  let lum = dot(max(center.rgb, vec3<f32>(0.0)), rec709);
  let inv_depth_width = 1.0 / (0.04 * z + 0.005);
  let inv_luma_width = 1.0 / (0.35 * max(lum, 0.08) + 0.04);
  var sum = center.rgb;
  var weight = 1.0;
  for (var y = -1; y <= 1; y++) {
    for (var x = -1; x <= 1; x++) {
      if x == 0 && y == 0 { continue; }
      let q = clamp(px + vec2<i32>(x, y), vec2<i32>(0), dims - vec2<i32>(1));
      let h = textureLoad(VisRd, q, 0).xy;
      let d = bitcast<f32>(h.y);
      if h.x == core::LOFT_EMPTY || !(d > 0.0 && d < 1e5) { continue; }
      let rgb = textureLoad(GtaoV2Hdr, q, 0).rgb;
      let lq = dot(max(rgb, vec3<f32>(0.0)), rec709);
      // Reduce neighbor contribution for fine relief already filtered in the material.
      let kernel = max(0.0, NEIGHBOR_WEIGHT) * select(0.25, 0.55, x == 0 || y == 0);
      let w = kernel * select(0.15, 1.0, h.x == hit.x)
            * exp(-abs(d - z) * inv_depth_width - abs(lq - lum) * inv_luma_width);
      sum += w * rgb;
      weight += w;
    }
  }
  return vec4<f32>(sum / max(weight, 1e-5), center.a);
}

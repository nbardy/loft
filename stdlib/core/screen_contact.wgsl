@group(2) @binding(5) var depth_tex: texture_depth_2d;

fn loft_world_from_depth(px_f: vec2<f32>, z: f32) -> vec3<f32> {
  let size = vec2<f32>(frame.size.xy);
  let ndc = vec2<f32>(px_f.x / size.x * 2.0 - 1.0, 1.0 - px_f.y / size.y * 2.0);
  let h = frame.inv_view_proj * vec4<f32>(ndc, z, 1.0);
  return h.xyz / h.w;
}

// 8-tap IGN-rotated screen-space horizon GTAO across all drawn kinds (Surface, Mesh, Traced).
fn loft_screen_ao(p: vec3<f32>, n: vec3<f32>, px: vec2<u32>) -> f32 {
  let limit = vec2<i32>(frame.size.xy) - vec2<i32>(1);
  let pxi = vec2<i32>(px);
  let ign = fract(52.9829189 * fract(dot(vec2<f32>(px), vec2<f32>(0.06711056, 0.00583715))));
  let angle0 = ign * 6.2831853;
  var occ = 0.0;
  for (var i = 0u; i < 8u; i++) {
    let r = mix(3.0, 26.0, f32(i) / 7.0);
    let theta = f32(i) * 2.39996323 + angle0;
    let q = clamp(pxi + vec2<i32>(round(vec2<f32>(cos(theta), sin(theta)) * r)), vec2<i32>(0), limit);
    let z = textureLoad(depth_tex, q, 0);
    if !(z > 0.0 && z < 1.0) { continue; }
    let v = loft_world_from_depth(vec2<f32>(q) + 0.5, z) - p;
    let d2 = dot(v, v);
    if !(d2 >= 1e-6 && d2 <= 0.1444) { continue; }
    let dist = sqrt(d2);
    let sin_h = dot(n, v) / dist;
    let horiz = clamp((sin_h - 0.12) / 0.88, 0.0, 1.0);
    let fall = 1.0 - smoothstep(0.08, 0.38, dist);
    occ += horiz * fall;
  }
  return clamp(1.0 - 1.25 * occ * 0.125, 0.18, 1.0);
}

// 6-step screen-space contact shadow march along sun against DepthBuf.
fn loft_screen_contact_shadow(p: vec3<f32>, n: vec3<f32>, sun: vec3<f32>, px: vec2<u32>) -> f32 {
  if dot(n, sun) <= 0.0 { return 1.0; }
  let size = vec2<f32>(frame.size.xy);
  let limit = vec2<i32>(frame.size.xy) - vec2<i32>(1);
  let pxi = vec2<i32>(px);
  let origin = p + n * 0.004;
  let jit = fract(52.9829189 * fract(dot(vec2<f32>(px), vec2<f32>(0.06711056, 0.00583715))));
  var vis = 1.0;
  for (var i = 0u; i < 6u; i++) {
    let t = mix(0.015, 0.22, (f32(i) + jit) / 6.0);
    let qw = origin + sun * t;
    let clip = frame.view_proj * vec4<f32>(qw, 1.0);
    if clip.w <= 0.0 { continue; }
    let ndc = clip.xyz / clip.w;
    let uv = vec2<f32>(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    if any(uv <= vec2<f32>(0.0)) || any(uv >= vec2<f32>(1.0)) || ndc.z <= 0.0 || ndc.z >= 1.0 { break; }
    let q = clamp(vec2<i32>(uv * size), vec2<i32>(0), limit);
    if all(q == pxi) { continue; }
    let z = textureLoad(depth_tex, q, 0);
    if z >= 1.0 { continue; }
    let surf = loft_world_from_depth(vec2<f32>(q) + 0.5, z);
    let delta = distance(frame.eye.xyz, qw) - distance(frame.eye.xyz, surf);
    if delta > 0.006 && delta < 0.14 {
      let fade = 1.0 - smoothstep(0.16, 0.22, t);
      vis = min(vis, 1.0 - 0.88 * fade);
      if vis <= 0.12 { break; }
    }
  }
  return vis;
}

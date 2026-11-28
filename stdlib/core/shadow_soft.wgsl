// Soft sun shadow map: 8-tap golden-angle Vogel-disk PCF rotated by Interleaved Gradient Noise,
// with slope-aware normal bias.
fn loft_shadow(p: vec3<f32>, n: vec3<f32>, px: vec2<u32>) -> f32 {
  if frame.cold.z == 0u { return 1.0; }
  let nl = clamp(dot(n, normalize(frame.sun.xyz)), 0.0, 1.0);
  let bias = frame.sun.w * mix(0.55, 1.55, 1.0 - nl);
  let q = frame.light_vp * vec4<f32>(p + n * bias, 1.0);
  let uv = vec2<f32>(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5);
  if any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0)) || q.z > 1.0 || q.z < 0.0 { return 1.0; }
  let texel = 1.0 / f32(textureDimensions(shadow_tex).x);
  let radius = 2.5 * texel;
  let depth = q.z - 0.00010;
  let pf = vec2<f32>(px);
  let ign = fract(52.9829189 * fract(dot(pf, vec2<f32>(0.06711056, 0.00583715))));
  let angle0 = ign * 6.2831853;
  var s = 0.0;
  for (var i = 0u; i < 8u; i++) {
    let r = sqrt((f32(i) + 0.5) * 0.125) * radius;
    let theta = f32(i) * 2.39996323 + angle0;
    let off = vec2<f32>(cos(theta), sin(theta)) * r;
    s += textureSampleCompareLevel(shadow_tex, shadow_smp, uv + off, depth);
  }
  return s * 0.125;
}

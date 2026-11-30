// Shared world-unit 16-tap Vogel-disk orthographic ShadowMap PCF helper.
// Included by `vol_trace_custom.wgsl` and `vol_clump_hair.wgsl`.
@group(3) @binding(0) var shadow_tex: texture_depth_2d;
@group(3) @binding(1) var shadow_smp: sampler_comparison;

const VSP_TAU: f32 = 6.28318530718;

fn vol_shadow_map_pcf(p: vec3<f32>, n: vec3<f32>, sun: vec3<f32>, vox: f32, px: vec2<f32>, soft_r: f32) -> f32 {
  if frame.cold.z == 0u || soft_r <= 0.001 {
    return 1.0;
  }
  let nl = clamp(dot(n, sun), 0.0, 1.0);
  let bias_n = max(frame.sun.w * mix(0.8, 1.8, 1.0 - nl), vox * 0.45);
  let sun_off = vox * 0.20;
  let q = frame.light_vp * vec4<f32>(p + n * bias_n + sun * sun_off, 1.0);
  let uv = vec2<f32>(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5);
  if any(uv < vec2<f32>(0.0)) || any(uv > vec2<f32>(1.0)) || q.z > 1.0 || q.z < 0.0 {
    return 1.0;
  }

  // WGSL indexes columns first. Row 2 is the light's NDC-depth gradient in m^-1.
  let dz_dm = length(vec3<f32>(frame.light_vp[0].z, frame.light_vp[1].z, frame.light_vp[2].z));
  let bias_z_m = max(vox * 0.18, 0.0005);
  let depth = q.z - bias_z_m * dz_dm;
  let radius = soft_r / vec2<f32>(textureDimensions(shadow_tex));
  let ign = fract(52.9829189 * fract(dot(px, vec2<f32>(0.06711056, 0.00583715))));
  let ang0 = ign * VSP_TAU;
  var s = 0.0;
  for (var i = 0u; i < 16u; i++) {
    let r = sqrt((f32(i) + 0.5) * 0.0625);
    let th = f32(i) * 2.39996323 + ang0;
    s += textureSampleCompareLevel(shadow_tex, shadow_smp, uv + vec2<f32>(cos(th), sin(th)) * r * radius, depth);
  }
  return s * 0.0625;
}

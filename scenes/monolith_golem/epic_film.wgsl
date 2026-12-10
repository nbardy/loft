// Clean ACES Filmic Tone Mapping + Smooth Dual-Ring Gaussian Bloom (zero spiky starburst dots).
@group(1) @binding(0) var TransportHdr: texture_2d<f32>;

@vertex fn vs_film(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

fn sample_at(p: vec2i) -> vec4f {
  return textureLoad(TransportHdr, clamp(p, vec2i(0), vec2i(textureDimensions(TransportHdr)) - 1), 0);
}

@fragment fn fs_film(@builtin(position) px: vec4f) -> @location(0) vec4f {
  let p = vec2i(px.xy);
  let c = sample_at(p);
  if {{DIAGNOSTIC}}() > 1.5 { return vec4f(c.rgb, 1.0); }
  let invalid = all(c.rgb == vec3f(65504.0, 0.0, 65504.0)) ||
    any((bitcast<vec3u>(c.rgb) & vec3u(0x7f800000u)) == vec3u(0x7f800000u));
  if invalid { return vec4f(1.0, 0.0, 1.0, 1.0); }
  if {{AUDIT}}() > 0.5 { return vec4f(0.0, 0.0, 0.0, 1.0); }

  let pitch = f32(frame.size.y) / 720.0;
  var bloom = vec3f(0.0);
  var bw = 0.0;
  // Smooth two-ring Gaussian bloom for molten lava/eruption highlights only (threshold > 1.15)
  for (var i = 0u; i < 16u; i++) {
    let a = (6.2831853 / 8.0) * f32(i & 7u) + select(0.0, 0.392699, i >= 8u);
    let rad = select(3.2, 8.5, i >= 8u) * pitch;
    let w = select(1.0, 0.45, i >= 8u);
    let tap = sample_at(p + vec2i(round(vec2f(cos(a), sin(a)) * rad))).rgb;
    let luma = max(tap.x, max(tap.y, tap.z));
    let excess = max(0.0, luma - 1.15) / max(luma, 1e-4);
    bloom += w * tap * excess;
    bw += w;
  }

  let x = max(vec3f(0.0), c.rgb) + 0.068 * (bloom / max(bw, 1.0));
  let film = x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14);
  let uv = px.xy / vec2f(frame.size.xy);
  let v = pow(max(0.0001, 16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y)), 0.032);
  return vec4f(clamp(film * v, vec3f(0.0), vec3f(0.992)), 1.0);
}

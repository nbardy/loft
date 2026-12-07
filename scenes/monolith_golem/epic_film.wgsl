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
  var sum = c.rgb;
  var total = 1.0;
  var bloom = vec3f(0.0);
  let pitch = f32(frame.size.y) / 540.0;
  for (var i = 0u; i < 12u; i++) {
    let a = 2.399963 * f32(i);
    let offset = vec2f(cos(a), sin(a));
    let tap = sample_at(p + vec2i(round(offset * pitch * (2.0 + 1.43 * f32(i))))).rgb;
    bloom += tap * (1.0 - 1.0 / max(1.0, max(tap.x, max(tap.y, tap.z))));
    if i < 4u {
      let near = sample_at(p + vec2i(round(offset)));
      let w = 0.15 * exp(-80.0 * abs(near.a - c.a) - 10.0 * length(near.rgb - c.rgb));
      sum += w * near.rgb;
      total += w;
    }
  }
  let x = sum / total + 0.072 * bloom / 12.0;
  let film = x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14);
  let uv = px.xy / vec2f(frame.size.xy);
  let v = pow(max(0.0001, 16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y)), 0.038);
  return vec4f(clamp(film * v, vec3f(0.0), vec3f(0.991)), 1.0);
}

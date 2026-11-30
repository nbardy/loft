@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;
@group(3) @binding(0) var shadow_tex: texture_depth_2d;
@group(3) @binding(1) var shadow_smp: sampler_comparison;

@vertex
fn vs_fog(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0, 1);
}

fn moon_visibility(p: vec3f) -> f32 {
  let clip = frame.light_vp * vec4f(p, 1);
  let uv = clip.xy * vec2f(0.5, -0.5) + 0.5; // Orthographic light, w = 1.
  if frame.cold.z == 0u || any(uv < vec2f(0)) || any(uv > vec2f(1)) || clip.z < 0.0 || clip.z > 1.0 {
    return 1.0;
  }
  return textureSampleCompareLevel(shadow_tex, shadow_smp, uv, clip.z);
}

fn hg(cos_theta: f32) -> f32 {
  const g = 0.60;
  let h = 1.0 + g*g - 2.0*g*clamp(cos_theta, -1.0, 1.0);
  return (1.0 - g*g) / (12.5663706 * h * sqrt(h));
}

@fragment
fn fs_fog(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let px = vec2i(pos.xy);
  let hdr = textureLoad(hdr_tex, px, 0);
  if {{AOV_MODE}}u != 0u { return hdr; }

  let rd = loft_ray(pos.xy);
  let vis = textureLoad(vis_tex, px, 0).xy;
  let sun = normalize(frame.sun.xyz);
  var background = hdr.rgb;
  var end = max(0.0, bitcast<f32>(vis.y));
  if vis.x == LOFT_EMPTY {
    background = {{SKY}}(rd, sun);
    end = max(0.0, f32({{MAX_DIST}}));
  }
  let base = vec4f(background, 1);
  if !{{ENABLED}}() { return base; }

  let eye = frame.eye.xyz;
  let bank = f32({{BANK_Y}});
  let top = bank + 0.28;
  // All density vanishes above top. Clip the interval before stratifying so
  // long sky rays do not spend their samples between the camera and the mist.
  var start = 0.0;
  if rd.y < 0.0 {
    start = max(0.0, (top - eye.y) / rd.y);
  } else if rd.y > 0.0 {
    end = min(end, (top - eye.y) / rd.y);
  } else if eye.y >= top { return base; }
  if end <= start { return base; }

  let ds = (end - start) / 24.0;
  let ign = fract(52.9829189 * fract(dot(vec2f(px), vec2f(0.06711056, 0.00583715))));
  let lamp = vec3f(f32({{LX}}), f32({{LY}}), f32({{LZ}}));
  let radius = max(f32({{CLEAR_R}}), 0.0);
  let moon = vec3f(0.48, 0.67, 0.97) * (0.21 + 2.2*hg(dot(sun, rd)));
  var transmission = 1.0;
  var scatter = vec3f(0);
  for (var i = 0u; i < 24u; i++) {
    let p = eye + rd * (start + (f32(i) + ign) * ds);
    let y = p.y - bank;
    let t = frame.eye.w;
    let wind = vec3f(0.036*t + 0.055*sin(8.0*y + 2.0*p.z - 0.24*t), 0, 0.013*t);
    let banks = {{FBM}}((p - wind) * vec3f(3.4, 7.1, 4.6));
    let height = 1.0 - smoothstep(-0.06, 0.19 + 0.09*banks, y);
    let delta = lamp - p;
    let r2 = dot(delta, delta);
    let r = sqrt(r2);
    let hollow = smoothstep(radius, radius + 0.055, r);
    let density = 2.6 * height * smoothstep(0.20, 0.78, banks) * hollow;
    let opacity = 1.0 - exp(-density * ds);

    // Directions from the sample to the source and from the eye to the sample
    // give the same cosine as the two photon travel directions.
    let light = delta / max(r, 1e-6);
    // Four iron uprights interrupt lateral emission; the metal caps mask the poles.
    let slit = smoothstep(0.04, 0.35, abs(light.x*light.x - light.z*light.z));
    let window = mix(0.17, 1.0, slit) * (1.0 - smoothstep(0.62, 0.95, abs(light.y)));
    let amber = vec3f(1.0, 0.45, 0.095) * (0.31*window*hg(dot(light, rd)) / (r2 + 0.000625));
    let incident = vec3f(0.032, 0.052, 0.067) + moon * moon_visibility(p) + amber;
    scatter += transmission * opacity * incident;
    transmission *= 1.0 - opacity;
  }
  return vec4f(transmission * background + scatter, 1);
}

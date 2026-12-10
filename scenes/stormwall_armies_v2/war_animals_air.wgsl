{{SHADOW_PCF}}

// Studio-scale aerial perspective. Volume hits carry metric range. The
// parametric stage packs UVs, so intersect its known floor profile instead.
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex
fn vs_air(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

fn floor_range(eye: vec3f, ray: vec3f) -> f32 {
  var near = 0.0;
  var far = 51.0;
  for (var i = 0u; i < 12u; i++) {
    let d = 0.5 * (near + far);
    let p = eye + ray * d;
    let cove = 13.5 * smoothstep(13.0, 43.0, length(p.xz));
    if p.y > cove { near = d; }
    else { far = d; }
  }
  return 0.5 * (near + far);
}

fn stage_radiance(p: vec3f, sun: vec3f, pixel: vec2f) -> vec3f {
  let r = length(p.xz);
  let u = clamp((r - 13.0) / 30.0, 0.0, 1.0);
  let slope = (13.5 / 30.0) * 6.0 * u * (1.0 - u);
  let n = normalize(vec3f(-slope * p.x / max(r, 0.01), 1.0, -slope * p.z / max(r, 0.01)));
  let diffuse = mix(vec3f(0.057, 0.071, 0.084), vec3f(0.029, 0.044, 0.061), smoothstep(9.5, 35.0, r));
  let shadow = vol_shadow_map_pcf(p, n, sun, 0.010, pixel, 4.4);
  let nl = max(dot(n, sun), 0.0);
  let key = vec3f(2.76, 2.27, 1.83) * (nl * shadow * {{STAGE_KEY}}());
  let ambient = vec3f(0.62, 0.75, 0.95) * (0.44 + 0.18 * n.y);
  return diffuse * (key + ambient) * 0.318309886;
}

@fragment
fn fs_air(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let pixel = vec2i(pos.xy);
  let base = textureLoad(hdr_tex, pixel, 0);
  if {{AOV_MODE}}u != 0u { return base; }

  let amount = {{AIR}}();
  let vis = textureLoad(vis_tex, pixel, 0).xy;
  if vis.x == LOFT_EMPTY { return base; }

  let eye = frame.eye.xyz;
  let ray = loft_ray(pos.xy);
  let sun = normalize(frame.sun.xyz);
  let sky = {{SKY}}(ray, sun);
  let focus = length(eye - {{SHOT_CENTER}}());
  var end = focus;
  var scene_color = base.rgb;
  if vis.x == 0x77770001u { end = min(bitcast<f32>(vis.y), 51.0); }
  // StudioGround follows the thirteen animal kinds in Main's visibility pass.
  // Evaluate its matte receiver in world space to avoid reading its packed UVs
  // as distance or carrying those UV transitions into the atmosphere.
  else if vis.x >> 24u == 13u {
    end = floor_range(eye, ray);
    scene_color = stage_radiance(eye + ray * end, sun, pos.xy);
  }
  if amount < 0.001 { return vec4f(scene_color, base.a); }
  let bank_start = focus + 1.65;
  let dt = max(end - bank_start, 0.0) / 10.0;

  // Integrate the low bank behind the figures. The front air is nearly clear
  // so it cannot lift the dark near cheek or smear the contact shadows.
  var tau = 0.0030 * end;
  for (var i = 0u; i < 10u; i++) {
    let q = eye + ray * (bank_start + (f32(i) + 0.5) * dt);
    let low = exp(-max(q.y, 0.0) * 0.57);
    let roll = 0.77 + 0.23 * sin(q.z * 0.41 + q.x * 0.32 + 0.60 * sin(q.x * 0.57));
    let room = smoothstep(4.0, 11.0, length(vec2f(q.x * 0.55, q.z)));
    tau += dt * 0.055 * low * roll * room;
  }
  let transmission = exp(-tau * amount);
  let halo = smoothstep(0.00, 0.86, dot(ray, sun));
  let radiance = sky * (0.63 + 0.24 * halo) + vec3f(0.006, 0.009, 0.013);
  return vec4f(transmission * scene_color + (1.0 - transmission) * radiance, base.a);
}

@group(2) @binding(2) var AnimalsAirHdr: texture_2d<f32>;

@fragment
fn fs_air_resolve(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  return textureLoad(AnimalsAirHdr, vec2i(pos.xy), 0);
}

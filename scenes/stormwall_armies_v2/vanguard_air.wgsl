// Thin optical haze across the studio. The deeper bank starts beyond the figure.
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;
@group(2) @binding(2) var VanguardAirHdr: texture_2d<f32>;

@vertex
fn vs_air(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

@fragment
fn fs_air(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let pixel = vec2i(pos.xy);
  let base = textureLoad(hdr_tex, pixel, 0);
  if {{AOV_MODE}}u != 0u { return base; }
  let hit = textureLoad(vis_tex, pixel, 0).xy;
  if hit.x == LOFT_EMPTY { return base; }

  let ray = loft_ray(pos.xy);
  let eye = frame.eye.xyz;
  let sun = normalize(frame.sun.xyz);
  let range = length(eye - vec3f(-0.06, 1.47, 0.0));
  let value = bitcast<f32>(hit.y);
  // Surface draws pack UVs into the same word. Accept a metric floor hit when
  // its reconstructed point lands on the receiver, including the rolled edge.
  var floor_hit = false;
  if ray.y < 0.0 && value > 0.0 && value < range + {{FLOOR_RADIUS}}() + 1.0 {
    let p = eye + ray * value;
    let radial = length(p.xz) - {{FLOOR_RADIUS}}();
    let slab = abs(p.y + 0.04) - 0.04;
    let bevel = max(0.02 - abs(radial - slab), 0.0);
    let floor_sdf = max(radial, slab) + 12.5 * bevel * bevel;
    floor_hit = abs(floor_sdf) < 0.008;
  }
  let volume_hit = hit.x == 0x77770001u;
  let distance_m = select(range, value, floor_hit || volume_hit);
  let sky = {{SKY}}(ray, sun);

  let strength = {{AIR}}();
  let front = 1.0 - exp(-0.022 * strength * min(distance_m, range));
  let near_air = max(sky, vec3f(0.030, 0.039, 0.057));
  let lit = mix(max(base.rgb, vec3f(0.0)), near_air, front);

  // The bank begins behind the stance and merges the far floor into the sky.
  // Its integral treats the far segment as a low, vertically stratified layer.
  let tail = select(0.0, max(distance_m - range - 0.65, 0.0), floor_hit);
  let y0 = max(0.0, -ray.y * tail);
  let h = y0 / 0.49;
  let mean_density = select(1.0 - h * 0.5, (1.0 - exp(-h)) / max(h, 1e-4), h > 1e-3);
  let bank = 1.0 - exp(-strength * tail * mean_density * 1.65);
  return vec4f(mix(lit, sky, bank), base.a);
}

@fragment
fn fs_air_blit(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  return textureLoad(VanguardAirHdr, vec2i(pos.xy), 0);
}

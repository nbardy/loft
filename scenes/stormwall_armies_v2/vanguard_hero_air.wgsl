@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex
fn vs_air(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
  let positions = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(positions[index], 0.0, 1.0);
}

@fragment
fn fs_air(@builtin(position) position: vec4f) -> @location(0) vec4f {
  let pixel = vec2i(position.xy);
  let hdr = textureLoad(hdr_tex, pixel, 0);
  if {{AOV_MODE}}u != 0u { return hdr; }

  let hit = textureLoad(vis_tex, pixel, 0).xy;
  let ray = loft_ray(position.xy);
  let sky = {{SKY}}(ray, normalize(frame.sun.xyz));
  if hit.x == LOFT_EMPTY { return vec4f(sky, 1.0); }

  let eye = frame.eye.xyz;
  let distance_m = bitcast<f32>(hit.y);
  // Surface meshes store packed UVs, so only a hit on the distance-field
  // receiver may enter the far-air blend. Include the rounded receiver rim.
  let p = eye + ray * distance_m;
  let radial = length(p.xz) - {{FLOOR_RADIUS}}();
  let slab = abs(p.y + 0.04) - 0.04;
  let bevel = max(0.02 - abs(radial - slab), 0.0);
  let receiver = max(radial, slab) + 12.5 * bevel * bevel;
  let far_floor = ray.y < 0.0 && distance_m > 0.0 && abs(receiver) < 0.008;
  let tail = select(0.0, max(0.0, distance_m - 12.2), far_floor);
  // Integrate the extra low haze only behind the figures. The raised camera
  // sees a longer path through the bank at grazing angles to the receiver.
  let vertical = max(0.0, -ray.y * tail);
  let scale_height = vertical / 0.70;
  let avg = (1.0 - exp(-scale_height)) / max(scale_height, 1e-4);
  let layer = select(1.0, avg, scale_height > 1e-4);
  let haze = 1.0 - exp(-(0.54 + 0.41 * {{AIR}}() * layer) * tail);
  return vec4f(mix(hdr.rgb, sky, haze), 1.0);
}

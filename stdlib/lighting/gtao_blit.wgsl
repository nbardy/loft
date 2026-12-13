@group(2) @binding(0) var GtaoHdr: texture_2d<f32>;

@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex
fn vs_gtao_blit(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> {
  var pos = array<vec2<f32>, 3>(vec2<f32>(-1.0, -1.0), vec2<f32>(3.0, -1.0), vec2<f32>(-1.0, 3.0));
  return vec4<f32>(pos[vid], 0.0, 1.0);
}

@fragment
fn fs_gtao_blit(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
  let dims = vec2<i32>(textureDimensions(GtaoHdr));
  let px = clamp(vec2<i32>(pos.xy), vec2<i32>(0), dims - vec2<i32>(1));
  let center = textureLoad(GtaoHdr, px, 0);
  if {{AOV_MODE}}u == 1u { return center; }
  let hit = textureLoad(vis_tex, px, 0).xy;
  let z = bitcast<f32>(hit.y);
  if hit.x == LOFT_EMPTY || !(z > 0.0 && z < 1e5) { return center; }

  let rec709 = vec3<f32>(0.2126, 0.7152, 0.0722);
  let lum = dot(max(center.rgb, vec3<f32>(0)), rec709);
  let inv_depth_width = 1.0 / (0.04 * z + 0.005);
  let inv_luma_width = 1.0 / (0.35 * max(lum, 0.08) + 0.04);
  var sum = center.rgb;
  var weight = 1.0;
  for (var y = -1; y <= 1; y++) {
    for (var x = -1; x <= 1; x++) {
      if x == 0 && y == 0 { continue; }
      let q = clamp(px + vec2<i32>(x,y), vec2<i32>(0), dims - 1);
      let h = textureLoad(vis_tex, q, 0).xy;
      let d = bitcast<f32>(h.y);
      if h.x == LOFT_EMPTY || !(d > 0.0 && d < 1e5) { continue; }
      let rgb = textureLoad(GtaoHdr, q, 0).rgb;
      let lq = dot(max(rgb, vec3<f32>(0)), rec709);
      // Reduce neighbor contribution for fine relief already filtered in the material.
      let kernel = max(0.0, f32({{NEIGHBOR_WEIGHT}})) * select(0.25, 0.55, x == 0 || y == 0);
      let w = kernel * select(0.15, 1.0, h.x == hit.x)
            * exp(-abs(d-z)*inv_depth_width - abs(lq-lum)*inv_luma_width);
      sum += w * rgb;
      weight += w;
    }
  }
  return vec4<f32>(sum / max(weight, 1e-5), center.a);
}

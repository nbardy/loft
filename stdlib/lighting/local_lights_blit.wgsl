@group(2) @binding(0) var LocalLitHdr: texture_2d<f32>;

@vertex
fn vs_local_blit(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  let p = array(vec2<f32>(-1,-1), vec2<f32>(3,-1), vec2<f32>(-1,3));
  return vec4<f32>(p[i], 0, 1);
}

@fragment
fn fs_local_blit(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
  return textureLoad(LocalLitHdr, vec2<i32>(pos.xy), 0);
}

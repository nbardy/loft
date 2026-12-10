@group(2) @binding(0) var {{SOURCE}}:texture_2d<f32>;
@vertex fn vs_store(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
@fragment fn fs_store(@builtin(position) pos:vec4f)->@location(0) vec4f {
  return textureLoad({{SOURCE}},vec2i(pos.xy),0);
}

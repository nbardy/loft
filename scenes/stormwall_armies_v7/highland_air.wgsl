@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex fn vs_air(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  let triangle=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(triangle[i],0,1);
}

@fragment fn fs_air(@builtin(position) pixel:vec4f)->@location(0) vec4f {
  let uv=vec2i(pixel.xy);
  let shaded=textureLoad(hdr_tex,uv,0);
  if {{AOV_MODE}}u!=0u {return shaded;}
  let ray=loft_ray(pixel.xy);
  let sky={{SKY}}(ray,normalize(frame.sun.xyz));
  let hit=textureLoad(vis_tex,uv,0).xy;
  if hit.x==LOFT_EMPTY {return vec4f(sky,1);}
  let depth=bitcast<f32>(hit.y);
  // Only the stretch of air beyond the animal contributes visible dust.
  let path=max(0.0,depth-9.0);
  let center=frame.eye.xyz+ray*(depth-0.5*path);
  let density=0.048+0.022*{{FBM}}(center*vec3f(0.12,0.32,0.13));
  let transmission=exp(-density*path);
  return vec4f(mix(sky,shaded.rgb,transmission),1);
}

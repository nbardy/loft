@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex fn vs_air(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  let triangle=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(triangle[i],0,1);
}

fn aerial(px:vec2i,hit:vec2u)->vec3f {
  let ray=loft_ray(vec2f(px)+0.5);
  let sky={{SKY}}(ray,normalize(frame.sun.xyz));
  if hit.x==LOFT_EMPTY {
    let taps=array(vec2f(0.375,0.125),vec2f(0.875,0.375),vec2f(0.125,0.625),vec2f(0.625,0.875));
    var sum=vec3f(0);
    for(var i=0u;i<4u;i++){sum+={{SKY}}(loft_ray(vec2f(px)+taps[i]),normalize(frame.sun.xyz));}
    return sum*0.25;
  }
  let depth=bitcast<f32>(hit.y);
  let path=max(0.0,depth-13.0);
  let center=frame.eye.xyz+ray*(depth-0.5*path);
  let density=0.048+0.022*{{FBM}}(center*vec3f(0.12,0.32,0.13));
  return mix(sky,textureLoad(hdr_tex,px,0).rgb,exp(-density*path));
}

@fragment fn fs_air(@builtin(position) pixel:vec4f)->@location(0) vec4f {
  let px=vec2i(pixel.xy);
  if {{AOV_MODE}}u!=0u {return textureLoad(hdr_tex,px,0);}
  return vec4f(aerial(px,textureLoad(vis_tex,px,0).xy),1);
}

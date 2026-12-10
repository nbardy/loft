fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  var state = {{INPUTS}}();
  state.seed = seed;
  // Confine the joint system to the extracted block's size. Relocated grains
  // keep the same metric pitch and runoff still follows world gravity.
  let s = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),clamp(2.1*radius,.30,.82));
  return StoneSurface(s.albedo,s.normal,s.roughness,0.,.5375,0.,0.,vec3f(0),1.,
    s.flake_normal*s.coverage);
}

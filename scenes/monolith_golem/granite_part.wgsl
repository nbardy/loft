fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  var state = {{INPUTS}}();
  state.seed = seed;
  // The deposit is placed once inside this fitted boulder; its seed shifts
  // the mineral chart independently. Gravity still fixes the runoff direction.
  let s = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),true);
  return StoneSurface(s.albedo,s.normal,s.roughness,0.,.50,0.,s.coverage,vec3f(0),1.);
}

fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  return StoneSurface(vec3f(.22),n,.72,0.,.4,0.,0.,vec3f(0),1.,vec3f(0));
}

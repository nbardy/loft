fn part_surface(p:vec3f,n:vec3f,gravity:vec3f,fp:MaterialFootprint,
                ctl:vec4f,seed:u32,radius:f32,head:bool,depth:f32) -> StoneSurface {
  return StoneSurface(vec3f(.23),n,.74,0.,.44,0.,0.,vec3f(0),1.,vec3f(0));
}

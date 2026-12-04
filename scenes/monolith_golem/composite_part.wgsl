{{COMPOSITE}}
{{ORBITAL}}
fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  let s = granite_obsidian(p,n,gravity,fp,seed,cut_scale(radius),depth);
  var wall: ContinuumMacroState;
  wall.albedo_mean = s.albedo;
  wall.r_base = s.roughness;
  wall.macro_normal_ws = s.normal;
  var emission = vec3f(0);
  if head && p.z>.145 {
    emission = heat_fracture(p,n,fp,orbital_fissures(p),{{SIGNALS}}().x,&wall);
  }
  return StoneSurface(wall.albedo_mean,wall.macro_normal_ws,wall.r_base,0.,.50,0.,0.,
                      emission,1.,s.flake_normal*s.coverage);
}

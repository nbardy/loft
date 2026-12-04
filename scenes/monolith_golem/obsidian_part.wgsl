fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32) -> StoneSurface {
  let g = continuum_obsidian_seeded(p+part_offset(seed),n,fp,ctl,seed);
  let tint = mix(vec3f(.83,.88,.94),vec3f(1.12,1.03,.92),part_random(seed+4u));
  // The polish varies most on exposed glass. Leave the matte rind's width intact.
  let dr = .030*(part_random(seed+5u)-.5)*(1.-smoothstep(.09,.25,g.roughness));
  return StoneSurface(g.albedo*tint,g.normal,max(.04,g.roughness+dr),
                      0.,OBSIDIAN_F0/.08,0.,0.,vec3f(0),1.);
}

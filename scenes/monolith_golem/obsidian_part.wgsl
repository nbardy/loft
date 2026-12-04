fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32) -> StoneSurface {
  var offset = part_offset(seed);
  if ctl.y == 2. {
    // Quarry blocks are extracted at an existing joint. Put its tensile
    // root near the block centre, with a seeded offset through the rind.
    offset = glass_anchor(seed) + offset * .11;
  }
  let g = continuum_obsidian_seeded(p+offset,n,fp,ctl,seed);
  let tint = mix(vec3f(.83,.88,.94),vec3f(1.12,1.03,.92),part_random(seed+4u));
  // The polish varies most on exposed glass. Leave the matte rind's width intact.
  let dr = .030*(part_random(seed+5u)-.5)*(1.-smoothstep(.09,.25,g.roughness));
  return StoneSurface(g.albedo*tint,g.normal,max(.04,g.roughness+dr),
                      0.,g.f0/.08,0.,0.,vec3f(0),1.);
}

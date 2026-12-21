{{CARVED_MATERIAL}}
{{ORBITAL}}
{{SHELL}}
fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  if depth >= 0. {
    let s = carved_obsidian(p,n,fp,ctl,seed,cut_scale(radius),depth);
    return StoneSurface(s.albedo,s.normal,s.roughness,0.,s.f0/.08,0.,0.,vec3f(0),1.,vec3f(0));
  }
  var offset = part_offset(seed);
  if ctl.y == 2. {
    // Quarry blocks are extracted at an existing joint. Put its tensile
    // root near the block centre, with a seeded offset through the rind.
    offset = glass_anchor(seed) + offset * .11;
  }
  let rest = p+offset;
  var m = glass_macro(rest,n,fp,ctl,seed);
  if ctl.y == 0. { shell_finish(rest,n,fp,seed,&m); }
  var emission = vec3f(0);
  if head && p.z>.145 {
    emission = heat_fracture(p,n,fp,orbital_fissures(p),{{LAVA_FILL}}(),&m);
  }
  let g = continuum_obsidian_from_macro(rest,n,fp,ctl,seed,m);
  let tint = mix(vec3f(.83,.88,.94),vec3f(1.12,1.03,.92),part_random(seed+4u));
  // The polish varies most on exposed glass. Leave the matte rind's width intact.
  let dr = .030*(part_random(seed+5u)-.5)*(1.-smoothstep(.09,.25,g.roughness));
  return StoneSurface(g.albedo*tint,g.normal,max(.04,g.roughness+dr),
                      0.,g.f0/.08,0.,0.,emission,1.,vec3f(0));
}

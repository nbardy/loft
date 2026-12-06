{{COMPOSITE}}
fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  let scale = cut_scale(radius);
  let s = granite_obsidian(p,n,gravity,fp,seed,scale,depth);
  var emission = vec3f(0);
  let signal = {{SIGNALS}}().xy;
  if head {
    let side = u32(p.x>0.);
    let socket = transpose(head_frame())*({{EMBER_CENTER}}(side)-HEAD_CENTER);
    emission = socket_lava(p,socket,depth,signal);
  }
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  var color = s.albedo;
  if round({{VOLUME_CONTROLS}}().y)==6. { color = phase; }
  // Volcanic obsidian glass (IOR ~1.52 -> F0 ~0.048, specular 0.60) vs chipped matte charcoal basalt rims (0.36).
  let spec = mix(.36,.60,phase.y);
  return StoneSurface(color,s.normal,s.roughness,0.,spec,0.,0.,emission,1.,vec3f(0));
}

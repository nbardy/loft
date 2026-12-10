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
  var color = s.albedo;
  if round({{VOLUME_CONTROLS}}().y)==6. { color = obsidian_phases(p,fp,seed,scale,depth); }
  return StoneSurface(color,s.normal,s.roughness,0.,.50,0.,0.,emission,1.,s.flake_normal*s.coverage);
}

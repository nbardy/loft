{{COMPOSITE}}
fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  let scale = cut_scale(radius);
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let s = granite_obsidian(p,n,gravity,fp,seed,scale,depth,phase);
  var emission = vec3f(0);
  let signal = {{SIGNALS}}().xy;
  let drive = max(signal.x,signal.y);
  if head && depth>.001 && drive>0. {
    let side = u32(p.x>0.);
    let socket = transpose(head_frame())*({{EMBER_CENTER}}(side)-HEAD_CENTER);
    // Depth is the measured uncut host field at the traced hit. No lateral
    // paint mask or footprint expansion can deposit heat on uncut stone.
    let travel = length(p.xy-socket.xy);
    let filled = smoothstep(0.,.027,.65*drive-travel);
    let pool = smoothstep(.001,.024,depth);
    let hot = mix(1410.,1610.,pool)+35.*sin(37.*travel-frame.eye.w);
    emission = filled*drive*roar_radiance(molten_radiance(hot),signal.y);
  }
  let color = select(s.albedo,phase,round({{VOLUME_CONTROLS}}().y)==6.);
  return StoneSurface(color,s.normal,s.roughness,0.,.50,0.,0.,emission,1.,s.flake_normal*s.coverage);
}

fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  let signal = {{SIGNALS}}();
  if signal.w>.5 { return StoneSurface(vec3f(.22),n,.72,0.,.4,0.,0.,vec3f(0),1.,vec3f(0)); }
  let offset = part_random(seed+7u);
  let axis = normalize(vec3f(.29+.13*offset,1.,.30));
  let pitch = clamp(.55*radius,.115,.265);
  let fold = 7.*p.x+2.6*p.z+6.28*offset;
  let station = dot(p,axis)/pitch+.17*sin(fold)+offset;
  let signed_m = (fract(station+.5)-.5)*pitch;
  let d = abs(signed_m);
  // The central tenth of each cooling joint is a dark basalt septum.
  let aa = clamp(.5*fp.width_m,.0003,.025*pitch);
  let basalt = 1.-smoothstep(.05*pitch-aa,.05*pitch+aa,d);
  if round({{VOLUME_CONTROLS}}().y)==6. {
    return StoneSurface(vec3f(1.-basalt,basalt,0.),n,1.,0.,0.,0.,0.,vec3f(0),1.,vec3f(0));
  }

  let shell = 11.*p.x+8.*p.y+17.*p.z+21.*(p.y*p.y+p.z*p.z)+12.*offset;
  let grad = normalize(vec3f(11.,8.+42.*p.y,17.+42.*p.z));
  let slope = .085*sin(shell)+.026*sin(2.7*shell+.5);
  let basalt_cols = sin(78.*p.x+32.*p.z+3.*offset);
  let chip = sign(signed_m)*.105*exp(-d/max(.022*pitch,.001));
  let relief = grad*slope*(1.-basalt)+axis*chip;
  let ns = normalize(n+relief-n*dot(relief,n));
  var m = ContinuumMacroState(signed_m,normalize(cross(axis,vec3f(0,0,1))),
             u32(i32(floor(station))+64),axis,.02,vec3f(.0040,.0043,.0050),
             .082+.020*cos(shell),0.,ns,0.);
  let glass = continuum_obsidian_from_macro(p,n,fp,ctl,seed,m);
  let basalt_color = vec3f(.007,.0073,.0076)*(.91+.09*basalt_cols);
  var pigment = mix(clamp(glass.albedo,vec3f(.002),vec3f(.010)),basalt_color,basalt);
  var rough = mix(clamp(glass.roughness,.045,.18),.49+.05*basalt_cols,basalt);
  var emission = vec3f(0);
  if head && depth>.001 {
    // Only a traced hit inside the excavated skull can see the molten bed.
    let side = u32(p.x>0.);
    let origin = transpose(head_frame())*({{EMBER_CENTER}}(side)-HEAD_CENTER);
    let drive = max(signal.x,signal.y);
    let travel = length(p.xy-origin.xy);
    let fill = smoothstep(0.,.032,.57*drive-travel);
    let bed = smoothstep(.001,.024,depth);
    pigment *= .19;
    rough = mix(rough,.54,bed);
    let hot = molten_radiance(1475.+176.*bed+24.*cos(27.*travel));
    emission = drive*fill*hot*mix(vec3f(.95,1.12,.91),vec3f(1.9,.036,.24),signal.y);
  }
  return StoneSurface(pigment,glass.normal,rough,0.,.50,0.,0.,emission,1.,vec3f(0));
}

fn part_surface(p:vec3f,n:vec3f,gravity:vec3f,fp:MaterialFootprint,
                ctl:vec4f,seed:u32,radius:f32,head:bool,depth:f32) -> StoneSurface {
  let signal = {{SIGNALS}}();
  if signal.w==1. { return StoneSurface(vec3f(.23),n,.74,0.,.44,0.,0.,vec3f(0),1.,vec3f(0)); }

  // An oblique flake fan bends round its percussion origin. Its boundary has
  // a thin dusty margin; the fracture steps inside it remain polished.
  let offset = part_random(seed+7u);
  let axis = normalize(vec3f(.65-offset,-.72,.46));
  let tangent = normalize(cross(axis,vec3f(.15,.37,1.)));
  let pitch = clamp(.39*radius,.062,.22);
  let u = dot(p,tangent)/pitch;
  let station = dot(p,axis)/pitch+.16*sin(1.9*u+4.*offset)+offset;
  let phase = fract(station);
  let aa = clamp(.54*fp.width_m/pitch,.001,.022);
  let d = (phase-.5)*pitch;
  let rind = 1.-smoothstep(.025-aa,.025+aa,abs(phase-.5));
  var orbital = vec3f(0);
  var maw = vec3f(0);
  if head && signal.y>0. {
    let socket = transpose(head_frame())*({{EMBER_CENTER}}(u32(p.x>0.))-HEAD_CENTER);
    // Recession is measured at the ray hit before evaluating the incandescent bed.
    let reach = smoothstep(0.,.035,.53*sqrt(signal.y)-length(p.xy-socket.xy));
    if depth>.001 {
      orbital = signal.y*reach*molten_radiance(1470.+174.*smoothstep(.001,.025,depth))*
                mix(vec3f(1.,1.35,.8),vec3f(2.4,.033,.2),signal.y);
    }
    // The throat is the deep, front-facing back wall behind the dental arcade.
    // Its front depth limit keeps the lips and both rows of teeth cold.
    let throat = length((p.xy-vec2f(.0,-.278))/vec2f(.239,.117));
    let backwall = smoothstep(.18,.26,p.z)*(1.-smoothstep(.367,.408,p.z))*smoothstep(.13,.55,n.z);
    let cords = .22+.78*pow(.5+.5*cos(70.*p.y+23.*abs(p.x)+2.*sin(14.*p.x)),2.);
    let gullet = smoothstep(.030,.146,length((p.xy-vec2f(.0,-.271))*vec2f(.84,1.48)));
    maw = pow(signal.y,1.4)*(1.-smoothstep(.48,1.,throat))*backwall*cords*(.055+.945*gullet)*
          mix(vec3f(1.9,.26,.027),vec3f(3.25,.021,.033),signal.y);
  }
  if round({{VOLUME_CONTROLS}}().y)==6. {
    var weights = vec3f(1.-rind,rind,0.);
    if signal.w>=2. { weights = vec3f(f32(any(orbital>vec3f(0))),f32(any(maw>vec3f(0))),0.); }
    return StoneSurface(weights,n,1.,0.,0.,0.,0.,vec3f(0),1.,vec3f(0));
  }
  // Abrupt flake shoulders and curved Wallner ripples refract the card image.
  let front = 6.2832*(phase+.16*sin(u*1.7)+.10*u*u);
  let ripple = .058*sin(front)+.021*sin(2.4*front)*bl_octave_weight(18./pitch,fp.width_m,1.);
  let tilt = .12*(phase-.5)+.07*sin(floor(station)*3.2+6.3*offset);
  let slope = tangent*ripple+axis*tilt;
  let normal = normalize(n+slope-n*dot(n,slope));
  let history = ContinuumMacroState(d,tangent,u32(i32(floor(station))+128),axis,.02,
             vec3f(.003,.0036,.0046),.072+.024*cos(front),0.,normal,0.);
  let glass = continuum_obsidian_from_macro(p,n,fp,ctl,seed,history);
  let color = mix(clamp(glass.albedo,vec3f(.002),vec3f(.010)),vec3f(.0078,.0074,.0071),rind);
  let rough = mix(clamp(glass.roughness,.048,.155),.68,rind);
  return StoneSurface(color,normalize(mix(glass.normal,n,rind)),rough,0.,.50,0.,0.,orbital+maw,1.,vec3f(0));
}

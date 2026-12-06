// Both tracers supply points and sockets in the same rigid skull coordinates.
// Dual-branch orbital fissures: upper brow cleavage + lower cheek split.
fn socket_cut(p: vec3f,socket: vec3f) -> FractureCut {
  let q = p-socket;
  let sgn = select(-1.,1.,p.x>0.);

  // Upper brow-splitting fissure radiating diagonally up across the razor brow shelf.
  let axis_up = normalize(vec2f(sgn*.44,.90));
  let perp_up = vec2f(-axis_up.y,axis_up.x);
  let phase_up = select(.82,2.48,p.x>0.);
  let scale_up = .255;
  var up = fracture_profile(dot(q.xy,axis_up)/scale_up,
                            dot(q.xy,perp_up)/scale_up+.313*sin(phase_up),
                            q.z/scale_up,scale_up,phase_up,axis_up);

  // Lower cheekbone fissure radiating diagonally down-outward from the socket rim.
  let axis_dn = normalize(vec2f(sgn*.62,-.78));
  let perp_dn = vec2f(-axis_dn.y,axis_dn.x);
  let phase_dn = select(1.94,3.71,p.x>0.);
  let scale_dn = .215;
  var dn = fracture_profile(dot(q.xy,axis_dn)/scale_dn,
                            dot(q.xy,perp_dn)/scale_dn+.313*sin(phase_dn),
                            q.z/scale_dn,scale_dn,phase_dn,axis_dn);

  // Max of two L<=2.88 profiles preserves L<=2.88 <= FRACTURE_LIP (2.90).
  var cut = up;
  if dn.height > up.height { cut = dn; }
  // Restrict cuts cleanly to the front face and keep the central nasal keel intact.
  cut.height = max(0.,min(cut.height,min(p.z-.14,abs(p.x)-.032)));
  return cut;
}

fn socket_lava(p: vec3f,socket: vec3f,depth: f32,signals: vec2f) -> vec3f {
  let drive = max(signals.x,signals.y);
  if depth<=.001 || drive<=0. { return vec3f(0); }
  // Depth is the measured uncut host field at the traced hit. No lateral
  // paint mask or footprint expansion can deposit heat on uncut obsidian.
  let travel = length(p.xy-socket.xy);
  let filled = smoothstep(0.,.027,.62*drive-travel);
  let pool = smoothstep(.001,.022,depth);
  let hot = mix(1420.,1630.,pool)+35.*sin(37.*travel-frame.eye.w);
  return filled*drive*roar_radiance(molten_radiance(hot),signals.y);
}

// Both tracers supply points and sockets in the same rigid skull coordinates.
fn socket_cut(p: vec3f,socket: vec3f) -> FractureCut {
  let q = p-socket;
  let axis = normalize(vec2f(select(-.42,.48,p.x>0.),.89));
  let perp = vec2f(-axis.y,axis.x);
  let phase = select(.82,2.48,p.x>0.);
  let scale = .255;
  // At the socket t=z=0, so .313*sin(phase) cancels B+H's lateral offset.
  var cut = fracture_profile(dot(q.xy,axis)/scale,dot(q.xy,perp)/scale+.313*sin(phase),
                 q.z/scale,scale,phase,axis);
  // The cut erupts upward/outward from both sockets across the brow & temples,
  // arresting cleanly before crossing the midline, back of skull, or flared nostrils/muzzle.
  // Min with these unit-slope planes preserves the inherited 2.90 bound.
  cut.height = max(0.,min(cut.height,min(p.z-.13,min(abs(p.x)-.155,p.y+.045))));
  return cut;
}

fn socket_lava(p: vec3f,socket: vec3f,depth: f32,signals: vec2f) -> vec3f {
  let drive = max(signals.x,signals.y);
  if depth<=.001 || drive<=0. { return vec3f(0); }
  // Depth is the measured uncut host field at the traced hit. No lateral
  // paint mask or footprint expansion can deposit heat on uncut stone.
  let travel = length(p.xy-socket.xy);
  let filled = smoothstep(0.,.027,.65*drive-travel);
  let pool = smoothstep(.001,.024,depth);
  let hot = mix(1430.,1640.,pool)+35.*sin(37.*travel-frame.eye.w);
  return 1.20*filled*drive*roar_radiance(molten_radiance(hot),signals.y);
}

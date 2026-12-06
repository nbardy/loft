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
  // The cut vanishes before changing side or crossing the back of the skull.
  // Min with these unit-slope planes preserves the inherited 2.90 bound.
  cut.height = max(0.,min(cut.height,min(p.z-.13,abs(p.x)-.024)));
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
  let hot = mix(1410.,1610.,pool)+35.*sin(37.*travel-frame.eye.w);
  return filled*drive*roar_radiance(molten_radiance(hot),signals.y);
}

fn socket_ember(p: vec3f,width: f32,side: u32,signals: vec2f) -> vec3f {
  // Quiet coals stay below the film knee. The roar opens the hot pool.
  let opening = max(.25*signals.x,signals.y);
  return (.025+.63*opening)*roar_radiance(molten_eye(p,width,0.,side),signals.y);
}

// Roughness and specular response of the closed orbital insert.
fn socket_reflection() -> vec2f { return vec2f(1.,0.); }

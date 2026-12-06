// Both tracers supply points and sockets in the same rigid skull coordinates.
fn socket_cut(p: vec3f,socket: vec3f) -> FractureCut {
  let q = p-socket;
  let axis = normalize(vec2f(select(-.42,.48,p.x>0.),.89));
  let perp = vec2f(-axis.y,axis.x);
  let phase = select(.82,2.48,p.x>0.);
  let scale = .255;
  // At the socket t=z=0, so .313*sin(phase) cancels B+H's lateral offset.
  var cut = fracture_profile(dot(q.xy,axis)/scale,1.48*dot(q.xy,perp)/scale+.313*sin(phase),
                 q.z/scale,scale,phase,axis);
  // The cut vanishes before changing side or crossing the back of the skull.
  // Min with these unit-slope planes preserves the inherited 2.90 bound.
  // Compressing the cut by 1.48 and scaling its height by .60 preserves
  // the trace bound. Taper the lower tip above the malar / muzzle junction.
  cut.height = max(0.,min(.60*cut.height,min(q.y+.095,min(p.z-.13,abs(p.x)-.024))));
  return cut;
}

fn socket_ember(p: vec3f,width: f32,side: u32,signals: vec2f) -> vec3f {
  // A closed valve extinguishes the eye even when the jaw anticipates the roar.
  let k = signals.y;
  return k*molten_eye(p,width,k,side)*mix(vec3f(.89,.83,.74),vec3f(1.14,.018,.18),k);
}
fn socket_reflection() -> vec2f { return vec2f(.10,.50); }

fn ray_eye_surface(p: vec3f,n: vec3f,fp: f32,side: u32) -> StoneSurface {
  let q = p-{{EMBER_CENTER}}(side);
  var emit = 1.9*{{EYE_EMISSION}}(q);
  if round({{PRESET}}())==6. && !carving() { emit = molten_eye(q,fp,{{LAVA_FILL}}(),side); }
  if round({{PRESET}}())==9. {
    let signal = {{SIGNALS}}();
    let pitch = signal.z;
    let rest = vec3f(q.x,cos(pitch)*q.y-sin(pitch)*q.z,sin(pitch)*q.y+cos(pitch)*q.z);
    emit = socket_ember(rest,fp,side,signal.xy);
  }
  return StoneSurface(vec3f(0),n,1.,0.,0.,0.,0.,emit,1.,vec3f(0));
}

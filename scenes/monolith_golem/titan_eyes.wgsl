fn ray_eye_surface(p: vec3f,n: vec3f,fp: f32,side: u32) -> StoneSurface {
  let signals = {{SIGNALS}}();
  let q = p-{{EMBER_CENTER}}(side);
  let rest = vec3f(q.x,cos(signals.z)*q.y-sin(signals.z)*q.z,sin(signals.z)*q.y+cos(signals.z)*q.z);
  // The polished cornea still reflects the studio when the emission valve shuts.
  let emission = signals.y*roar_radiance(molten_eye(rest,fp,signals.y,side),.66*signals.y);
  return StoneSurface(vec3f(.004,.005,.006),n,.09,0.,.50,0.,0.,emission,1.,vec3f(0));
}

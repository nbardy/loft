// Drive the actual pool from the same valve as the socket recess, including secondary rays.
fn king_eye(p: vec3f,width: f32,side: u32,signal: vec2f) -> vec3f {
  if {{SIGNALS}}().w>.5 { return vec3f(.040); }
  let valve = max(.29*signal.x,signal.y);
  return valve*roar_radiance(molten_eye(p,width,valve,side),.74*signal.y);
}

fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  return StoneSurface(vec3f(.23,.20,.17),n,.78,0.,.35,0.,0.,vec3f(0),1.,vec3f(0));
}

// Drive the actual pool from the same valve as the socket recess, including secondary rays.
fn king_eye(n: vec3f,p: vec3f,width: f32,side: u32,signal: vec4f) -> StoneSurface {
  let valve = max(.29*signal.x,signal.y);
  let heat = select(valve*roar_radiance(molten_eye(p,width,valve,side),.74*signal.y),vec3f(0),signal.w>.5);
  return StoneSurface(vec3f(.003),n,.11,0.,.50,0.,0.,heat,1.,vec3f(0));
}

fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  return StoneSurface(vec3f(.23,.20,.17),n,.78,0.,.35,0.,0.,vec3f(0),1.,vec3f(0));
}

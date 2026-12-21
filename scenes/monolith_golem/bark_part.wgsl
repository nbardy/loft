fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  var state = {{INPUTS}}();
  state.seed = seed;
  let offset = part_offset(seed).xy;
  let growth = vec3f(1.,.48,.23);
  // Blend into the planar chart before a rounded cedar crown compresses the
  // cylindrical roots into a bundle of parallel stripes.
  let cedar_head = head && ctl.y < .5;
  let cap = smoothstep(select(.69,.54,cedar_head),select(.94,.85,cedar_head),abs(n.y));
  var side: BarkSurface;
  if cap < 1. {
    // Each billet wraps about its own fitted Y axis. On a bevel, pull back the
    // cylindrical height gradient onto the actual hit plane before shading.
    let r = length(p.xz);
    let radial = select(vec3f(0,0,1),vec3f(p.x,0,p.z)/max(r,1e-6),r>1e-6);
    let chart_frame = mat3x3f(vec3f(radial.z,0,-radial.x),vec3f(0,1,0),radial);
    let period = 6.28318530718*radius;
    let uv = vec2f(radius*atan2(radial.x,radial.z),p.y)+offset;
    let chart = BarkChart(uv,period,chart_frame,radius/max(.20*radius,r));
    side = bark_cut_surface(chart,fp,state,growth,true,false);
    let g = side.normal/max(.01,dot(side.normal,radial))-radial;
    side.normal = normalize(n+g-n*dot(n,g));
  }
  if cap > 0. {
    // A sawn end gets a planar cut. Fade only through the rounded arris where
    // cylinder arc length becomes ill-conditioned near its axis.
    let sign_y = sign(n.y);
    let cut_n = vec3f(0,sign_y,0);
    let basis = mat3x3f(vec3f(1,0,0),vec3f(0,0,-sign_y),cut_n);
    let cut = bark_cut_surface(BarkChart((transpose(basis)*p).xy+offset,0.,basis,1.),fp,state,growth,true,false);
    let g = cut.normal/max(.01,dot(cut.normal,cut_n))-cut_n;
    let cut_normal = normalize(n+g-n*dot(n,g));
    side.albedo = mix(side.albedo,cut.albedo,cap);
    side.normal = normalize(mix(side.normal,cut_normal,cap));
    side.roughness = mix(side.roughness,cut.roughness,cap);
  }
  return StoneSurface(side.albedo,side.normal,side.roughness,0.,.50,0.,0.,vec3f(0),1.,vec3f(0));
}

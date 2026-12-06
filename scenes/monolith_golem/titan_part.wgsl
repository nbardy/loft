// Cooling folds wrap across the whole stone in its local frame. The returned
// phase is also the classifier used for the lossless projected-area audit.
fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  let scale = cut_scale(radius);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  let shift = 6.28318*part_random(seed+61u);
  let flow = 1.43*c+.23*q.z+.27*sin(2.6*t+.84*q.z+shift)+.081*sin(5.2*q.z-3.1*t);
  let folded = abs(fract(flow+.43)-.5)*2.;
  let fw = clamp(1.4*fp.width_m/scale,.003,.11);
  let crust = 1.-smoothstep(.18-fw,.18+fw,folded);
  if round({{VOLUME_CONTROLS}}().y)==6. {
    let masks = select(vec3f(0,0,1),vec3f(1.-crust,crust,0),head);
    return StoneSurface(masks,n,1.,0.,0.,0.,0.,vec3f(0),1.,vec3f(0));
  }
  var smooth_n = n;
  if head && depth<.001 {
    // Across a cell face the trilinear field is continuous but its analytic
    // derivative jumps. A one-voxel secant smooths only the reflected normal.
    let basis = head_frame();
    let world = HEAD_CENTER+basis*p;
    let step = (HEAD_MAX-HEAD_MIN)/128.;
    let dx = vec3f(step.x,0,0);
    let dy = vec3f(0,step.y,0);
    let dz = vec3f(0,0,step.z);
    let g = vec3f(head_distance(world+dx)-head_distance(world-dx),
                  head_distance(world+dy)-head_distance(world-dy),
                  head_distance(world+dz)-head_distance(world-dz))/step;
    let direction = transpose(basis)*g/max(length(g),.00001);
    smooth_n = normalize(mix(n,direction,smoothstep(.60,.96,dot(n,direction))));
  }
  let ts = continuum_surface_frame(smooth_n);
  let meso = continuum_tri_sample_meso(0u,p,n,fp,.001,.5,seed,seed,false,true);
  let moments = continuum_reconstruct_moments(meso);
  let donor = ts[0]*moments.mu.x+ts[1]*moments.mu.y;
  // A travelling shell front has unequal radii and opens out toward one bank.
  let arc = 7.2*t+3.5*c*c+1.9*q.z+shift;
  let tilted = cut.tangent*(.070*sin(arc)+.022*sin(2.31*arc))+
               vec3f(0,0,1)*.042*cos(arc+.6*c);
  let ridge = 88.*flow+2.4*sin(4.5*t+q.z)+.55*sin(5.2*q.z+2.*t);
  let across = vec3f(-cut.tangent.y,cut.tangent.x,.26);
  let rope = across*(.51*sin(ridge)+.15*sin(2.*ridge+.4));
  let slope = mix(tilted,rope,crust)+(.08+.16*crust)*donor;
  let normal = normalize(smooth_n+slope-smooth_n*dot(smooth_n,slope));
  let glass = vec3f(.0034,.0040,.0053)*(.93+.07*cos(arc));
  let char = vec3f(.018,.015,.013)*(.90+.10*cos(ridge));
  let variance = max(0.,moments.covariance.x+moments.covariance.z);
  let polish = clamp(continuum_fold_residual_variance(.096+.033*sin(arc),.00035*variance),.06,.17);
  let rough = mix(polish,.61-.14*cos(ridge),crust);
  var emission = vec3f(0);
  if head {
    let side = u32(p.x>0.);
    let origin = transpose(head_frame())*({{EMBER_CENTER}}(side)-HEAD_CENTER);
    let peak = {{SIGNALS}}().y;
    emission = socket_lava(p,origin,depth,vec2f(peak,.69*peak));
  }
  return StoneSurface(mix(glass,char,crust),normal,rough,0.,.5,0.,0.,emission,1.,vec3f(0));
}

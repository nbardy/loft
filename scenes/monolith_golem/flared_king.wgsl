// Drive the actual pool from the same valve as the socket recess, including secondary rays.
fn king_eye(n: vec3f,p: vec3f,width: f32,side: u32,signal: vec4f) -> StoneSurface {
  let valve = max(.29*signal.x,signal.y);
  let heat = select(valve*sqrt(valve)*roar_radiance(molten_eye(p,width,valve,side),.74*signal.y),vec3f(0),signal.w>.5);
  return StoneSurface(vec3f(.003),n,.11,0.,.50,0.,0.,heat,1.,vec3f(0));
}

fn king_orbital_cut(p: vec3f,socket: vec3f) -> FractureCut {
  var cut = socket_cut(p,socket);
  let q = p-socket;
  // Arrest the geometric fissure before the projecting ala or the lower cheek.
  cut.height = max(0.,min(cut.height,min(.120-q.z,.118+q.y)));
  return cut;
}

fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  let signal = {{SIGNALS}}();
  if signal.w>.5 {
    return StoneSurface(vec3f(.23,.20,.17),n,.78,0.,.35,0.,0.,vec3f(0),1.,vec3f(0));
  }
  var scale = cut_scale(radius);
  var cut = fracture_cut(p,scale,seed);
  var emission = vec3f(0);
  if head {
    let socket = transpose(head_frame())*({{EMBER_CENTER}}(u32(p.x>0.))-HEAD_CENTER);
    scale = .255;
    cut = king_orbital_cut(p,socket);
    emission = socket_lava(p,socket,depth,signal.xy*signal.xy);
  }
  // Islands of rind survive on the rim of the arrested shell fracture.
  let along = dot(p,cut.tangent)/scale;
  let grit = glass_grit(p*37.,seed+183u);
  let bank = abs(abs(cut.across/scale)-(.145+.065*sin(4.1*along)+.13*(grit-.5)));
  let aa = clamp(fp.width_m/scale,.003,.055);
  let width = {{INPUTS}}().w;
  let basalt = (1.-smoothstep(width-aa,width+aa,bank)) *
              (1.-smoothstep(.045,.13,depth/scale));
  var pigment = mix(vec3f(.0032,.0041,.0054),vec3f(.010,.0105,.011),basalt);
  if round({{VOLUME_CONTROLS}}().y)==6. {
    // The blue channel carries zero mineral fill. The other two integrate to rock coverage.
    return StoneSurface(vec3f(basalt,1.-basalt,0),n,.1,0.,.5,0.,0.,vec3f(0),1.,vec3f(0));
  }
  let cross_axis = vec3f(-cut.tangent.y,cut.tangent.x,.30);
  let u = along-.36;
  let v = cut.across/scale-.17;
  let front = sqrt(.30*u*u+v*v+.12*p.z*p.z/(scale*scale)+.018);
  let grad = (.30*u*cut.tangent+v*cross_axis+vec3f(0,0,.12*p.z/scale))/front;
  let shell = 27.*front+.61*sin(3.4*along);
  let envelope = exp(-1.7*abs(v)) * continuum_band_gain(fp.width_m,2.6/scale,6.1/scale);
  let slope = (.020+.095*envelope)*sin(shell)*grad;
  let rough = mix(.099+.023*sin(shell),.46+.12*grit,basalt);
  var normal = normalize(n-(slope-n*dot(slope,n))*(1.-basalt));
  if basalt>.001 {
    let donor = continuum_tri_sample_meso(1u,p,n,fp,.001,.5,seed,seed,true,true);
    let moments = continuum_reconstruct_moments(donor);
    let basis = continuum_surface_frame(n);
    normal = normalize(normal-.19*basalt*(moments.mu.x*basis[0]+moments.mu.y*basis[1]));
    pigment *= 1.+.13*basalt*donor.pigment_phase.x;
  }
  return StoneSurface(pigment,normal,rough,0.,mix(.50,.32,basalt),0.,0.,emission,1.,vec3f(0));
}

// Independently classify the actual emitting hit relative to the posed eye.
fn king_source_probe(hit: SurfaceHit) -> vec3f {
  let lit = any(material(hit,.001,hit.n,0u,true).emission>vec3f(0));
  if !lit { return vec3f(0); }
  if hit.id!=HEAD { return vec3f(0,0,1); }
  let chart = transpose(head_frame());
  let side = u32((chart*(hit.p-HEAD_CENTER)).x>0.);
  let relative = chart*(hit.p-{{EMBER_CENTER}}(side));
  let outside = relative.z>=.120 || relative.y<=-.118;
  return vec3f(f32(outside),f32(!outside),0.);
}

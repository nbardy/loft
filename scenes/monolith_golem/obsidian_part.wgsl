{{CARVED_MATERIAL}}
struct OrbitalFracture {
  distance_m: f32,
  arrival_m: f32,
  half_width_m: f32,
  across: vec3f,
  tangent: vec3f,
}

fn orbital_fracture(p: vec3f, origin: vec3f, side: f32, upper: bool, fork: bool) -> OrbitalFracture {
  let axis = normalize(select(vec2f(.56,-.83),vec2f(.35,.94),upper));
  let lateral = vec2f(-axis.y,axis.x);
  // These extruded slips cut the sculpt obliquely in its rest frame.
  let u = vec3f(side,0.,.24);
  let v = vec3f(0.,1.,-.18);
  let along = axis.x*u+axis.y*v;
  let across = lateral.x*u+lateral.y*v;
  let q = p-origin;
  let run = dot(q,along);
  let start = select(0.,select(.163,.127,upper),fork);
  let span = select(select(.405,.430,upper),select(.369,.364,upper),fork);
  let s = clamp(run,start,span);
  let phase = select(.51,1.44,side>0.)+select(1.1,0.,upper);
  let bend = .014*(sin(29.*s+phase)-sin(phase))+.0027*sin(123.*s);
  let delta = s-start;
  let turn = select(0.,select(1.8,-2.5,upper),fork);
  let slope = .406*cos(29.*s+phase)+.3321*cos(123.*s)+2.*turn*delta;
  let gradient = normalize(across-slope*along);
  let offset = (dot(q,across)-bend-turn*delta*delta)/length(across-slope*along);
  let distance_m = sign(offset+1e-10)*length(vec2f(run-s,offset));
  let width = select(.0064,.0035,fork)*
              (1.-.81*smoothstep(start+.36*(span-start),span,s))*
              (.76+.24*sin(67.*s+phase));
  // The daughter starts at exactly the same distance as its parent and
  // advances more slowly through the narrower split.
  return OrbitalFracture(distance_m,s+select(0.,.35*delta,fork),width,gradient,
                         normalize(along-gradient*dot(gradient,along)));
}

fn orbital_fissures(p: vec3f) -> OrbitalFracture {
  var best = OrbitalFracture(1e5,1e5,0.,vec3f(1,0,0),vec3f(0,1,0));
  for (var eye=0u;eye<2u;eye++) {
    let origin = transpose(head_frame())*({{EMBER_CENTER}}(eye)-HEAD_CENTER);
    let side = select(-1.,1.,eye==1u);
    for (var branch=0u;branch<4u;branch++) {
      let crack = orbital_fracture(p,origin,side,(branch&1u)==0u,branch>=2u);
      if abs(crack.distance_m)<abs(best.distance_m) { best = crack; }
    }
  }
  return best;
}

fn heat_fracture(p: vec3f,n: vec3f,fp: MaterialFootprint,crack: OrbitalFracture,
                 progress: f32,m: ptr<function,ContinuumMacroState>) -> vec3f {
  let d = abs(crack.distance_m);
  let w = crack.half_width_m;
  // Integrate the aperture across the cone so distant radiance is diluted
  // by the same thin strip sampled in the close-up.
  let grad = crack.across-n*dot(crack.across,n);
  let fw = max(.00015,length(vec2f(dot(fp.dx_m,grad),dot(fp.dy_m,grad))));
  let aperture = saturate((min(d+.5*fw,w)-max(d-.5*fw,-w))/fw);
  let cold_lip = 1.-smoothstep(.60*w,2.0*w+.5*fw,d);
  if cold_lip <= 0. { return vec3f(0); }
  // Feed the same signed distance back into Continuum before evaluating its
  // meso donor and polish. The cold mineral lip exists even with the valve shut.
  (*m).d_seam_m = crack.distance_m;
  (*m).seam_tangent = crack.tangent;
  (*m).albedo_mean = mix((*m).albedo_mean,vec3f(.013,.010,.009),.76*cold_lip);
  (*m).r_base = mix((*m).r_base,.29,.70*cold_lip);
  let base_n = (*m).macro_normal_ws;
  let lip_slope = .14*cold_lip*smoothstep(.18*w,1.1*w,d)*sign(crack.distance_m);
  (*m).macro_normal_ws = normalize(base_n-grad*lip_slope);
  let behind = progress*.475-crack.arrival_m;
  let filled = smoothstep(0.,.016,behind);
  if filled*aperture <= 0. { return vec3f(0); }
  let cross_core = 1.-smoothstep(.1,1.04,d/max(w,.40*fw));
  let near_eye = exp(-4.5*crack.arrival_m);
  let aged = 1.-smoothstep(.039,.26,behind);
  let pulse = grain3(p*43.+vec3f(.11,-.69,.23)*frame.eye.w);
  let heat = (445.+165.*near_eye+70.*pulse)*cross_core*(.61+.39*max(near_eye,aged));
  return .67*filled*aperture*molten_radiance(1140.+heat);
}

fn part_surface(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                ctl: vec4f,seed: u32,radius: f32,head: bool,depth: f32) -> StoneSurface {
  if depth >= 0. {
    let s = carved_obsidian(p,n,fp,ctl,seed,cut_scale(radius),depth);
    return StoneSurface(s.albedo,s.normal,s.roughness,0.,s.f0/.08,0.,0.,vec3f(0),1.,vec3f(0));
  }
  var offset = part_offset(seed);
  if ctl.y == 2. {
    // Quarry blocks are extracted at an existing joint. Put its tensile
    // root near the block centre, with a seeded offset through the rind.
    offset = glass_anchor(seed) + offset * .11;
  }
  let rest = p+offset;
  var m = glass_macro(rest,n,fp,ctl,seed);
  var emission = vec3f(0);
  if head && p.z>.145 {
    emission = heat_fracture(p,n,fp,orbital_fissures(p),{{LAVA_FILL}}(),&m);
  }
  let g = continuum_obsidian_from_macro(rest,n,fp,ctl,seed,m);
  let tint = mix(vec3f(.83,.88,.94),vec3f(1.12,1.03,.92),part_random(seed+4u));
  // The polish varies most on exposed glass. Leave the matte rind's width intact.
  let dr = .030*(part_random(seed+5u)-.5)*(1.-smoothstep(.09,.25,g.roughness));
  return StoneSurface(g.albedo*tint,g.normal,max(.04,g.roughness+dr),
                      0.,g.f0/.08,0.,0.,emission,1.,vec3f(0));
}

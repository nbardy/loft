// Face 03: stratified jet-black obsidian slabs with ~10% dark columnar basalt crevices.
// Returns (rind, exposed black glass, basalt crevice). The rind phase is retired: every
// point that is not inside a crevice is polished volcanic glass, so nothing reads grey.
fn obsidian_phases(p: vec3f,fp: MaterialFootprint,seed: u32,scale: f32,depth: f32) -> vec3f {
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  let phase = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  let fold = sin(3.2*t+phase+1.7*q.z);
  let chip = .024*sin(17.*t+5.*q.z)*sin(10.*q.z-6.*t);
  let bank = c-.31-.095*fold-.05*sin(7.*q.z+phase)-chip;
  let aa = clamp(.55*fp.width_m/scale,.009,.055);
  // Narrow columnar crevice band: ~10% of exposed area after Monte Carlo calibration.
  let half_width = .122+.040*sin(4.2*t+2.*q.z+phase);
  let bed = smoothstep(.001,.025,depth/scale);
  let basalt = (1.-smoothstep(half_width-aa,half_width+aa,abs(bank)))*(1.-bed);
  return vec3f(0.,1.-basalt,basalt);
}

// Stratified slab coordinate: glass sheets stack across the fracture axis.
fn obsidian_strata(q: vec3f,t: f32,c: f32,phase: f32) -> f32 {
  return fract(2.6*c+.35*sin(1.3*t+phase)+.18*q.z);
}

fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let scar = cut.across/scale;
  let ph = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  // Conchoidal flake fronts: curved ripples whose crests bend around the strike point.
  let shell = 6.2*t+4.8*scar*scar+1.8*q.z+f32(seed&15u);
  let ripple = .11*sin(shell)+.034*sin(2.4*shell+.7);
  // Slab steps: each stratum tilts slightly so the reflected softbox breaks plate by plate.
  let s = obsidian_strata(q,t,scar,ph);
  let step = .05*(s-.5);
  let slope = ripple*cut.tangent+step*vec3f(0.,1.,0.);
  let glass_n = normalize(n+slope-n*dot(n,slope));
  let glass = vec3f(.0045,.0052,.0068)*(.92+.16*cos(shell));
  // Charred edge: the stratum boundaries darken toward the floor of the albedo range.
  let edge = 1.-smoothstep(0.,.08,min(s,1.-s));
  let albedo = glass*(1.-.30*edge);
  let rough = clamp(.085+.03*sin(shell)+.05*edge,.05,.18);
  var surface = GraniteSurface(albedo,glass_n,rough,n,0.,-depth);
  if phase.z>0. {
    var state = {{INPUTS}}();
    state.seed = seed;
    let seam = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),clamp(2.33*scale,.30,.82));
    // Columnar basalt: keep the seam's faceted normal, replace its pale albedo with charred basalt.
    let lum = dot(seam.albedo,vec3f(.2126,.7152,.0722));
    let basalt = vec3f(.0125,.0118,.0112)*(.85+.3*clamp(lum,0.,1.));
    surface.albedo = mix(surface.albedo,basalt,phase.z);
    surface.roughness = mix(surface.roughness,.55,phase.z);
    surface.normal = normalize(mix(glass_n,seam.normal,phase.z));
    surface.flake_normal = seam.flake_normal;
    surface.coverage = seam.coverage*phase.z;
  }
  return surface;
}

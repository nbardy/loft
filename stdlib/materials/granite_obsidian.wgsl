// Return volcanic rind, exposed black glass, and dark granitic fault fill.
// The two contacts meander along the tensile axis, including on uncut faces.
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
  let half_width = .17+.055*sin(4.2*t+2.*q.z+phase);
  let bed = smoothstep(.001,.025,depth/scale);
  let mineral = (1.-smoothstep(half_width-aa,half_width+aa,abs(bank)))*(1.-bed);
  let exposed = max(bed,1.-smoothstep(.53-aa,.53+aa,abs(c+.11+.13*fold)));
  return vec3f((1.-mineral)*(1.-exposed),(1.-mineral)*exposed,mineral);
}

fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let scar = cut.across/scale;
  // Curved flake fronts displace the reflected card across the black faces.
  let shell = 6.2*t+4.8*scar*scar+1.8*q.z+f32(seed&15u);
  let slope = (.095*sin(shell)+.028*sin(2.4*shell))*cut.tangent;
  let glass_n = normalize(n+slope-n*dot(n,slope));
  let grain = sin(dot(p,vec3f(39.,63.,-21.))+.9*sin(34.*p.y));
  let rind = vec3f(.017,.019,.020)*(.97+.11*grain);
  let glass = vec3f(.005,.006,.008)*(.96+.12*cos(shell));
  let volcanic = phase.x+phase.y;
  let polish = phase.y/max(.0001,volcanic);
  let normal = normalize(mix(n,glass_n,polish));
  let rough = mix(.63+.045*grain,.095+.032*sin(shell),polish);
  var surface = GraniteSurface(mix(rind,glass,polish),normal,rough,n,0.,-depth);
  if phase.z>0. {
    var state = {{INPUTS}}();
    state.seed = seed;
    let seam = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),clamp(2.33*scale,.30,.82));
    let lum = dot(seam.albedo,vec3f(.2126,.7152,.0722));
    let granite = max(vec3f(.009),mix(vec3f(lum),seam.albedo,.56)*vec3f(.105,.10,.094));
    surface.albedo = mix(surface.albedo,granite,phase.z);
    surface.roughness = mix(surface.roughness,seam.roughness,phase.z);
    surface.normal = normalize(mix(normal,seam.normal,phase.z));
    surface.flake_normal = seam.flake_normal;
    surface.coverage = seam.coverage*phase.z;
  }
  return surface;
}

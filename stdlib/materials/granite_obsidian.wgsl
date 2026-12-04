// The glass sheet follows one bank of the measured B+H tensile fault. The
// opposite wall retains quarry crystals, except where melt overtops the lip.
fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  let phase = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  let grain = sin(21.*t+6.*q.z+phase)*sin(12.*q.z-8.*t);
  let lip = .33+.17*sin(2.9*t+phase)+.09*sin(5.*q.z-3.*t)+.025*grain;
  let drips = pow(.5+.5*cos(10.*t+2.3*q.z+phase),6.);
  let outside = max(c-lip,-c-.055-.23*drips);
  let aa = clamp(.58*fp.width_m/scale,.004,.065);
  let bed = smoothstep(.012,.056,depth/scale);
  // A tapered granite septum survives within the broad glass sill.
  let inclusion = abs(c-.18-.068*sin(4.*t+1.8*q.z))-.022-.012*grain;
  let septum = (1.-smoothstep(-aa,aa,inclusion))*smoothstep(-.70,-.19,t)*(1.-smoothstep(.28,.92,t));
  let glass = max(bed,(1.-smoothstep(-aa,aa,outside))*(1.-septum));
  let wave = 4.5*t+2.7*q.z+phase;
  let ripple = (.040*cos(wave)+.018*sin(2.4*wave))*cut.tangent;
  let gn = normalize(n+ripple-n*dot(n,ripple));
  let glass_color = vec3f(.006,.008,.010)*(.9+.14*sin(wave));
  let glass_r = mix(.113,.053,bed)+.018*(.5+.5*sin(wave));
  if glass>=1. { return GraniteSurface(glass_color,gn,glass_r,gn,0.,-depth); }
  var state = {{INPUTS}}();
  state.seed = seed;
  var host = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),clamp(2.33*scale,.30,.82));
  // Grade mineral reflectance in linear space while retaining signed crystal
  // contrast, roughness moments and the energy-conserving mica coverage.
  host.albedo = mix(max(vec3f(.008),host.albedo*vec3f(.44,.48,.50)),glass_color,glass);
  host.normal = normalize(mix(host.normal,gn,glass));
  host.roughness = mix(host.roughness,glass_r,glass);
  host.coverage *= 1.-glass;
  return host;
}

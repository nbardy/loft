// Channels keep the composite phase AOV contract: rind, glass, fault fill.
fn obsidian_phases(p: vec3f,fp: MaterialFootprint,seed: u32,scale: f32,depth: f32) -> vec3f {
  let cut = fracture_cut(p,scale,seed);
  let t = dot(p,cut.tangent)/scale;
  let z = p.z/scale;
  let phase = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  let bank = cut.across/scale-.22-.064*sin(3.2*t+phase+1.7*z);
  let half_width = .014+.004*sin(4.2*t+2.*z+phase);
  // Integrate the line over the footprint. A subpixel seam retains its mass.
  let aa = max(.001,.53*fp.width_m/scale);
  let overlap = max(0.,min(bank+aa,half_width)-max(bank-aa,-half_width));
  let seam = clamp(overlap/(2.*aa),0.,1.)*(1.-smoothstep(.001,.025,depth/scale));
  return vec3f(0.,1.-seam,seam);
}

fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  // Open, curved flake fronts radiate from the broken bank. Suppress their
  // slopes on sheltered faces and once a period approaches pixel bandwidth.
  let across = vec3f(-cut.tangent.y,cut.tangent.x,-.19);
  let wave = 9.*t+5.6*c*c+2.1*q.z+f32(seed&15u);
  let grad = 9.*cut.tangent+11.2*c*across+vec3f(0.,0.,2.1);
  let chip = 1.-smoothstep(.14,1.12,abs(c+.12*t));
  let resolved = 1.-smoothstep(1.,3.14,length(grad)*fp.width_m/scale);
  let slope = normalize(grad)*chip*resolved*(.107*sin(wave)+.026*sin(2.*wave));
  let normal = normalize(n+(slope-n*dot(n,slope))*phase.y);
  let glass = vec3f(.0034,.0041,.0051)*(1.+.12*chip*cos(wave));
  let rough = .088+.038*chip+.019*chip*sin(wave);
  return GraniteSurface(mix(glass,vec3f(.0078,.0076,.0074),phase.z),normal,
                        mix(rough,.155,phase.z),n,0.,-depth);
}

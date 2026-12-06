// 98% pure jet-black conchoidal volcanic obsidian glass with <2% matte charcoal
// fracture micro-seams and ZERO pale grey granite.
fn obsidian_phases(p: vec3f,fp: MaterialFootprint,seed: u32,scale: f32,depth: f32) -> vec3f {
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  let phase = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  let fold = sin(3.1*t+phase+1.6*q.z);
  let chip = .018*sin(19.*t+6.*q.z)*sin(11.*q.z-5.*t);
  let seam_line = c-.34-.085*fold-.04*sin(7.*q.z+phase)-chip;
  let aa = clamp(.45*fp.width_m/scale,.003,.020);
  let half_w = .0175+.0045*sin(5.2*t+2.4*q.z+phase);
  let bed = smoothstep(.001,.018,depth/scale);
  let charcoal_seam = (1.-smoothstep(half_w-aa,half_w+aa,abs(seam_line)))*(1.-bed);
  let glass = 1.-charcoal_seam;
  return vec3f(charcoal_seam,glass,0.);
}

fn obsidian_cleave_grad(u: f32,k: f32) -> f32 {
  let f = fract(u)-.5;
  return f/sqrt(f*f+k);
}

fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let scar = cut.across/scale;
  let h0 = f32(continuum_hash(seed+19u)&1023u)/1023.;
  let h1 = f32(continuum_hash(seed+131u)&1023u)/1023.;
  let h2 = f32(continuum_hash(seed+277u)&1023u)/1023.;
  let phi = 6.28318*h0;
  let perp = vec3f(-cut.tangent.y,cut.tangent.x,0.);
  let axis_z = vec3f(0.,0.,1.);

  // Curved conchoidal Wallner ripple fronts radiating across the fractured glass face.
  let tc = t-.22*sin(phi);
  let sc = scar+.18*cos(phi);
  let r_shell = sqrt(tc*tc+1.55*sc*sc+.035);
  let shell_w1 = 9.6*r_shell+1.45*q.z+phi;
  let shell_w2 = 22.0*r_shell-2.4*q.z+2.1*phi;
  let fine_aa = 1.-smoothstep(.016,.090,fp.width_m/scale);
  let rad_dir = (tc*cut.tangent+1.55*sc*perp)/max(r_shell,.11);
  let wallner = (.092*sin(shell_w1)+.028*fine_aa*sin(shell_w2))*rad_dir;

  // Three intersecting angular volcanic cleavage facet planes (chiseled obsidian shards).
  let a1 = .72*t+.54*scar+.42*q.z+h0;
  let a2 = -.52*t+.80*scar-.58*q.z+h1;
  let a3 = .38*t-.46*scar+.84*q.z+h2;
  let f1_dir = normalize(.72*cut.tangent+.54*perp+.42*axis_z);
  let f2_dir = normalize(-.52*cut.tangent+.80*perp-.58*axis_z);
  let f3_dir = normalize(.38*cut.tangent-.46*perp+.84*axis_z);
  let facet_k = mix(.0022,.018,smoothstep(.008,.075,fp.width_m/scale));
  let cleave1 = obsidian_cleave_grad(a1,facet_k);
  let cleave2 = obsidian_cleave_grad(a2,facet_k);
  let cleave3 = obsidian_cleave_grad(a3,facet_k);
  let facet_slope = .088*cleave1*f1_dir+.064*cleave2*f2_dir+.044*cleave3*f3_dir;

  // Fresh sheared fracture beds carry sharper hackle ripples and deeper gloss.
  let bed = smoothstep(.001,.022,depth/scale);
  let hackle = bed*(.055*sin(17.*t+7.*scar+phi)*cut.tangent);

  let raw_slope = wallner+facet_slope+hackle;
  let tang_slope = raw_slope-n*dot(n,raw_slope);
  let slope_len = length(tang_slope);
  let clamped_slope = tang_slope*min(1.,.24/max(slope_len,1e-5));
  let glass_n = normalize(n+clamped_slope);

  let ridge_sharp = 1.-min(abs(cleave1),min(abs(cleave2),abs(cleave3)));
  let grain = sin(dot(p,vec3f(43.,67.,-29.))+.8*sin(37.*p.y));

  // Deep jet-black volcanic glass albedo (0.0020-0.0065) with cool smoky obsidian depth.
  let glass_albedo = vec3f(.0022,.0026,.0034)*(.86+.20*cos(shell_w1)+.14*ridge_sharp);
  let bed_albedo = vec3f(.0016,.0020,.0027);
  let final_glass_albedo = mix(glass_albedo,bed_albedo,.65*bed);

  // Glossy conchoidal glass roughness (0.048-0.148): razor cleavage sheen + subtle Wallner wave bands.
  let wave_satin = .5+.5*sin(shell_w1);
  let glass_rough = mix(.058+.054*wave_satin+.028*fine_aa*(1.-ridge_sharp),
                        .046+.024*wave_satin,
                        bed);

  // <2% deep matte charcoal micro-seam lines (ZERO pale grey granite).
  let seam_albedo = vec3f(.0042,.0045,.0050)*(.94+.08*grain);
  let seam_rough = .56+.05*grain;

  let polish = phase.y;
  let albedo = mix(seam_albedo,final_glass_albedo,polish);
  let normal = normalize(mix(n,glass_n,polish));
  let rough = mix(seam_rough,glass_rough,polish);
  return GraniteSurface(albedo,normal,rough,n,0.,-depth);
}

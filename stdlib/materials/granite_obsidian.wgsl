// Return charred ropy pahoehoe crust, quenched jet-black obsidian glass, and zero pale granite.
// Face 04 target: ~82% quenched jet-black obsidian glass + ~18% dark charred ropy pahoehoe crust.
fn obsidian_phases(p: vec3f,fp: MaterialFootprint,seed: u32,scale: f32,depth: f32) -> vec3f {
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  let phase = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  // Organic meandering pahoehoe crust margin along the cooled outer flanks of each slab.
  let fold = sin(2.6*t+phase+1.5*q.z)+.40*sin(5.8*t-2.2*q.z+1.7*phase);
  let rope_edge = .052*sin(14.*t+4.4*q.z+phase)+.022*cos(23.*t-6.8*q.z);
  let bank = c-.55-.13*fold-rope_edge;
  let aa = clamp(.55*fp.width_m/scale,.008,.050);
  let half_w = .125+.045*sin(3.4*t+1.9*q.z+phase);
  let main_crust = 1.-smoothstep(half_w-aa,half_w+aa,abs(bank));
  // Small secondary charred slag apron on the opposite extreme margin for organic clustering.
  let far_bank = c+.90+.15*sin(3.1*t-2.0*q.z+phase);
  let far_crust = 1.-smoothstep(.080-aa,.080+aa,abs(far_bank));
  // Freshly carved fracture beds and orbital fissures always expose pure black obsidian glass.
  let bed = smoothstep(.0008,.015,depth/scale);
  let crust = clamp(max(main_crust,far_crust),0.,1.)*(1.-bed);
  let glass = 1.-crust;
  return vec3f(crust,glass,0.);
}

fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let scar = cut.across/scale;
  let salt = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;

  // Orthonormal tangent basis aligned to fracture propagation (safe for all face orientations).
  let ref_t = cut.tangent-n*dot(n,cut.tangent);
  let tang_len = length(ref_t);
  let pick_x = abs(n.z)>.9;
  let up_ref = select(vec3f(0.,0.,1.),vec3f(1.,0.,0.),pick_x);
  let fallback = normalize(up_ref-n*dot(n,up_ref));
  let tang_dir = select(fallback,ref_t/max(tang_len,1e-5),tang_len>1e-4);
  let perp_dir = normalize(cross(n,tang_dir));

  let fine_fade = 1.-smoothstep(.003,.020,fp.width_m/max(scale,.05));

  // --- Phase Y (~82%): Quenched Jet-Black Conchoidal Obsidian Glass ---
  // Concentric curved Wallner fracture ripples + secondary conchoidal harmonics + crisp hackle.
  let shell = 6.8*t+5.4*scar*scar+1.8*q.z+f32(seed&15u);
  let rib_slope = .118*sin(shell)+.038*sin(2.35*shell+.65)*fine_fade;
  let hackle = .034*sin(15.5*scar+3.1*t+salt)*cos(6.2*t-3.9*q.z)*fine_fade;
  let glass_slope = rib_slope*tang_dir+hackle*perp_dir;
  let glass_n = normalize(n+glass_slope-n*dot(n,glass_slope));
  // Ultra-deep jet-black volcanic glass albedo (0.0022-0.0046) with faint cool glassy depth.
  let flow_band = .5+.5*cos(shell+.4*q.z);
  let glass_albedo = mix(vec3f(.0020,.0023,.0030),vec3f(.0038,.0042,.0052),flow_band);
  // Razor-sharp glossy conchoidal cleavage roughness (0.052-0.125) with crisp specular ribbons.
  let glass_rough = clamp(.062+.026*sin(shell)+.020*abs(cos(2.35*shell+.65))*fine_fade,.048,.132);

  // --- Phase X (~18%): Dark Charred Ropy Pahoehoe Volcanic Crust ---
  // Festooned parabolic lava-flow ropes with pinched black troughs and dark vitreous-slag crests.
  let rope_arg = 13.5*(t+.36*scar*scar)+1.6*sin(5.2*scar+salt)+2.2*q.z;
  let rope_s = sin(rope_arg);
  let rope_c = cos(rope_arg);
  // Rounded rope crests (abs(sin)) meet at sharp V-pinched charred creases.
  let rope_crest = abs(rope_s);
  let rope_sign = select(-1.,1.,rope_s>=0.);
  let d_rope_dt = 13.5*rope_c*rope_sign;
  let d_rope_ds = (13.5*.72*scar+1.6*5.2*cos(5.2*scar+salt))*rope_c*rope_sign;
  let micro_vesicle = sin(dot(p,vec3f(57.,83.,-41.))+1.1*sin(46.*p.y))*fine_fade;
  let crust_slope = (.024*d_rope_dt+.045*micro_vesicle)*tang_dir
                  + (.020*d_rope_ds+.038*cos(dot(p,vec3f(-61.,49.,73.)))*fine_fade)*perp_dir;
  let crust_n = normalize(n+crust_slope-n*dot(n,crust_slope));
  // Strictly charcoal-black volcanic crust (albedo 0.005-0.017, ALWAYS < 0.025, ZERO pale grey!).
  let valley_dark = smoothstep(.04,.58,rope_crest);
  let slag_tint = mix(vec3f(.0045,.0045,.0050),vec3f(.0155,.0142,.0132),valley_dark);
  let crust_albedo = slag_tint*(.92+.14*micro_vesicle);
  // Satin-vitreous charred basaltic slag roughness (0.28 on rope crests, 0.44 in pinched troughs)
  // prevents broad diffuse white specular washout under bright studio softboxes.
  let crust_rough = clamp(mix(.44,.28,valley_dark)+.03*micro_vesicle,.24,.48);

  // Subtle stepped quench-lip bevel where pahoehoe crust fuses onto cleaved obsidian glass.
  let contact_lip = 4.*phase.x*phase.y;
  let lip_n = normalize(mix(glass_n,crust_n,phase.x)-.11*contact_lip*perp_dir);
  let albedo = mix(glass_albedo,crust_albedo,phase.x)*(1.-.28*contact_lip);
  let rough = mix(glass_rough,crust_rough,phase.x);

  var surface = GraniteSurface(albedo,lip_n,rough,n,0.,-depth);
  // Preserve template binding compatibility without ever injecting pale grey granite.
  if phase.z > 0. {
    var state = {{INPUTS}}();
    state.seed = seed;
    let seam = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),clamp(2.33*scale,.30,.82));
    surface.albedo = mix(surface.albedo,clamp(seam.albedo*.04,vec3f(.004),vec3f(.016)),phase.z);
    surface.roughness = mix(surface.roughness,.34,phase.z);
    surface.normal = normalize(mix(lip_n,seam.normal,phase.z));
  }
  return surface;
}

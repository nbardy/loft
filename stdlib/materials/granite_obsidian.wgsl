// Face 03: 90% stratified jet-black volcanic obsidian slabs + 10% dark columnar volcanic basalt crevices.
// Zero pale grey granite: contrast comes from mirror-gloss conchoidal/stratified obsidian vs dark matte basalt crevices.
fn columnar_joint_field(q: vec3f, seed: u32) -> f32 {
  let ang = 3.14159 * f32((continuum_hash(seed + 193u) & 1023u)) / 1023.;
  let c = cos(ang);
  let s = sin(ang);
  let u = c * q.x - s * q.z;
  let v = s * q.x + c * q.z;
  // Tri-axial hexagonal columnar joint coordinates, gently warped by volcanic cooling.
  let p = vec2f(u, v) * 2.15 + .11 * vec2f(sin(3.7 * q.y + 1.3 * v), cos(3.3 * q.y - 1.7 * u));
  let a1 = abs(fract(p.x) - .5);
  let a2 = abs(fract(.5 * p.x + .8660254 * p.y) - .5);
  let a3 = abs(fract(.5 * p.x - .8660254 * p.y) - .5);
  return min(a1, min(a2, a3));
}

fn obsidian_phases(p: vec3f,fp: MaterialFootprint,seed: u32,scale: f32,depth: f32) -> vec3f {
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let c = cut.across/scale;
  let phase = 6.28318*f32(continuum_hash(seed+73u)&1023u)/1023.;
  let fold = sin(3.4*t+phase+1.7*q.z);
  let chip = .018*sin(19.*t+6.*q.z)*sin(11.*q.z-5.*t);
  let bank = c-.34-.085*fold-.045*sin(7.*q.z+phase)-chip;
  let aa = clamp(.55*fp.width_m/scale,.006,.042);
  let bed = smoothstep(.001,.018,depth/scale);
  // Narrow dark columnar basalt fault crevice + localized columnar joint seams (~10% total area).
  let bank_hw = .044+.018*sin(4.6*t+2.1*q.z+phase);
  let fault_basalt = 1.-smoothstep(bank_hw-aa,bank_hw+aa,abs(bank));
  let joint_d = columnar_joint_field(q,seed);
  let joint_gate = smoothstep(.15,.72,sin(1.9*q.x-1.6*q.y+2.3*q.z+phase));
  let joint_basalt = (1.-smoothstep(.024-aa*.5,.024+aa*.5,joint_d))*joint_gate;
  let basalt = saturate(max(fault_basalt,joint_basalt))*(1.-bed);
  // Thin dark quenched volcanic obsidian bevel edge bordering basalt crevices (~2-3% area).
  let edge_hw = bank_hw+.022;
  let quenched_rim = (1.-smoothstep(edge_hw-aa,edge_hw+aa,abs(bank)))*(1.-basalt)*(1.-bed);
  let exposed = max(bed,1.-quenched_rim);
  return vec3f((1.-basalt)*(1.-exposed),(1.-basalt)*exposed,basalt);
}

fn granite_obsidian(p: vec3f,n: vec3f,gravity: vec3f,fp: MaterialFootprint,
                    seed: u32,scale: f32,depth: f32) -> GraniteSurface {
  let phase = obsidian_phases(p,fp,seed,scale,depth);
  let cut = fracture_cut(p,scale,seed);
  let q = p/scale;
  let t = dot(q,cut.tangent);
  let scar = cut.across/scale;
  // Tilted volcanic flow-band stratification across each obsidian slab.
  let strata_ang = 1.35*(f32(continuum_hash(seed+31u)&1023u)/1023.-.5);
  let strata_dir = normalize(vec3f(.44*sin(strata_ang),cos(strata_ang),.32*sin(strata_ang+1.2)));
  let strata_phase = 6.28318*f32(continuum_hash(seed+137u)&1023u)/1023.;
  let strata_u = 6.4*dot(q,strata_dir)+.32*sin(2.5*t+1.6*q.z+strata_phase);
  let strata_wave = sin(strata_u)+.36*sin(2.*strata_u+.55)+.14*sin(3.*strata_u+1.1);
  let strata_deriv = cos(strata_u)+.72*cos(2.*strata_u+.55)+.42*cos(3.*strata_u+1.1);
  let strata_band = smoothstep(-.78,.82,strata_wave);
  // Deep curved conchoidal fracture ripples (Wallner lines) + stratified cleavage steps.
  let shell = 7.4*t+5.4*scar*scar+2.1*q.z+f32(seed&15u);
  let conchoidal = (.108*sin(shell)+.036*sin(2.35*shell))*cut.tangent;
  let terrace = .054*strata_deriv*strata_dir;
  let slope = conchoidal+terrace;
  let glass_n = normalize(n+slope-n*dot(n,slope));
  let grain = sin(dot(p,vec3f(43.,67.,-29.))+.85*sin(37.*p.y));
  // True jet-black volcanic obsidian albedo (0.0020 - 0.0062) with cool volcanic glass depth.
  let vitreous = vec3f(.0021,.0025,.0034)*(.94+.10*cos(shell));
  let flow_sheen = vec3f(.0045,.0050,.0064)*(.95+.08*grain);
  let glass = mix(vitreous,flow_sheen,strata_band*.65);
  let quenched = vec3f(.0052,.0056,.0066)*(.95+.09*grain);
  let volcanic = phase.x+phase.y;
  let polish = phase.y/max(.0001,volcanic);
  let normal = normalize(mix(n,glass_n,polish));
  let glass_rough = mix(.052,.132,strata_band*.78)+.018*sin(shell);
  let rough = clamp(mix(.25+.04*grain,glass_rough,polish),.042,.34);
  var surface = GraniteSurface(mix(quenched,glass,polish),normal,rough,n,0.,-depth);
  if phase.z>0. {
    var state = {{INPUTS}}();
    state.seed = seed;
    let seam = granite_cut_surface(p,n,gravity,fp,state,vec2f(.50,.55),clamp(2.33*scale,.30,.82));
    // Dark charred columnar volcanic basalt crevices (strictly deep charcoal-black, ZERO pale grey!).
    let lum = dot(seam.albedo,vec3f(.2126,.7152,.0722));
    let basalt_var = clamp(.72+.55*lum,.65,1.25);
    let basalt_col = vec3f(.0078,.0083,.0096)*basalt_var;
    let basalt_rough = clamp(.44+.12*(seam.roughness-.5),.38,.56);
    surface.albedo = mix(surface.albedo,basalt_col,phase.z);
    surface.roughness = mix(surface.roughness,basalt_rough,phase.z);
    surface.normal = normalize(mix(normal,seam.normal,phase.z));
    surface.flake_normal = seam.flake_normal;
    surface.coverage = 0.;
  }
  return surface;
}

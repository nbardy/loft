// Poly Haven rock_pitted_mossy (CC0) supplies relief and roughness. The
// photographed pigment is deliberately excluded from the dressed surfaces.
{{LATTICE_SRC}}
{{BANDS}}
{{DFG}}
{{OPENPBR}}
{{MICRO_SURFACE}}
{{PACK}}

struct StoneRelief {
  slope: vec3f,
  slope_variance: f32,
  roughness: f32,
  ao: f32,
}

struct StoneSite {
  p: vec3f,
  n: vec3f,
  footprint: f32,
  tone: f32,
  cavity: f32,
  wear: f32,
  growth: f32,
  thin_edge: f32,
  fire: f32,
}

struct StoneSurface {
  albedo: vec3f,
  normal: vec3f,
  roughness: f32,
  metal: f32,
  specular: f32,
  anisotropy: f32,
  scatter: f32,
  emission: vec3f,
  micro_ao: f32,
}

fn stone_footprint(p: vec3f, n: vec3f, v: vec3f) -> f32 {
  let px_m = 2.*length(frame.eye.xyz-p)/(f32(frame.size.y)*abs(frame.view_proj[1][1]));
  return px_m*inverseSqrt(max(abs(dot(n,v)),.22));
}

fn stone_relief(site: StoneSite, frequency: f32) -> StoneRelief {
  let header = PbrPackHeaderTable[0];
  if header.mip_count == 0u || header.tile_size_mm <= 0. {
    return StoneRelief(vec3f(0),0.,.74,1.);
  }
  let scale = 1000.*frequency/header.tile_size_mm;
  let tile = site.p*scale;
  let footprint = site.footprint*scale;
  let n = site.n;
  // Signed projections share the world-space tangent plane after blending.
  let sign_n = select(vec3f(-1),vec3f(1),n >= vec3f(0));
  let tangents = array(vec3f(0,0,-sign_n.x),vec3f(1,0,0),vec3f(sign_n.z,0,0));
  let bitangents = array(vec3f(0,1,0),vec3f(0,0,-sign_n.y),vec3f(0,1,0));
  let axes2 = n*n;
  let axes4 = axes2*axes2;
  let axes8 = axes4*axes4;
  let weights = axes8/dot(axes8,vec3f(1));
  var slope = vec3f(0);
  var mean_cosine = 0.;
  var roughness4 = 0.;
  var ao = 0.;
  var sum_w = 0.;
  for (var axis = 0u; axis < 3u; axis++) {
    let w = weights[axis];
    if w <= .00025 { continue; }
    let t = tangents[axis];
    let b = bitangents[axis];
    let uv = vec2f(dot(tile,t),dot(tile,b));
    let texel = pbr_pack_sample_untiled(uv,footprint);
    slope += w*(t*texel.normal.x+b*texel.normal.y)/max(texel.normal.z,.55);
    mean_cosine += w*length(texel.normal);
    roughness4 += w*texel.roughness4;
    ao += w*texel.c.g;
    sum_w += w;
  }
  slope /= sum_w;
  let mean_len = clamp(mean_cosine/sum_w,.001,1.);
  // Strength scales slope linearly and unresolved slope variance quadratically.
  let variance = 2.*(1.-mean_len)/mean_len;
  return StoneRelief(slope-n*dot(slope,n),variance,sqrt(sqrt(roughness4/sum_w)),ao/sum_w);
}

fn finish_stone(site: StoneSite, relief: StoneRelief, base: vec3f, rough: f32, strength: f32) -> StoneSurface {
  let roughness = clamp(rough+strength*(relief.roughness-.74),.32,.95);
  let filtered = bl_fold_roughness(roughness,relief.slope_variance*strength*strength,1.);
  let normal = normalize(site.n+strength*relief.slope);
  return StoneSurface(base,normal,min(filtered,.96),0.,.44,0.,0.,vec3f(0),mix(1.,relief.ao,strength*.26));
}

fn stone_grain(site: StoneSite, frequency: f32) -> f32 {
  return (grain3(site.p*frequency)-.5)*bl_octave_weight(frequency,site.footprint,1.);
}

fn basalt(site: StoneSite, relief: StoneRelief) -> StoneSurface {
  let slate = mix(vec3f(.109,.116,.133),vec3f(.137,.143,.166),site.tone);
  let warm_mineral = vec3f(.004,.001,-.002)*sin(dot(site.p,vec3f(2.7,4.1,-1.9)));
  let base = (slate+warm_mineral)*(1.+.15*site.wear+.014*stone_grain(site,57.));
  return finish_stone(site,relief,base,.78-.10*site.wear,.30);
}

fn granite(site: StoneSite, relief: StoneRelief) -> StoneSurface {
  let mineral = stone_grain(site,34.)+.45*stone_grain(site,63.);
  let stone = mix(vec3f(.158,.173,.187),vec3f(.225,.235,.243),site.tone);
  let growth = site.growth*mix(.61,1.,grain3(site.p*12.));
  let lichen = smoothstep(.54,.73,grain3(site.p*23.+vec3f(4,9,2)));
  let greens = mix(vec3f(.063,.085,.035),vec3f(.226,.270,.167),lichen);
  let base = mix(stone*(1.+.13*mineral+.07*site.wear),greens,growth);
  return finish_stone(site,relief,base,mix(.82,.92,growth),.34);
}

fn sandstone(site: StoneSite, relief: StoneRelief) -> StoneSurface {
  let p = site.p;
  let y = p.y+.027*sin(3.6*p.x+2.1*p.z)+.011*sin(9.4*p.x-4.1*p.z);
  let bed = .053*sin(29.*y+.75*sin(8.*y))+.027*sin(63.*y+.8);
  let fine = .010*sin(155.*y)*bl_wave_gain(vec2f(24.67*site.footprint,0),1.);
  let sand = mix(vec3f(.375,.266,.155),vec3f(.487,.364,.233),site.tone);
  let base = mix(sand*(1.+bed+fine),vec3f(.158,.081,.039),.50*site.cavity);
  return finish_stone(site,relief,base,.88+.035*site.cavity+.026*stone_grain(site,46.),.15);
}

fn bronze(site: StoneSite, relief: StoneRelief) -> StoneSurface {
  let oxide = smoothstep(.15,.77,site.cavity)*(1.-.55*site.wear);
  let metal = vec3f(.56,.36,.20)*(mix(.63,.93,site.tone)+.13*site.wear);
  let patina = mix(vec3f(.071,.124,.108),vec3f(.124,.175,.151),grain3(site.p*11.));
  var s = finish_stone(site,relief,mix(metal,patina,oxide),mix(.43-.07*site.wear,.85,oxide),.16);
  s.metal = (1.-oxide)*mix(.66,.86,max(site.wear,site.tone));
  s.specular = mix(.60,.40,oxide);
  return s;
}

fn jade(site: StoneSite, relief: StoneRelief) -> StoneSurface {
  let p = site.p;
  let fold = dot(p,vec3f(.71,.43,-.55))+.085*sin(6.*p.y-3.*p.z)+.021*sin(17.*p.x+8.*p.y);
  let seam = min(abs(fold-.52),abs(fold-1.04+.03*sin(7.*p.z)));
  let vein_width = max(.012,.85*site.footprint);
  let vein = (1.-smoothstep(.002,vein_width,seam))*.012/vein_width;
  let cloud = grain3(p*3.7)+.25*grain3(p*8.3)-.625;
  let green = mix(vec3f(.034,.085,.061),vec3f(.068,.135,.099),site.tone)+vec3f(.034,.071,.050)*cloud;
  let pale = vec3f(.147,.219,.170);
  var s = finish_stone(site,relief,mix(green,pale,.37*vein),.45-.035*site.wear,.095);
  s.specular = .38;
  s.scatter = site.thin_edge;
  return s;
}

fn obsidian(site: StoneSite, relief: StoneRelief) -> StoneSurface {
  let glass = mix(vec3f(.036,.043,.053),vec3f(.064,.072,.080),site.tone);
  let base = glass*(1.+.23*site.wear+.05*stone_grain(site,44.));
  var s = finish_stone(site,relief,base,.66-.16*site.wear,.20);
  s.specular = .57;
  // Cleavage elongates the GGX lobe along the carved edges.
  s.anisotropy = .31*site.wear;
  s.emission = vec3f(.43,.087,.013)*site.fire;
  return s;
}

fn stone_surface(site: StoneSite, preset: u32) -> StoneSurface {
  let relief = stone_relief(site,1.65);
  switch preset {
    case 1u: { return granite(site,relief); }
    case 2u: { return sandstone(site,relief); }
    case 3u: { return bronze(site,relief); }
    case 4u: { return jade(site,relief); }
    case 5u: { return obsidian(site,relief); }
    default: { return basalt(site,relief); }
  }
}

fn dais_surface(site: StoneSite, preset: u32) -> StoneSurface {
  let cut = site.cavity;
  let slate = mix(vec3f(.040,.058,.072),vec3f(.071,.094,.107),smoothstep(.32,.86,site.n.y));
  let dirt = vec3f(.018,.023,.025);
  var base = mix(slate,dirt,.82*cut);
  if preset == 1u {
    let lichen = smoothstep(.59,.78,grain3(site.p*18.));
    let moss = mix(vec3f(.056,.072,.033),vec3f(.143,.187,.105),lichen);
    base = mix(base,moss,site.growth);
  }
  if preset == 3u {
    base = mix(base,vec3f(.046,.103,.092),site.growth*.87);
  }
  return finish_stone(site,stone_relief(site,1.30),base,.73+.12*cut,.25);
}

fn stone_light(s: StoneSurface, n: vec3f, v: vec3f, sun: vec3f, direct: f32, ao: f32) -> vec3f {
  let frame_n = transpose(openpbr_frame(s.normal,vec3f(.96,.22,-.17)));
  let local_v = frame_n*normalize(v+s.normal*max(.08-dot(v,s.normal),0.));
  let local_l = frame_n*sun;
  let diffuse_color = s.albedo*(1.-s.metal);
  let f0 = mix(vec3f(.032),s.albedo,s.metal);
  let diffuse = eval_eon_diffuse(local_v,local_l,diffuse_color,.85);
  // Fold the studio key's angular width into the GGX axes so polished minerals
  // and bronze catch a soft box of light across their bevels.
  let alpha = s.roughness*s.roughness*vec2f(1.+s.anisotropy,1.-s.anisotropy);
  let key_width = sqrt(alpha*alpha+vec2f(.25*.25));
  let specular = eval_multiscatter_ggx(local_v,local_l,key_width,f0,vec3f(1))*s.specular;
  let horizon = smoothstep(-.035,.095,dot(n,sun));
  let key_tint = vec3f(4.57,3.84,3.18);
  let key = (diffuse+specular)*key_tint*(max(local_l.z,0.)*direct*horizon);
  let sky = mix(.25,1.,smoothstep(-.65,.85,n.y));
  let ambient = .69*mix(vec3f(.064,.054,.047),vec3f(.33,.46,.59),sky);
  let bounce = vec3f(.13,.107,.079)*smoothstep(-.42,.89,dot(n,vec3f(.23,-.45,.86)));

  let reflection = reflect(-v,s.normal);
  let soft_sky = smoothstep(-.48,.74,reflection.y);
  let reflector = smoothstep(.18,.87,dot(reflection,vec3f(-.13,.33,.935)));
  let room = mix(vec3f(.086,.063,.047),vec3f(.30,.40,.53),soft_sky)
           + vec3f(.29,.225,.157)*reflector;
  let fresnel = op_schlick(f0,mix(local_v.z,1.,.43*s.roughness));
  let facet_rim = vec3f(.032,.056,.086)*s.anisotropy*soft_sky;
  let reflected = room*fresnel*mix(.22,.86,s.metal)*s.specular+facet_rim;

  // Thin jade catches the back side of the key and cool skylight at grazing
  // angles. Thick masses stay dark and the wrap inherits the joint shadow.
  let grazing = (1.-saturate(dot(n,v)))*(1.-saturate(dot(n,v)));
  let transmit = smoothstep(-.65,.35,dot(n,sun))*.58+.26*sky;
  let scatter = vec3f(.072,.156,.069)*(grazing*transmit*s.scatter);
  return key*mix(.62,1.,ao)*s.micro_ao
       + (diffuse_color*(ambient+bounce)+reflected+scatter)*ao*s.micro_ao+s.emission;
}

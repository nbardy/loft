// Both the traced pieces and the stock VolField draw use the selected finish.
{{STONE_PBR}}
{{VOLUME}}

@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex fn vs_stone(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(p[i],0.,1.);
}

fn oct_decode(encoded: vec2f) -> vec3f {
  let oct = encoded*2.-1.;
  let z = 1.-abs(oct.x)-abs(oct.y);
  let xy = select(oct,(1.-abs(oct.yx))*select(vec2f(-1),vec2f(1),oct >= vec2f(0)),z < 0.);
  return normalize(vec3f(xy,z));
}

fn encode_transport(n: vec3f, cavity: f32, wear: f32) -> vec4f {
  let p = n/dot(abs(n),vec3f(1));
  let folded = (1.-abs(p.yx))*select(vec2f(-1),vec2f(1),p.xy>=vec2f(0));
  // The head pass owns RGB only. Two five-bit masks fit exactly in a
  // binary16 channel, so it carries the same bevel data as the slab pass.
  let masks = round(saturate(vec2f(cavity,wear))*31.);
  return vec4f(select(p.xy,folded,p.z<0.)*.5+.5,(32.*masks.x+masks.y)/1024.,1.);
}

fn traced_bevel(pixel: vec2i, id: u32, n: vec3f, footprint: f32) -> f32 {
  let offsets = array(vec2i(-1,0),vec2i(1,0),vec2i(0,-1),vec2i(0,1));
  let hi = vec2i(textureDimensions(vis_tex))-1;
  var turn = 0.;
  for (var i = 0u; i < 4u; i++) {
    let q = clamp(pixel+offsets[i],vec2i(0),hi);
    let neighbor = textureLoad(hdr_tex,q,0).rgb;
    // Trace IDs prevent the normal step across an occlusion from painting wear.
    if textureLoad(vis_tex,q,0).x == id && neighbor.z >= 1. {
      turn = max(turn,length(n-oct_decode(neighbor.xy)));
    }
  }
  return smoothstep(3.5,17.,turn/footprint);
}

fn granite_ledge(pixel: vec2i, hit: vec2u, ao: f32, footprint: f32) -> f32 {
  let offsets = array(vec2i(-1,0),vec2i(1,0),vec2i(0,-1),vec2i(0,1));
  let hi = vec2i(textureDimensions(vis_tex))-1;
  let stride = i32(clamp(round(.034/footprint),1.,6.));
  let depth = bitcast<f32>(hit.y);
  var shelter = 1.-ao;
  // Extend the deposit over the few centimeters of the same ledge next to a
  // sheltered sample. The depth check keeps it inside the joint at silhouettes.
  for (var i = 0u; i < 4u; i++) {
    let q = clamp(pixel+offsets[i]*stride,vec2i(0),hi);
    let near_hit = textureLoad(vis_tex,q,0).xy;
    let payload = textureLoad(hdr_tex,q,0).z;
    if near_hit.x == hit.x && abs(bitcast<f32>(near_hit.y)-depth) < .072 && payload >= 1. {
      let sample_ao = f32(((u32(payload)-1u) >> 3u) & 15u)/15.;
      shelter = max(shelter,.70*(1.-sample_ao));
    }
  }
  return smoothstep(.012,.110,shelter);
}

fn studio_finite(c: vec3f) -> bool {
  return all((bitcast<vec3u>(c) & vec3u(0x7f800000u)) != vec3u(0x7f800000u));
}

@fragment fn fs_traced_stone(@builtin(position) px: vec4f) -> @location(0) vec4f {
  let pixel = vec2i(px.xy);
  let hit = textureLoad(vis_tex,pixel,0).xy;
  if hit.x == 0xffffffffu { return vec4f(0); }
  let packed = textureLoad(hdr_tex,pixel,0).rgb;
  // Preserve audit visibility before decoding a possibly invalid payload.
  if !studio_finite(packed) { return vec4f(65504.,0.,65504.,1.); }
  if {{AOV_MODE}}u == 1u || packed.z < 1. { return vec4f(packed,1); }
  let payload = u32(packed.z)-1u;
  let tone = f32(payload & 7u)/7.;
  let ao = f32((payload >> 3u) & 15u)/15.;
  let direct = f32(payload >> 7u)/15.;
  let n = oct_decode(packed.xy);
  let ray = loft_ray(px.xy);
  let p = frame.eye.xyz+ray*bitcast<f32>(hit.y);
  let sun = normalize(frame.sun.xyz);
  let footprint = stone_footprint(p,n,-ray);
  let preset = u32(round(clamp({{PRESET}}(),0.,5.)));
  let joint_ao = mix(.13,1.,ao*ao*ao);
  let upward = smoothstep(.58,.74,n.y);
  if tone == 1. {
    let cuts = {{CUTS}}(p,p);
    let cut = 1.-smoothstep(.001,.041,cuts);
    if preset == 5u { return encode_transport(n,cut,0.); }
    let crack_floor = 1.-smoothstep(.003,.024,cuts);
    // Granite favors upward crack seats. Bronze also inhabits the front runes.
    let growth = crack_floor*select(upward,1.,preset == 3u);
    let site = StoneSite(p,n,footprint,tone,cut,0.,growth,0.,0.);
    return vec4f(stone_light(dais_surface(site,preset),n,-ray,sun,direct,joint_ao),1);
  }
  let cavity = 1.-smoothstep(.54,.95,ao);
  let wear = traced_bevel(pixel,hit.x,n,footprint)*(1.-.84*cavity);
  if preset == 5u { return encode_transport(n,cavity,wear); }
  let shoulder = smoothstep(2.23,2.49,p.y)*smoothstep(.58,.84,abs(p.x));
  var growth = 0.;
  if preset == 1u && shoulder*upward > 0. {
    growth = shoulder*upward*granite_ledge(pixel,hit,ao,footprint);
  }
  let knuckles = (1.-smoothstep(.18,.35,p.y))*smoothstep(.85,1.1,abs(p.x));
  let site = StoneSite(p,n,footprint,tone,cavity,wear,growth,wear*knuckles,0.);
  return vec4f(stone_light(stone_surface(site,preset),n,-ray,sun,direct,joint_ao),1);
}

fn ember_spill(p: vec3f, n: vec3f, center: vec3f) -> f32 {
  // Place the source near the luminous front of the eye, inside the socket.
  let to_eye = center+vec3f(0,0,.063)-p;
  let d2 = dot(to_eye,to_eye);
  let facing = saturate(dot(n,to_eye)*inverseSqrt(max(d2,1e-6)));
  let radius2 = .07*.07;
  let edge = 1.-smoothstep(.105,.205,sqrt(d2));
  return facing*edge*radius2/(radius2+d2);
}

fn forehead_cleft(p: vec3f, footprint: f32) -> f32 {
  // The same tilted chart as head_field's crown split.
  let local = p-vec3f(-.06,2.08,.73);
  let x = local.x+.067*local.y;
  let y = local.y-.067*local.x;
  let z = local.z-.085*local.x;
  let slit = abs(x+.19*y-.076);
  let width = max(.023,footprint);
  return (1.-smoothstep(.008,width,slit))*smoothstep(.32,.37,y)*smoothstep(.16,.26,z);
}

fn shade_head_stone(p: vec3f, n: vec3f, v: vec3f, sun: vec3f, geom: vec4f, d1: vec3f, occ: vec4f) -> vec3f {
  let left = {{EMBER_CENTER}}(0u);
  let right = {{EMBER_CENTER}}(1u);
  let footprint = stone_footprint(p,n,v);
  let cleft = forehead_cleft(p,footprint);
  let hollow = smoothstep(.05,.55,geom.z);
  let socket = (1.-smoothstep(.091,.168,min(distance(p,left),distance(p,right))))*smoothstep(.06,.29,geom.z);
  let cavity = max(hollow,max(.92*socket,cleft));
  let wear = smoothstep(4.,21.,geom.x)*(1.-.87*cavity);
  let lintel_and_nose = smoothstep(.88,1.12,p.z)*smoothstep(1.91,2.12,p.y);
  let thin_edge = max(.78*wear,geom.w)*lintel_and_nose*(1.-.6*cavity);
  let site = StoneSite(p,n,footprint,.64,cavity,wear,0.,thin_edge,0.);
  let preset = u32(round(clamp({{PRESET}}(),0.,5.)));
  if preset == 5u { return encode_transport(n,cavity,wear).rgb; }
  let stone = stone_surface(site,preset);
  let ao = mix(.13,1.,occ.x*occ.x)*(1.-.61*hollow);
  let lit = stone_light(stone,n,v,sun,min(occ.y,occ.z),ao);
  let spill = ember_spill(p,n,left)+ember_spill(p,n,right);
  // The hot socket walls also catch on oxidized metal and near-black glass.
  let response = .88*stone.albedo+vec3f(.032,.025,.011);
  let color = lit+response*vec3f(3.6,1.45,.27)*spill;
  // The stock volume draw clamps output to zero, so flag invalid HDR here.
  return select(vec3f(65504.,0.,65504.),color,studio_finite(color));
}

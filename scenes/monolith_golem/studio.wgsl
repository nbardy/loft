// The original studio's sculpt replay is now an explicit VolSculptOps upload.
// Here the traced pieces and the stock VolField draw share one stone material.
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

@fragment fn fs_traced_stone(@builtin(position) px: vec4f) -> @location(0) vec4f {
  let pixel = vec2i(px.xy);
  let hit = textureLoad(vis_tex,pixel,0).xy;
  if hit.x == 0xffffffffu { return vec4f(0); }
  let packed = textureLoad(hdr_tex,pixel,0).rgb;
  if {{AOV_MODE}}u == 1u || packed.z < 1. { return vec4f(packed,1); }
  // Keep any invalid trace payload visible to the HDR audit before integer decode.
  if !studio_finite(packed) { return vec4f(65504.,0.,65504.,1.); }
  let payload = u32(packed.z)-1u;
  let tone = f32(payload & 7u)/7.;
  let ao = f32((payload >> 3u) & 15u)/15.;
  let direct = f32(payload >> 7u)/15.;
  let n = oct_decode(packed.xy);
  let ray = loft_ray(px.xy);
  let p = frame.eye.xyz + ray*bitcast<f32>(hit.y);
  let joint_ao = mix(.10,1.,ao*ao*ao);
  if tone == 1. {
    let slate = .75*mix(vec3f(.085,.104,.120),vec3f(.127,.150,.161),smoothstep(.33,.86,n.y));
    let grime = 1.-smoothstep(.001,.036,{{CUTS}}(p,p));
    let base = slate*mix(vec3f(1),vec3f(.25,.31,.35),grime);
    let stone = stone_surface(p,n,-ray,base,1.,vec2f(.76,.87),.84,0.);
    return vec4f(stone_light(stone,n,-ray,normalize(frame.sun.xyz),direct,joint_ao),1);
  }
  let base = .80*vec3f(1.055,1.,.96)*mix(vec3f(.088,.110,.118),vec3f(.233,.224,.196),tone);
  let shoulder = smoothstep(.55,.98,abs(p.x));
  let back = 1.-smoothstep(-.36,.12,p.z);
  let upper_body = smoothstep(1.91,2.21,p.y)*max(shoulder,back);
  let ledge = smoothstep(.55,.83,n.y)*(1.-smoothstep(.72,.94,ao));
  let stone = stone_surface(p,n,-ray,base,1.,vec2f(.80,.92),.84,upper_body*ledge);
  return vec4f(stone_light(stone,n,-ray,normalize(frame.sun.xyz),direct,joint_ao),1);
}

fn studio_finite(c: vec3f) -> bool {
  return all((bitcast<vec3u>(c) & vec3u(0x7f800000u)) != vec3u(0x7f800000u));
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

fn shade_head_stone(p: vec3f, n: vec3f, v: vec3f, sun: vec3f, geom: vec4f, d1: vec3f, occ: vec4f) -> vec3f {
  let brow_wear = smoothstep(4.,24.,geom.x)*smoothstep(-.18,.69,n.y);
  let cavity = smoothstep(.05,.56,geom.z);
  let face = .80*mix(vec3f(.200,.189,.172),vec3f(.216,.201,.179),brow_wear*.30);
  let stone = stone_surface(p,n,v,face,1.25,vec2f(.74,.84),.67,0.);
  let ao = mix(.10,1.,occ.x*occ.x)*(1.-.65*cavity);
  let c = stone_light(stone,n,v,sun,min(occ.y,occ.z),ao);
  let spill = ember_spill(p,n,{{EMBER_CENTER}}(0u))+ember_spill(p,n,{{EMBER_CENTER}}(1u));
  let lit = c + stone.albedo*vec3f(3.6,1.45,.27)*spill;
  // The stock volume draw clamps its output to zero. Mark bad HDR upstream of it.
  return select(vec3f(65504.,0.,65504.),lit,studio_finite(lit));
}

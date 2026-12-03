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
  var base = mix(vec3f(.088,.110,.118),vec3f(.233,.224,.196),tone);
  var moss = 0.;
  if tone == 1. {
    base = mix(vec3f(.095,.104,.111),vec3f(.142,.151,.140),smoothstep(.33,.86,n.y));
    moss = (1.-smoothstep(.0,.065,{{CRACKS}}(p))) * smoothstep(.17,.75,n.y);
  } else {
    let shoulder = smoothstep(1.98,2.19,p.y)*(1.-smoothstep(2.57,2.76,p.y));
    let inner = smoothstep(.62,.86,abs(p.x))*(1.-smoothstep(1.10,1.32,abs(p.x)));
    moss = shoulder*inner*smoothstep(.11,.47,n.y)*smoothstep(.10,.58,-n.x*sign(p.x))
         * (1.-smoothstep(.58,.90,ao));
  }
  let stone = stone_surface(p,n,-ray,base,moss);
  return vec4f(stone_light(stone,n,-ray,normalize(frame.sun.xyz),direct,mix(.18,1.,ao*ao)),1);
}

fn studio_finite(c: vec3f) -> bool {
  return all((bitcast<vec3u>(c) & vec3u(0x7f800000u)) != vec3u(0x7f800000u));
}

fn shade_head_stone(p: vec3f, n: vec3f, v: vec3f, sun: vec3f, geom: vec4f, d1: vec3f, occ: vec4f) -> vec3f {
  let brow_wear = smoothstep(4.,24.,geom.x)*smoothstep(-.18,.69,n.y);
  let cavity = smoothstep(.05,.56,geom.z);
  let face = mix(vec3f(.201,.208,.194),vec3f(.233,.228,.206),brow_wear*.30);
  let stone = stone_surface(p,n,v,face,0.);
  let ao = occ.x*(1.-.53*cavity);
  let c = stone_light(stone,n,v,sun,min(occ.y,occ.z),ao);
  let eye = select(vec3f(-.296,2.131,1.107),vec3f(.179,2.165,1.147),p.x > -.058);
  let to_eye = eye-p;
  let light = exp(-110.*dot(to_eye,to_eye))*max(dot(n,to_eye/max(length(to_eye),.001)),0.);
  let lit = c + vec3f(.085,.029,.004)*light;
  // The stock volume draw clamps its output to zero. Mark bad HDR upstream of it.
  return select(vec3f(65504.,0.,65504.),lit,studio_finite(lit));
}

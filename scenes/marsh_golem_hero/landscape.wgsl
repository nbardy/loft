@group(2) @binding(0) var LocalLitHdr:texture_2d<f32>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@group(3) @binding(0) var shadow_tex:texture_depth_2d;
@group(3) @binding(1) var shadow_smp:sampler_comparison;
@vertex fn vs_land(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.0-1.0,0,1);
}
fn environment(id:u32) -> bool {
  return id==LOFT_EMPTY||id==0u||id==0x77760009u||id==0x7776000au||id==0x77760013u;
}
fn fen(p:vec3f,rd:vec3f) -> vec3f {
  let s=(p+vec3f(0,.21,0))/.12;
  let field={{FBM}}(vec3f(s.x*.82,.41,s.z*.93));
  let hummock={{NOISE}}(vec3f(s.x*3.6,1.4,s.z*3.6));
  let ripple={{NOISE}}(vec3f(s.x*5.7+.72*field,3.1,s.z*14.3));
  let cover=smoothstep(.34,.70,field*.69+.31*hummock);
  let grit={{NOISE}}(s*vec3f(99,20,86)+vec3f(1.5,0,8));
  let moss=vec3f(.092,.111,.067)*(.54+.77*grit);
  let water=mix(vec3f(.013,.025,.034),moss,cover)*(.67+.48*ripple);
  let light=frame.light_vp*vec4f(p+vec3f(0,.003,0),1);
  let uv=light.xy*vec2f(.5,-.5)+.5;
  let sh=textureSampleCompareLevel(shadow_tex,shadow_smp,uv,light.z-.00035);
  let dist=length(s.xz);
  let contact=mix(.54,1.0,smoothstep(2.70,4.0,dist));
  let shade=mix(.36+.64*sh,1.0,smoothstep(3.0,4.7,dist))*contact;
  let fog=smoothstep(3.1,18.0,dist);
  return mix(water*shade+vec3f(.008,.014,.020),vec3f(.084,.138,.163),.83*fog);
}
fn background(px:vec2i,vis:vec2u,rd:vec3f) -> vec3f {
  let eye=frame.eye.xyz;
  let limit=select(bitcast<f32>(vis.y),250.0,vis.x==LOFT_EMPTY);
  if rd.y<-.0001 && vis.x!=0x77760013u {
    let t=(-.2976-eye.y)/rd.y;
    if vis.x==0u || vis.x==0x77760009u || t<limit+.001 {
      return fen(eye+clamp(t,0.0,limit)*rd,rd);
    }
  }
  if vis.x==LOFT_EMPTY { return {{SKY}}(rd,frame.sun.xyz); }
  let d=bitcast<f32>(vis.y);
  let p=eye+d*rd; let q=(p+vec3f(0,.21,0))/.12;
  let haze=(.17+.40*smoothstep(6.2,21.0,length(q.xz)))*exp(-max(q.y-.46,0.0)*.98);
  return mix(textureLoad(LocalLitHdr,px,0).rgb,vec3f(.068,.121,.151),haze);
}
@fragment fn fs_land(@builtin(position) pos:vec4f) -> @location(0) vec4f {
  let px=vec2i(pos.xy); let hdr=textureLoad(LocalLitHdr,px,0);
  if {{AOV_MODE}}u!=0u { return hdr; }
  let vis=textureLoad(vis_tex,px,0).xy;
  if environment(vis.x) {return vec4f(background(px,vis,loft_ray(pos.xy)),1);}
  return hdr;
}

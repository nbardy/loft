{{SHADOW_PCF}}
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;
@vertex fn vs_resolve(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
fn tangent(p:vec3f,px:vec2i,axis:vec2i)->vec3f {
  let lim=vec2i(textureDimensions(vis_tex))-1;
  let a=clamp(px-axis,vec2i(0),lim); let b=clamp(px+axis,vec2i(0),lim);
  let ha=textureLoad(vis_tex,a,0).xy; let hb=textureLoad(vis_tex,b,0).xy;
  let da=p-(frame.eye.xyz+loft_ray(vec2f(a)+0.5)*bitcast<f32>(ha.y));
  let db=frame.eye.xyz+loft_ray(vec2f(b)+0.5)*bitcast<f32>(hb.y)-p;
  return select(db,da,ha.x!=LOFT_EMPTY && (hb.x==LOFT_EMPTY || dot(da,da)<dot(db,db)));
}
@fragment fn fs_resolve(@builtin(position) pos:vec4f)->@location(0) vec4f {
  let px=vec2i(pos.xy); let hit=textureLoad(vis_tex,px,0).xy; let c=textureLoad(hdr_tex,px,0);
  if hit.x==LOFT_EMPTY || {{SKIP}}u!=0u {return c;}
  let rd=loft_ray(pos.xy); let p=frame.eye.xyz+rd*bitcast<f32>(hit.y);
  let raw=cross(tangent(p,px,vec2i(1,0)),tangent(p,px,vec2i(0,1)));
  let normal=raw*inverseSqrt(max(dot(raw,raw),1e-24));
  let n=select(normal,-normal,dot(normal,rd)>0.0); let l=normalize(frame.sun.xyz);
  let sh=vol_shadow_map_pcf(p,n,l,0.00085,pos.xy,f32({{SOFT}}));
  let sky=vec3f(0.38,0.38,0.41)+vec3f(0.85,0.89,1.01)*max(dot(n,normalize(vec3f(0.22,0.69,0.69))),0.);
  let moon=vec3f(2.2,2.88,3.8)*max(dot(n,l),0.);
  return vec4f(c.rgb*(sky+moon*sh)/(sky+moon),c.a);
}

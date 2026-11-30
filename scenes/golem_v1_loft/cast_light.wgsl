{{SHADOW_PCF}}
@group(2) @binding(0) var vis_tex:texture_2d<u32>;

@vertex fn vs_sun(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  let p=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(p[i],0,1);
}

// Use the nearer compatible one-sided difference so an eyelid silhouette never
// borrows the normal of a spore or a distant piece of the plinth.
fn surface_tangent(px:vec2i,d:vec2i,id:u32,p:vec3f)->vec3f {
  let hi=vec2i(textureDimensions(vis_tex))-1;
  let a=clamp(px-d,vec2i(0),hi);
  let b=clamp(px+d,vec2i(0),hi);
  let l=textureLoad(vis_tex,a,0).xy;
  let r=textureLoad(vis_tex,b,0).xy;
  let dl=p-(frame.eye.xyz+loft_ray(vec2f(a)+0.5)*bitcast<f32>(l.y));
  let dr=(frame.eye.xyz+loft_ray(vec2f(b)+0.5)*bitcast<f32>(r.y))-p;
  if(l.x==id && (r.x!=id || dot(dl,dl)<dot(dr,dr))){return dl;}
  return select(vec3f(0),dr,r.x==id);
}
@fragment fn fs_sun(@builtin(position) pos:vec4f)->@location(0) vec4f {
  if({{AOV_MODE}}u!=0u){discard;}
  let px=vec2i(pos.xy);
  let hit=textureLoad(vis_tex,px,0).xy;
  if(hit.x==LOFT_EMPTY){discard;}
  let v=-loft_ray(pos.xy);
  let p=frame.eye.xyz-v*bitcast<f32>(hit.y);
  let lid=abs(p.x)<0.082 && p.y>0.105 && p.z>0.13;
  if(!lid && p.y> -0.211){discard;}
  let grad=cross(surface_tangent(px,vec2i(1,0),hit.x,p),surface_tangent(px,vec2i(0,1),hit.x,p));
  var n=v;
  if(dot(grad,grad)>1e-18){n=normalize(grad)*select(-1.0,1.0,dot(grad,v)>=0.0);}
  let sun=normalize(frame.sun.xyz);
  let sh=vol_shadow_map_pcf(p,n,sun,0.0,pos.xy,{{SOFTNESS}});
  let pigment=select(vec3f(0.047,0.059,0.062),{{ROCK}}(p,n),lid);
  let eye=p-vec3f(sign(p.x)*0.043,select(0.137,0.139,p.x>0.0),0.1725);
  let cornea=lid && abs(length(eye/vec3f(0.0185,0.0095,0.0105))-1.0)<0.042;
  let h=normalize(sun+v);
  let direct=(pigment*select(0.84,0.22,cornea)+vec3f(select(0.008,0.12,cornea)*pow(saturate(dot(n,h)),select(18.0,68.0,cornea))))*saturate(dot(n,sun));
  return vec4f(direct*{{SUN_COLOR}}()*sh,0);
}

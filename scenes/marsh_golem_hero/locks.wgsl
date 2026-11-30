{{SHADOW_PCF}}
{{FRONDS}}
struct Lock {a:vec4f,b:vec4f,c:vec4f,d:vec4f}
@group(1) @binding(0) var<storage,read> VolHairLocks:array<Lock>;
struct Fiber { @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
  @location(2) uv_width:vec3f, @location(3) @interpolate(flat) id:u32, @location(4) access:vec3f,@location(5) @interpolate(flat) pigment:vec3f, @location(6) tangent:vec3f }
@vertex fn vs_fiber(@builtin(vertex_index) i:u32) -> Fiber {
  let id=i/42u; let r=VolHairLocks[id];
  let quad=(i%42u)/6u; let corner=i%6u;
  let t=f32(quad+u32(corner>=4u||corner==2u))/7.0;
  let edge=select(-1.0,1.0,corner==1u||corner==2u||corner==4u);
  let s=3.0*t; let j=min(u32(s),2u); let f=s-f32(j);
  let keys=array<vec3f,6>(2.0*r.a.xyz-r.b.xyz,r.a.xyz,r.b.xyz,r.c.xyz,r.d.xyz,2.0*r.d.xyz-r.c.xyz);
  let p0=keys[j+1u]; let p1=keys[j+2u];
  let m0=.5*(p1-keys[j]); let m1=.5*(keys[j+3u]-p0);
  let tangent=normalize(p1-p0+vec3f(1e-6,0,0));
  let center=mix(p0,p1,f*f*(3.0-2.0*f))+f*(1.0-f)*(m0*(1.0-f)-m1*f);
  let packed=u32(r.a.w); let pigment=packed>>8u;
  let width=mix(f32(packed&255u)*(.12/640.0),r.b.w,t)*mix(.37,1.0,smoothstep(0.0,.22,t))*(1.0-smoothstep(.61,1.0,t));
  // Subpixel circular filaments retain their projected diameter as the camera orbits.
  let view=normalize(frame.eye.xyz-center);
  let side=normalize(cross(tangent,view)+vec3f(1e-7));
  let front=normalize(cross(side,tangent));
  let n=front*.62+side*(edge*.78);
  let p=center+side*(width*edge);
  let arc=length(r.b.xyz-r.a.xyz)+length(r.c.xyz-r.b.xyz)+length(r.d.xyz-r.c.xyz);
  return Fiber(frame.view_proj*vec4f(p,1),p,n,vec3f(edge*.5+.5,t,width/max(arc,.00001)),id,mix(unpack4x8unorm(u32(r.c.w)).rgb,unpack4x8unorm(u32(r.d.w)).rgb,t),vec3f(vec3u(pigment,pigment>>5u,pigment>>11u)&vec3u(31,63,31))/vec3f(31,63,31),tangent);
}
struct MossOut { @location(0) color:vec4f,@location(1) vis:vec2u }
@fragment fn fs_fiber(i:Fiber) -> MossOut {
  let view=normalize(frame.eye.xyz-i.p);
  let proxy=canopy_normal(i.p);
  let outward=normalize(i.n);
  // A lock presents its round cross-section to the camera. Classify its tissue
  // against the tract's outward side, independent of the billboard winding.
  let top=dot(outward,proxy)>=0.0;
  let n=select(-outward,outward,top);
  let tangent=normalize(i.tangent);
  let across=normalize(cross(tangent,n));
  let along=cross(n,across);
  let uv=i.uv_width.xy; let ratio=i.uv_width.z;
  let phase=leaf_vein_phase(uv,ratio);
  var tissue=leaf_blade(uv,ratio,fwidth(phase));
  tissue.z+=.13; // Cylindrical moss has a longer optical path than a blade.
  let seed=fract(f32(i.id)*.618034);
  var m=marsh_leaf_material(i.pigment,seed,uv.y);
  m.coat_weight_top*=.34;
  m.roughness_top+=.14;
  let s={{SURFACE}}(m,n,across,along,proxy,top,tissue,2.0*seed-1.0,view);
  let vis=vec2u(0x77780000u|i.id,bitcast<u32>(distance(i.p,frame.eye.xyz)));
  if {{AOV_MODE}}u==1u {return MossOut(vec4f(s.n_geom*.5+.5,1),vis);}
  return MossOut(vec4f(marsh_frond(s,i.p,view,i.clip.xy,i.access,1.0),1),vis);
}

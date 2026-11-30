{{SHADOW_PCF}}
{{FRONDS}}
struct Patch { a:vec4f,b:vec4f,c:vec4f,d:vec4f,across0:vec4f,across1:vec4f,color:vec4f }
@group(1) @binding(0) var<storage,read> MeshSheets:array<Patch>;
struct Blade {
  @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
  @location(2) across:vec3f, @location(3) along:vec3f, @location(4) uv:vec2f,
  @location(5) @interpolate(flat) id:u32, @location(6) access:vec4f,@location(7) @interpolate(flat) pigment:vec3f, @location(8) width_ratio:f32
}
fn safe_dir(v:vec3f, fallback:vec3f) -> vec3f {
  return select(fallback,v*inverseSqrt(max(dot(v,v),1e-16)),dot(v,v)>1e-16);
}
fn blade_vertex(i:u32) -> Blade {
  // Seven longitudinal stations and a folded central rib. Both passes use
  // precisely the same tapered and notched margins.
  let id=i/84u; let quad=(i%84u)/6u; let corner=i%6u;
  let u=0.5*f32(quad%2u+u32(corner==1u||corner==2u||corner==4u));
  let t=f32(quad/2u+u32(corner==2u||corner>=4u))/7.0;
  let x=2.0*u-1.0;
  let r=MeshSheets[id];
  let s=3.0*t; let section=min(u32(s),2u); let f=s-f32(section);
  let points=array<vec3f,6>(2.0*r.a.xyz-r.b.xyz,r.a.xyz,r.b.xyz,r.c.xyz,r.d.xyz,2.0*r.d.xyz-r.c.xyz);
  let p0=points[section+1u]; let p1=points[section+2u];
  let m0=0.5*(p1-points[section]); let m1=0.5*(points[section+3u]-p0);
  let center=mix(p0,p1,f*f*(3.0-2.0*f))+f*(1.0-f)*(m0*(1.0-f)-m1*f);
  let tangent=safe_dir(6.0*f*(1.0-f)*(p1-p0)+(1.0-f)*(1.0-3.0*f)*m0+f*(3.0*f-2.0)*m1,vec3f(0,-1,0));
  var width=mix(r.across0.xyz,r.across1.xyz,smoothstep(0.27,0.74,t));
  let collar=id>=6179u;
  if collar {
    let turn=(t-.48)*(1.1+1.2*r.across0.w)*select(-1.0,1.0,(id&1u)==1u);
    width=cos(turn)*width+sin(turn)*cross(tangent,width);
  }
  let across=safe_dir(width,vec3f(1,0,0));
  let n=safe_dir(cross(across,tangent),vec3f(0,1,0));
  let seed=r.across0.w;
  var taper=mix(0.10,1.0,smoothstep(0.0,0.26,t))*(1.0-smoothstep(0.61,1.0,t));
  if collar {taper=pow(max(0.0,sin(3.14159265*t)),.78)*(1.19-.42*t);}
  let notch=1.0-0.20*smoothstep(0.1,0.95,sin(t*31.0+seed*65.0+x*1.65))*smoothstep(0.3,0.74,t);
  let p=center+width*(x*taper*notch*1.10)+n*(length(width)*taper*(0.33-0.43*abs(x)));
  let blade_n=select(n,safe_dir(n+across*(.79*x*taper),n),collar);
  let pigment=u32(r.d.w);
  let tissue=vec3f(vec3u(pigment,pigment>>5u,pigment>>11u)&vec3u(31,63,31))/vec3f(31,63,31);
  let arc=length(r.b.xyz-r.a.xyz)+length(r.c.xyz-r.b.xyz)+length(r.d.xyz-r.c.xyz);
  return Blade(frame.view_proj*vec4f(p,1),p,blade_n,across,tangent,vec2f(u,t),id,vec4f(mix(r.color.xyz,vec3f(r.a.w,r.b.w,r.c.w),smoothstep(0.17,0.82,t)),r.color.w),tissue,length(width)*taper*notch*1.10/max(arc,.00001));
}
@vertex fn vs_leaf(@builtin(vertex_index) i:u32) -> Blade { return blade_vertex(i); }
@vertex fn vs_leaf_shadow(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return frame.light_vp*vec4f(blade_vertex(i).p,1);
}
@fragment fn fs_leaf_shadow() {}
struct Frag { @location(0) color:vec4f,@location(1) vis:vec2u }
// Approximate the finite wick's penumbra using the neighbouring collar laminae.
// Test the segment to the glass, so leaves beyond the emitter cast no shadow.
fn collar_visibility(p:vec3f,id:u32) -> f32 {
  let lamp=SceneLights[0].pos_rad.xyz;
  let ray=lamp-p;
  var vis=1.0;
  for(var k=6179u;k<6192u;k++) {
    if k==id || k==6179u || k==6187u {continue;}
    let r=MeshSheets[k]; let d=r.d.xyz-r.a.xyz;
    let along=normalize(d); let across=normalize(r.across0.xyz-along*dot(r.across0.xyz,along));
    let n=cross(across,along); let den=dot(ray,n);
    if abs(den)<.0001 {continue;}
    let center=.5*(r.b.xyz+r.c.xyz);
    let t=dot(center-p,n)/den;
    if t<=.025 || t>=.95 {continue;}
    let delta=p+t*ray-center;
    let w=length(r.across0.xyz); let softness=.12+.005*t/max(w,.001);
    let edge=length(vec2f(dot(delta,across)/w,dot(delta,along)/(.48*length(d))));
    vis*=mix(.22,1.0,smoothstep(1.0-softness,1.0+softness,edge));
  }
  return vis;
}
@fragment fn fs_leaf(i:Blade,@builtin(front_facing) front:bool) -> Frag {
  let view=normalize(frame.eye.xyz-i.p);
  let along=normalize(i.along);
  let across=normalize(i.across-along*dot(i.across,along));
  let n=normalize(i.n);
  let seed=fract(f32(i.id)*.618034+.31);
  let phase=leaf_vein_phase(i.uv,i.width_ratio);
  let tissue=leaf_blade(i.uv,i.width_ratio,fwidth(phase));
  var m=marsh_leaf_material(i.pigment,seed,i.uv.y);
  let cover=i.access.w>.001;
  m.albedo_top*=select(vec3f(1),vec3f(.85,.94,.76),cover);
  let cells=.5+.5*sin(i.uv.y*27.0+3.1*sin(8.0*i.uv.x+15.0*seed))*sin(13.0*i.uv.x+2.6*sin(12.0*i.uv.y));
  m.trans_tint*=mix(vec3f(.88,.91,.85),vec3f(1,.99,.96),cells);
  m.roughness_top+=.055*(cells-.5);
  let proxy=canopy_normal(i.p);
  var visibility=1.0;
  if i.id>=6179u {visibility=collar_visibility(i.p,i.id);}
  let s={{SURFACE}}(m,n,across,along,select(-proxy,proxy,dot(proxy,n)>=0.0),front,tissue,2.0*seed-1.0,view);
  let id=vec2u(0x777a0000u|i.id,bitcast<u32>(distance(i.p,frame.eye.xyz)));
  if {{AOV_MODE}}u==1u {return Frag(vec4f(s.n_geom*.5+.5,1),id);}
  return Frag(vec4f(marsh_frond(s,i.p,view,i.clip.xy,i.access.xyz,visibility),1),id);
}

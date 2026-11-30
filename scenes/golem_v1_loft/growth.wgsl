{{FOLIAGE}}
{{NAP}}
{{TUFTS}}
{{SHADOW_PCF}}
struct Lock { a:vec4f, b:vec4f, c:vec4f, d:vec4f }
struct Shoot { anchor:vec4f, axis:vec4f }
@group(1) @binding(0) var<storage,read> VolHairLocks:array<Lock>;
@group(1) @binding(1) var<storage,read> Shoots:array<Shoot>;
struct Vertex {
  @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
  @location(2) tangent:vec3f, @location(3) uv:vec2f, @location(4) vary:vec2f,
  @location(5) @interpolate(flat) id:u32
}
const FIBER_VERTS=128u*64u*8u*3u*6u;
const FORK_VERTS=128u*6u*10u*6u*6u;
fn hsh(x:u32)->f32 {
  var n=x*747796405u+2891336453u;
  n=((n>>((n>>28u)+4u))^n)*277803737u;
  return f32((n>>22u)^n)*2.3283064e-10;
}
fn unit(a:vec3f,b:vec3f)->vec3f {return select(b,a*inverseSqrt(max(1e-16,dot(a,a))),dot(a,a)>1e-13);}
fn project(p:vec3f)->vec4f {return frame.view_proj*vec4f(p,1);}
struct GuideFrame {
  p:vec3f, tangent:vec3f, across:vec3f, normal:vec3f
}
fn curve_tangent(l:Lock, t:f32, wave:vec3f) -> vec3f {
  let u=1.0-t;
  let v=3.0*(u*u*(l.b.xyz-l.a.xyz)+2.0*u*t*(l.c.xyz-l.b.xyz)+t*t*(l.d.xyz-l.c.xyz));
  let phase=6.283185*t;
  let dw=4.0*((u-t)*sin(phase)+6.283185*u*t*cos(phase));
  return unit(v+wave*dw,vec3f(0,-1,0));
}
fn guide_frame(l:Lock,t:f32)->GuideFrame {
  let u=clamp(t,0.0,1.0);
  var tangent=unit(l.b.xyz-l.a.xyz,vec3f(0,-1,0));
  let fallback=select(vec3f(1,0,0),vec3f(0,0,1),abs(tangent.x)>0.85);
  var across=unit(cross(tangent,l.a.xyz),normalize(cross(tangent,fallback)));
  let wave=l.c.w*across;
  // Rotate the cross section along the same guide as the main Bishop clump.
  // Reprojecting the initial width alone flips fibers on steep shoulder turns.
  for(var j=1u;j<=5u;j++){
    let next=curve_tangent(l,u*f32(j)*0.2,wave);
    let k=cross(tangent,next);
    let bend=cross(k,across);
    let c=dot(tangent,next);
    if(c > -0.9999){across+=bend+cross(k,bend)/(1.0+c);}
    across=unit(across-next*dot(across,next),across);
    tangent=next;
  }
  let ab=mix(l.a.xyz,l.b.xyz,u);
  let bc=mix(l.b.xyz,l.c.xyz,u);
  let cd=mix(l.c.xyz,l.d.xyz,u);
  let center=mix(mix(ab,bc,u),mix(bc,cd,u),u)+wave*(4.0*u*(1.0-u)*sin(6.283185*u));
  let extension=max(t-1.0,0.0)*length(l.d.xyz-l.a.xyz);
  return GuideFrame(center+tangent*extension,tangent,across,cross(across,tangent));
}
fn fiber(i:u32)->Vertex {
  let strand=i/144u; let lock_id=strand/64u; let lane=strand%64u;
  let l=VolHairLocks[lock_id];
  let bed=TuftBeds[lock_id];
  if(l.a.w<=0.0 || (bed.root.w<=0.0 && lane>=24u)){
    return Vertex(vec4f(0,0,2,1),vec3f(0),vec3f(0,1,0),vec3f(1,0,0),vec2f(0),vec2f(0),lock_id);
  }
  let end=(i%6u==2u || i%6u>=4u);
  let s=f32(i%144u/18u+select(0u,1u,end))/8.0;
  let j=select(0u,1u,i%6u==1u || i%6u==2u || i%6u==4u);
  let phi=f32(i%18u/6u+j)*2.0943951;
  let seed=select(lock_id*24u+lane,strand,bed.root.w>0.0)*523u+41u;
  let a=hsh(seed)*6.28318;
  if(bed.root.w>0.0){
    let curl=hsh(seed+2u);
    let start=mix(0.012,0.52,hsh(seed+1u));
    let end_t=mix(start+0.25,1.08,curl);
    let t=mix(start,end_t,s);
    let front=select(1.0,-1.0,lane%5u==0u);
    let stripe=(f32(lane)+0.75*hsh(seed+7u))/64.0;
    let angle=front*acos(clamp(2.0*fract(stripe+0.13*bed.root.w)-1.0,-1.0,1.0))
              +0.17*sin(5.1*t+3.0*a)+0.12*t*sin(a);
    let f=fan_point(l.a,l.b,l.c,l.d,bed,t,angle);
    let normal=f.n;
    let across=tuft_unit(cross(f.axis,normal),f.width);
    let large=lane%4u==0u;
    let loose=lane%7u==1u;
    let arch=sin(3.141593*s);
    let point=smoothstep(0.47,1.0,s);
    let width=select(mix(0.00044,0.00105,curl),mix(0.0016,0.0035,curl),large)*(0.48+0.52*arch)*(1.0-0.96*point);
    let ht=width*select(0.72,0.48,large);
    let lift=select(ht*(-0.58+0.82*arch)+0.00018,0.00036+0.0030*point,loose);
    let fan=select(0.0,0.0038*(2.0*curl-1.0)*point,loose);
    let center=f.p+normal*lift+across*fan-vec3f(0,select(0.0,0.0032,loose)*point,0);
    let n=tuft_unit(across*(ht*cos(phi+1.570796))+normal*(width*sin(phi+1.570796)),normal);
    let p=center+across*(width*cos(phi+1.570796))+normal*(ht*sin(phi+1.570796));
    return Vertex(project(p),p,n,f.axis,vec2f(-1.0,t),vec2f(hsh(seed+4u),l.d.w),lock_id);
  }
  let t=mix(0.06+0.18*hsh(seed+1u),0.72+0.41*hsh(seed+2u),s);
  let f=guide_frame(l,t);
  let spread=(0.59+0.55*smoothstep(0.0,0.15,t))*(1.0-0.82*smoothstep(0.57,1.14,t));
  let curl=a+0.6*sin(s*5.0+a)*s;
  let offset=spread*(f.across*cos(curl)*l.a.w+f.normal*sin(curl)*l.b.w);
  let axis=f.across*cos(phi)+f.normal*sin(phi);
  let rad=mix(0.00043,0.00112,hsh(seed+3u))*(1.0-0.95*smoothstep(0.47,1.0,s));
  let p=f.p+offset+rad*axis;
  var clip=project(p);
  if(l.a.w<=0.0){clip=vec4f(0,0,2,1);}
  return Vertex(clip,p,axis,f.tangent,vec2f(-1.0,s),vec2f(hsh(seed+4u),l.d.w),lock_id);
}

// Each split starts inside its parent fan, rises through one side and ends at
// its own station. The broad root is a continuous mass at thumbnail distance.
fn fork(i:u32)->Vertex {
  let strand=i/360u;
  let id=strand/6u;
  let branch=strand%6u;
  let l=VolHairLocks[id];
  let bed=TuftBeds[id];
  if(l.a.w<=0.0 || bed.root.w<=0.0 || branch>=u32(bed.tip.w)){
    return Vertex(vec4f(0,0,2,1),vec3f(0),vec3f(0,1,0),vec3f(1,0,0),vec2f(0),vec2f(0),id);
  }
  let corner=i%6u;
  let station=i%360u/36u+select(0u,1u,corner==2u || corner>=4u);
  let side=i%36u/6u+select(0u,1u,corner==1u || corner==2u || corner==4u);
  let s=f32(station)*0.1;
  let phi=f32(side)*1.04719755;
  let seed=strand*751u+73u;
  let hand=select(-1.0,1.0,(branch+id)%2u==0u);
  let start=0.24+0.30*hsh(seed);
  let finish=mix(0.66,1.12,hsh(seed+4u));
  let t=mix(start,finish,s);
  let anchor_angle=acos(hand*(0.25+0.47*hsh(seed+2u)))+0.10*sin(3.8*t+f32(id));
  let f=fan_point(l.a,l.b,l.c,l.d,bed,t,anchor_angle);
  let part=smoothstep(0.18,0.92,s);
  let lateral=hand*l.a.w*(0.22+0.39*hsh(seed+3u))*part;
  let drop=vec3f(0,-1,0)*s*s*l.a.w*(0.16+0.28*hsh(seed+5u));
  let center=f.p+f.width*lateral+f.up*(l.b.w*(-0.55+(0.75+0.22*hsh(seed+1u))*part))+drop;
  let width=l.a.w*(0.18+0.16*hsh(seed+6u));
  let depth=width*(0.38+0.20*hsh(seed+8u));
  let sec=tuft_section(s,phi,width,depth,hsh(seed+9u));
  let delta=tuft_section(s,phi+0.018,width,depth,hsh(seed+9u))-tuft_section(s,phi-0.018,width,depth,hsh(seed+9u));
  let n=tuft_unit(cross(f.axis,f.width*delta.x+f.up*delta.y),f.up);
  let p=center+f.width*sec.x+f.up*sec.y;
  return Vertex(project(p),p,n,f.axis,vec2f(f32(side)/6.0,t),vec2f(0.28+0.50*hsh(seed+9u),l.d.w),id);
}
fn moss(i:u32)->Vertex {
  let idx=i/30u;let shoot=Shoots[idx];
  let end=(i%6u==2u || i%6u>=4u);let t=f32(i%30u/6u+select(0u,1u,end))/5.0;
  let side=select(-1.0,1.0,i%6u==1u || i%6u==2u || i%6u==4u);
  let up=vec3f(0,1,0);let forward=vec3f(shoot.axis.x,0,shoot.axis.y);let across=vec3f(-forward.z,0,forward.x);
  let h=shoot.anchor.w;
  let tangent=normalize(up*(0.95-0.8*t)+forward*(0.25+1.3*t));
  let n=normalize(cross(tangent,across));
  let width=(0.06+0.105*shoot.axis.w)*h*(0.09+sin(3.14159*t)*0.94);
  let p=shoot.anchor.xyz+h*(up*(0.95*t-0.4*t*t)+forward*(0.25*t+0.65*t*t))+across*side*width;
  var clip=project(p);
  if(shoot.anchor.y< -1.0){clip=vec4f(0,0,2,1);}
  return Vertex(clip,p,n,tangent,vec2f(0.5+0.5*side,t),shoot.axis.zw,0x10000u+idx);
}
{{FELT}}

@vertex fn vs_growth(@builtin(vertex_index)i:u32)->Vertex {
  if(i<FIBER_VERTS){return fiber(i);}
  if(i<FIBER_VERTS+FORK_VERTS){return fork(i-FIBER_VERTS);}
  if(i<1548288u){return moss(i-FIBER_VERTS-FORK_VERTS);}
  return felt_vertex(i-1548288u);
}
@fragment fn fs_shadow(){}
struct Frag { @location(0) color:vec4f, @location(1) vis:vec2u }
@fragment fn fs_growth(v:Vertex,@builtin(front_facing) front:bool)->Frag {
  let sun=normalize(frame.sun.xyz);let view=normalize(frame.eye.xyz-v.p);
  let tangent=normalize(v.tangent);let n=normalize(v.n);
  let is_felt=v.id>=0x20000u;
  let is_leaf=v.id>=0x10000u && !is_felt;
  let normal=select(n,-n,is_leaf && !front);
  let footprint=fwidth(leaf_vein_phase(v.uv,0.13));
  let nap=fibre_relief(6.283185*v.uv.x,v.uv.y,v.vary.x)*select(0.0,1.0,v.uv.x>=0.0 && !is_leaf);
  let shadow=vol_shadow_map_pcf(v.p,normal,sun,0.0,v.clip.xy,4.4);
  let key={{SUN_COLOR}}()*shadow;
  var color=vec3f(0);
  if(is_felt){
    color=felt_light(v,n,sun,key);
  }else if(is_leaf){
    var mat={{MATERIAL}}();
    let tip=smoothstep(0.24,1.0,v.uv.y);
    let moss=mix(vec3f(0.043,0.079,0.026),vec3f(0.130,0.164,0.055),v.vary.x);
    mat.albedo_top=moss*(0.80+0.34*tip);
    mat.albedo_bottom=mat.albedo_top*vec3f(0.87,0.99,0.76);
    mat.trans_tint=vec3f(0.24,0.34,0.073);
    mat.roughness_top=0.79;
    mat.roughness_bottom=0.83;
    mat.coat_weight_top=0.028;
    mat.translucency=0.27;
    let blade=leaf_blade(v.uv,0.13,footprint);
    let tissue={{SURFACE}}(mat,n,normalize(cross(tangent,n)),tangent,normalize(vec3f(n.x,1.8,n.z)),front,blade,v.vary.x-0.5,view);
    let sky=vec3f(0.090,0.133,0.133);
    let irradiance={{DIRECT}}(tissue,view,sun,key)+{{IBL}}(tissue,sky,vec3f(0.071,0.063,0.039),0.63+0.23*tip);
    color=irradiance*(0.68+0.30*tip);
  }else{
    let t=v.uv.y;
    let seed=v.vary.x;
    let mid=mix(vec3f(0.100,0.068,0.040),vec3f(0.210,0.165,0.108),seed);
    let dry=smoothstep(0.43+0.22*seed,1.0,t);
    let pigment=mix(mix(vec3f(0.062,0.045,0.032),mid,smoothstep(0.05,0.39,t)),vec3f(0.231,0.213,0.125),dry*0.71)*v.vary.y;
    let combed=normalize(n+cross(tangent,n)*0.28*nap.y);
    let wrap=max(0.0,(0.20+dot(combed,sun))/1.20);
    let h=normalize(sun+view);
    let th=dot(normalize(tangent+0.12*n),h);
    let wide=pow(max(1.0-th*th,0.001),10.0);
    color=pigment*(0.97+0.22*nap.x)*(vec3f(0.28,0.37,0.44)*(0.64+0.28*n.y)+key*wrap*(1.0+0.36*wide));

  }
  let mode={{VIEW_KIND}}();
  if(mode>=1.0 && mode<5.0 && !is_leaf){color=tuft_curvature(mode,v.p,n,sun);}
  if({{AOV_MODE}}u==1u){color=0.5*normal+0.5;}
  let vis=select(0x77780000u | v.id,0x777b0000u | (v.id&0xffffu),is_leaf);
  return Frag(vec4f(color,1),vec2u(select(vis,0x77780000u | (128u+(v.id&0xffffu)),is_felt),bitcast<u32>(length(frame.eye.xyz-v.p))));
}

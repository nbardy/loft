@group(1) @binding(0) var<storage,read> MarshAir:array<vec2f>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@vertex fn vs_mist(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.0-1.0,0,1);
}
fn air(p:vec3f) -> vec2f {
  let q=(p+vec3f(0,.21,0))/.12;
  let g=clamp((q-vec3f(-4.5,-.92,-4.5))*vec3f(79.0/9.0,39.0/4.42,79.0/9.0),vec3f(0),vec3f(79,39,79));
  let cell=min(vec3u(g),vec3u(78,38,78)); let t=g-vec3f(cell); let i=dot(cell,vec3u(1,80,3200));
  let a=mix(mix(MarshAir[i].xy,MarshAir[i+1u].xy,t.x),mix(MarshAir[i+80u].xy,MarshAir[i+81u].xy,t.x),t.y);
  let b=mix(mix(MarshAir[i+3200u].xy,MarshAir[i+3201u].xy,t.x),mix(MarshAir[i+3280u].xy,MarshAir[i+3281u].xy,t.x),t.y);
  return mix(a,b,t.z);
}
fn hg(c:f32,g:f32) -> f32 {
  let h=1.0+g*g-2.0*g*clamp(c,-1.0,1.0);
  return (1.0-g*g)/(12.56637*h*sqrt(h));
}
fn environment(id:u32) -> bool {
  return id==LOFT_EMPTY||id==0u||id==0x77760009u||id==0x7776000au||id==0x77760013u;
}
@fragment fn fs_mist(@builtin(position) pos:vec4f) -> @location(0) vec4f {
  if {{AOV_MODE}}u!=0u { return vec4f(0,0,0,1); }
  let px=min(vec2i(pos.xy)*2+1,vec2i(frame.size.xy)-1);
  let vis=textureLoad(vis_tex,px,0).xy; let eye=frame.eye.xyz; let rd=loft_ray(vec2f(px)+.5);
  var end=select(bitcast<f32>(vis.y),200.0,vis.x==LOFT_EMPTY);
  if environment(vis.x) && rd.y<-.0001 {end=min(end,(-.2976-eye.y)/rd.y);}
  let lo=vec3f(-.540,-.3204,-.54); let hi=vec3f(.540,.210,.54);
  let inv=1.0/select(sign(rd)*max(abs(rd),vec3f(1e-6)),vec3f(1e-6),rd==vec3f(0));
  let t0=(lo-eye)*inv; let t1=(hi-eye)*inv;
  let front=min(t0,t1); let back=max(t0,t1);
  let a=max(0.0,max(front.x,max(front.y,front.z)));
  let b=min(end,min(back.x,min(back.y,back.z)));
  if b<=a {return vec4f(0,0,0,1);}
  let lamp=vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}));
  let moon=normalize(vec3f(.86,.58,-.33));
  let cool=vec3f(.036,.065,.088)+vec3f(1.32,2.41,3.06)*hg(dot(rd,moon),.36)*.70;
  let ds=(b-a)/28.0;
  let ji=fract(52.9829189*fract(dot(pos.xy,vec2f(.06711056,.00583715))));
  var tr=1.0; var scattering=vec3f(0);
  for(var i=0u;i<28u;i++) {
    let p=eye+rd*(a+(f32(i)+ji)*ds); let med=air(p);
    let opacity=1.0-exp(-med.x*ds);
    let w=normalize(lamp-p);
    let amber=vec3f(3.25,.98,.136)*hg(dot(rd,w),.63)*med.y/max(.0001,med.x);
    scattering+=tr*opacity*(cool+amber); tr*=1.0-opacity;
  }
  return vec4f(scattering,tr);
}

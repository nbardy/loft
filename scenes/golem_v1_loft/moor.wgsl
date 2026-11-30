{{SHADOW_PCF}}
@group(1) @binding(0) var<storage,read> VolField:array<f32>;

@vertex fn vs_water(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  let corners=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(corners[i],0,1);
}
fn field_at(p:vec3f)->f32 {
  let g=clamp((p+0.35)*(128.0/0.7)-0.5,vec3f(0),vec3f(126.999));
  let v=vec3u(g);
  let f=fract(g);
  let a=v.x+128u*v.y+16384u*v.z;
  let z0=mix(mix(VolField[a],VolField[a+1u],f.x),mix(VolField[a+128u],VolField[a+129u],f.x),f.y);
  let z1=mix(mix(VolField[a+16384u],VolField[a+16385u],f.x),mix(VolField[a+16512u],VolField[a+16513u],f.x),f.y);
  return mix(z0,z1,f.z);
}
// Limit secondary rays to the actual live sculpt. The penumbra widens as its
// image moves away from the bank in the rippled water.
fn reflection_visibility(ro:vec3f,rd:vec3f)->f32 {
  let inv=1.0/select(rd,vec3f(0.00001),abs(rd)<vec3f(0.00001));
  let a=(-vec3f(0.345)-ro)*inv;
  let b=(vec3f(0.345)-ro)*inv;
  let lo=min(a,b);
  let hi=max(a,b);
  var t=max(0.003,max(lo.x,max(lo.y,lo.z)));
  let end=min(0.84,min(hi.x,min(hi.y,hi.z)));
  var visibility=1.0;
  for(var i=0u;i<28u && t<end;i++){
    let d=field_at(ro+rd*t);
    visibility=min(visibility,clamp(d/max(0.0019,0.042*t),0.0,1.0));
    if(d<0.001){break;}
    t+=clamp(d*0.83,0.002,0.065);
  }
  return visibility;
}
struct WaterHit { @location(0) color:vec4f,@location(1) id:vec2u,@builtin(frag_depth) depth:f32 }
@fragment fn fs_water(@builtin(position) pos:vec4f)->WaterHit {
  if({{AOV_MODE}}u!=0u){discard;}
  let ro=frame.eye.xyz;
  let rd=loft_ray(pos.xy);
  if(rd.y>=-0.0001){discard;}
  let t=(-0.251-ro.y)/rd.y;
  if(t<=0.0 || t>=3.5){discard;}
  let surface=ro+t*rd;
  let x=surface.x;
  let z=surface.z;
  let a=93.0*z+5.4*sin(6.2*x)+sin(12.0*x+8.0*z);
  let b=43.0*z+43.0*x+3.1*sin(9.0*x-4.2*z);
  let h=0.00027*sin(a)+0.00016*sin(b);
  let dist=t+h/rd.y;
  let p=ro+dist*rd;
  let n=normalize(vec3f(-0.00027*cos(a)*(33.48*cos(6.2*x)+12.0*cos(12.0*x+8.0*z))-0.00016*cos(b)*(43.0+27.9*cos(9.0*x-4.2*z)),1,
                         -0.00027*cos(a)*(93.0+8.0*cos(12.0*x+8.0*z))-0.00016*cos(b)*(43.0-13.02*cos(9.0*x-4.2*z))));
  let reflected=reflect(rd,n);
  let sun=normalize(frame.sun.xyz);
  let sh=vol_shadow_map_pcf(p,n,sun,0.0,pos.xy,{{SOFTNESS}});
  let open=reflection_visibility(p+n*0.0015,reflected);
  let fresnel=0.034+0.87*pow(1.0-saturate(dot(-rd,n)),5.0);
  let bed=vec3f(0.031,0.043,0.043)*(0.79+0.21*sh);
  let sky={{SKY}}(reflected,sun);
  let mirror=mix(vec3f(0.030,0.039,0.043),sky,open);
  let water=mix(bed,mirror,0.20+0.58*fresnel);
  let far=smoothstep(0.8,3.45,dist);
  // At the distant edge the fog integrator receives the same radiance and
  // optical path as a sky ray. This avoids a hard band where the water ends.
  let downstream={{SKY}}(rd,sun);
  let color=mix(water,downstream,far);
  let clip=frame.view_proj*vec4f(p,1);
  return WaterHit(vec4f(color,1),vec2u(0x777c0000u,bitcast<u32>(dist)),saturate(clip.z/clip.w));
}

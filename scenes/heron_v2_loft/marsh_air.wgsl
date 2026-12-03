{{SHADOW_PCF}}
struct AirLight { pos_rad:vec4f,end_type:vec4f,col_pow:vec4f,cfg:vec4f }
@group(1) @binding(0) var<storage,read> SceneLights:array<AirLight>;
@group(2) @binding(0) var hdr_tex:texture_2d<f32>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@vertex fn vs_air(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
fn moon_open(p:vec3f)->f32 {
  let c=frame.light_vp*vec4f(p,1); let uv=c.xy*vec2f(.5,-.5)+.5;
  if any(uv<vec2f(0)) || any(uv>vec2f(1)) || c.z<0. || c.z>1. {return 1.;}
  return textureSampleCompareLevel(shadow_tex,shadow_smp,uv,c.z);
}
@fragment fn fs_air(@builtin(position) pos:vec4f)->@location(0) vec4f {
  let px=vec2i(pos.xy); let src=textureLoad(hdr_tex,px,0); if {{SKIP}}u!=0u {return src;}
  let hit=textureLoad(vis_tex,px,0).xy; let rd=loft_ray(pos.xy); let sun=normalize(frame.sun.xyz);
  let sky={{SKY}}(rd,sun); let eye=frame.eye.xyz; let look={{LOOK}}();
  var z=5.; var base=sky;
  if hit.x!=LOFT_EMPTY {z=bitcast<f32>(hit.y);base=src.rgb;}
  let aerial=1.-exp(-1.15*look.z*max(0.,z-1.32));
  base=mix(base,sky,aerial);
  // Integrate both empty rays and floor hits to the same distance in the same medium.
  let end=min(5.,z); let step=end/22.; var trans=1.; var scatter=vec3f(0);
  let lamp=SceneLights[0].pos_rad.xyz;
  let jitter=fract(52.9829189*fract(dot(pos.xy,vec2f(.06711056,.00583715))));
  for(var i=0u;i<22u;i++){
    let p=eye+rd*(f32(i)+jitter)*step; if p.y>-.065 {continue;}
    let wind=vec3f(.032*frame.eye.w,0,.012*frame.eye.w);
    let bank={{NOISE}}((p-wind)*vec3f(4.3,8.7,3.7));
    let height=1.-smoothstep(-.366,-.238+.102*bank,p.y);
    let density=look.z*2.65*height*smoothstep(.19,.82,bank)*smoothstep(.14,.26,distance(p,lamp));
    let opacity=1.-exp(-step*density);
    let lobe=.70+.50*pow(max(dot(rd,sun),0.),3.);
    let fog=sky*.64+vec3f(.022,.047,.065)*lobe*(.48+.52*moon_open(p));
    let r=distance(p,lamp); let ember=vec3f(.00120,.00047,.00010)/(r*r+.004);
    scatter+=trans*opacity*(fog+ember); trans*=1.-opacity;
  }
  let hdr=base*trans+scatter;
  let peak=max(hdr.r,max(hdr.g,hdr.b));
  // Reserve display headroom for the flame and the metal reflecting it, preserving hue ratios.
  let over=max(0.,peak-.64);
  let shoulder=min(peak,.64)+over/(1.+over/1.25);
  return vec4f(hdr*(shoulder/max(peak,1e-8)),1);
}

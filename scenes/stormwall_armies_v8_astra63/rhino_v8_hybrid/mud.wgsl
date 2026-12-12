{{SHADOW_PCF}}
@vertex fn vs_mud(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
  let tri=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(tri[i],0,1);
}
struct MudHit { @location(0) color:vec4f, @location(1) vis:vec2u, @builtin(frag_depth) depth:f32 }
fn earth_height(xz:vec2f)->f32 {
  let x=xz.x; let z=xz.y;
  return -0.026+0.010*sin(x*2.3+sin(z*3.1))+0.006*sin(4.9*z+x*1.1);
}
// Foot coordinates use the same local frame, stance stagger and scale as the limbs.
fn foot_chart(p:vec2f)->vec2f {
  let shift=select(-0.18,0.18,p.y>0);
  let center=select(-1.143-shift,0.752+shift,p.x>0);
  return vec2f(p.x-center,abs(p.y)-0.52);
}
fn soil_load(p:vec2f)->vec2f {
  let u=foot_chart(p);
  if abs(u.x)>0.68 || abs(u.y)>0.47 {return vec2f(0);}

  let phase=13.1*p.x-21.7*p.y;
  let broken=0.018*sin(phase)+0.012*sin(1.96*phase+u.x*24.0);
  let wall=length((u-vec2f(0.05,0))/vec2f(0.31,0.238))-1.0+broken*3.1;
  let bank=1.0-smoothstep(0.0,0.56,abs(wall-0.035));
  let toe=smoothstep(-0.24,0.22,u.x);
  let relief=bank*(0.029+0.026*toe+0.69*broken+0.030*({{FBM}}(vec3f(p*21,3))-0.5))-0.038*(1.0-smoothstep(-0.68,0.04,wall));
  return vec2f(relief,bank*(0.68+0.32*toe));
}
fn loaded_height(p:vec2f)->f32 {
  // The sole bears on compacted earth inside the raised track rim.
  let sole = length((foot_chart(p)-vec2f(0.062,0))/vec2f(0.267,0.224));
  let clod={{FBM}}(vec3f(p*14,0.4))-0.5;
  return mix(0.010,earth_height(p)+soil_load(p).x+0.026*clod,smoothstep(0.87,1.17,sole));
}
@fragment fn fs_mud(@builtin(position) pos:vec4f)->MudHit {
  let ro=frame.eye.xyz; let rd=loft_ray(pos.xy);
  if rd.y>=-0.012 {discard;}
  var dist=(-0.026-ro.y)/rd.y;
  for(var i=0;i<3;i++){dist=(earth_height((ro+rd*dist).xz)-ro.y)/rd.y;}
  if dist<0.0 || dist>95.0 {discard;}
  // At this eye height the first face of the bank can hide the far wall.
  // Traverse the contact slab front to back and refine the first crossing.
  let flat=(ro+rd*dist).xz;
  let nearby=abs(flat.x)<7.7 && abs(flat.y)<5.5;
  if nearby {
    var prev=max(0.0,(0.18-ro.y)/rd.y);
    let bottom=(-0.106-ro.y)/rd.y;
    let step=(bottom-prev)/44.0;
    for(var j=0;j<44;j++){
      let test=prev+step;
      let sample_p=ro+rd*test;
      if sample_p.y<=loaded_height(sample_p.xz) {
        var lo=prev; var hi=test;
        for(var b=0;b<6;b++){
          let mid=(lo+hi)*0.5; let m=ro+rd*mid;
          if m.y>loaded_height(m.xz){lo=mid;}else{hi=mid;}
        }
        dist=hi; break;
      }
      prev=test;
    }
  }
  let p=ro+rd*dist;
  let warp={{FBM}}(p*0.79);
  let grit={{FBM}}(p*vec3f(12.0,4.0,17.0));
  let loam={{FBM}}(p*vec3f(1.9,1.1,2.4));
  let track=abs(0.82*p.x+0.47*p.z+0.26*sin(0.85*p.z)+0.49*warp-0.73);
  let water=(1.0-smoothstep(0.11,0.32,track)) * smoothstep(0.26,0.59,loam);
  let fp=max(length(dpdx(p)),length(dpdy(p)));
  let slope={{TILT}}(p,vec3f(0,1,0),vec3f(12,5,17),2.2)*(1.0-water)*(1.0-smoothstep(0.022,0.075,fp));
  let nx=(loaded_height(p.xz+vec2f(0.01,0))-loaded_height(p.xz-vec2f(0.01,0)))*50.0;
  let nz=(loaded_height(p.xz+vec2f(0,0.01))-loaded_height(p.xz-vec2f(0,0.01)))*50.0;
  let keep=1.0-smoothstep(0.003,0.018,fp);
  let sand=mix(0.5,{{FBM}}(p*83.0),keep);
  let gravel={{TILT}}(p,vec3f(0,1,0),vec3f(65,38,72),4.1)*keep;
  let n=normalize(vec3f(-nx,1,-nz)+slope+gravel);
  let sun=normalize(frame.sun.xyz);
  let shade=vol_shadow_map_pcf(p,n,sun,0.0035,pos.xy,2.50);
  let pigment=mix(vec3f(0.054,0.041,0.032),vec3f(0.161,0.117,0.081),0.42*loam+0.58*grit)*(0.32+1.32*sand+0.49*smoothstep(0.62,0.79,grit+0.48*(sand-0.5)));
  let bank=soil_load(p.xz).y;
  let pressed=mix(pigment,pigment*vec3f(0.65,0.58,0.53),bank);
  let soil=pressed*(vec3f(0.145,0.177,0.222)+vec3f(1.37,1.08,0.85)*shade*max(dot(n,sun),0.0));
  let sky={{SKY}}(reflect(rd,n),sun);
  let fresnel=0.025+0.75*pow(1.0-saturate(dot(-rd,n)),5.0);
  let wet=mix(soil*0.50,sky,0.19*fresnel);
  let dry_wet=mix(soil,wet,water);
  var rgb=dry_wet;
  if {{AOV_MODE}}u!=0u {rgb=n*0.5+0.5;}
  let clip=frame.view_proj*vec4f(p,1);
  // Fog and GTAO consume hit distance in metres in the second visibility word.
  return MudHit(vec4f(rgb,1),vec2u(0x777c0000u,bitcast<u32>(dist)),saturate(clip.z/clip.w));
}

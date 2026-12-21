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
  let center=select(-0.998-shift,0.752+shift,p.x>0);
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
  let relief=bank*(0.037+0.034*toe+0.5*broken)-0.038*(1.0-smoothstep(-0.68,0.04,wall));
  return vec2f(relief,bank*(0.68+0.32*toe));
}
fn loaded_height(p:vec2f)->f32 {
  // The sole bears on compacted earth inside the raised track rim.
  let sole = length((foot_chart(p)-vec2f(0.062,0))/vec2f(0.267,0.224));
  return mix(0.010,earth_height(p)+soil_load(p).x,smoothstep(1.0,1.32,sole));
}
// Intersect wind-bent sedge on oblique world planes. The row spacing is
// independent of the camera. Empty rows cost only a height and clump test.
fn tuft_hash(p:vec2f)->f32 {
  var q=fract(p.xyx*vec3f(0.1031,0.1030,0.0973));
  q+=dot(q,q.yzx+33.33);
  return fract((q.x+q.y)*q.z);
}
fn sedge(ro:vec3f,rd:vec3f,soil_t:f32,axis:vec2f)->vec3f {
  let rate=dot(rd.xz,axis);
  if abs(rate)<0.16 || soil_t>19.0 {return vec3f(soil_t,0,0);}
  let start=(0.16-ro.y)/rd.y;
  let row=dot(ro.xz+rd.xz*start,axis)*19.0;
  for(var j=0;j<32;j++){
    let plane=floor(row*sign(rate))+1.0+f32(j);
    let t=start+(plane-row*sign(rate))/(19.0*abs(rate));
    if t>=soil_t {break;}
    let q=ro+t*rd;
    let y=q.y-earth_height(q.xz);
    let u=dot(q.xz,vec2f(axis.y,-axis.x));
    let seed=tuft_hash(vec2f(floor(7.0*u),plane));
    if y<=0.0 || y>0.14*seed {continue;}
    let lane=abs(0.82*q.x+0.47*q.z+0.26*sin(0.85*q.z)-0.48);
    let cover=smoothstep(0.42,0.70,{{FBM}}(vec3f(q.x*1.4,7,q.z*1.4))+0.13*seed)*smoothstep(0.34,0.94,lane);
    // A denominator floor by itself grows bright stubble on bare mud.
    if cover<0.09 {continue;}
    let h=y/max(0.002,0.14*seed*cover);
    if h>1.0 || length(foot_chart(q.xz))<0.44 {continue;}
    let blade=(u+0.032*h*h+0.018*h*(seed-0.5))*113.0;
    let dry=tuft_hash(vec2f(floor(blade),plane));
    if abs(fract(blade)-0.5)<0.37-0.24*h && h<0.42+0.58*dry {
      return vec3f(t,h,dry);
    }
  }
  return vec3f(soil_t,0,0);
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
  let first=sedge(ro,rd,dist,vec2f(0.6,0.8));
  let second=sedge(ro,rd,first.x,vec2f(-0.8,0.6));
  let grass=select(first,second,second.x<first.x);
  let tuft=grass.x<dist;
  dist=grass.x;
  let p=ro+rd*dist;
  let warp={{FBM}}(p*0.79);
  let grit={{FBM}}(p*vec3f(12.0,4.0,17.0));
  let loam={{FBM}}(p*vec3f(1.9,1.1,2.4));
  let track=abs(0.82*p.x+0.47*p.z+0.26*sin(0.85*p.z)+0.49*warp-0.73);
  let water=(1.0-smoothstep(0.16,0.47,track)) * smoothstep(0.29,0.54,loam+0.13*(grit-0.5));
  let fp=max(length(dpdx(p)),length(dpdy(p)));
  let slope={{TILT}}(p,vec3f(0,1,0),vec3f(12,5,17),2.2)*(1.0-water)*(1.0-smoothstep(0.022,0.075,fp));
  let nx=(loaded_height(p.xz+vec2f(0.01,0))-loaded_height(p.xz-vec2f(0.01,0)))*50.0;
  let nz=(loaded_height(p.xz+vec2f(0,0.01))-loaded_height(p.xz-vec2f(0,0.01)))*50.0;
  let n=normalize(vec3f(-nx,1,-nz)+slope);
  let sun=normalize(frame.sun.xyz);
  let shade=vol_shadow_map_pcf(p,n,sun,0.0035,pos.xy,2.50);
  let pigment=mix(vec3f(0.054,0.041,0.032),vec3f(0.161,0.117,0.081),0.78*loam+0.22*grit);
  let bank=soil_load(p.xz).y;
  let pressed=mix(pigment,pigment*vec3f(0.65,0.58,0.53),bank);
  let soil=pressed*(vec3f(0.145,0.177,0.222)+vec3f(1.13,0.79,0.52)*shade*max(dot(n,sun),0.0));
  let sky={{SKY}}(reflect(rd,n),sun);
  let fresnel=0.025+0.75*pow(1.0-saturate(dot(-rd,n)),5.0);
  let wet=mix(soil*0.50,sky,0.77*fresnel*shade);
  let dry_wet=mix(soil,wet,water);
  var rgb=dry_wet;
  if tuft {
    let straw=mix(vec3f(0.039,0.047,0.021),vec3f(0.247,0.166,0.064),grass.z*grass.z);
    let leaves=straw*(0.28+grass.y)*(vec3f(0.16,0.22,0.29)+shade*vec3f(0.94,0.83,0.52));
    rgb=mix(leaves,soil,smoothstep(6.0,17.0,dist));
  }
  if {{AOV_MODE}}u!=0u {rgb=n*0.5+0.5;}
  let clip=frame.view_proj*vec4f(p,1);
  // Fog and GTAO consume hit distance in metres in the second visibility word.
  return MudHit(vec4f(rgb,1),vec2u(0x777c0000u,bitcast<u32>(dist)),saturate(clip.z/clip.w));
}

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
fn foot_chart(p:vec2f,siege:bool)->vec2f {
  let k=select(1.0,1.31,siege);
  let d=(p-select(vec2f(-2.35,0.60),vec2f(2.55,-0.55),siege))/k;
  let x=select(d.x,-d.x,siege);
  let station=0.80*x+0.60*d.y;
  let across=-0.60*x+0.80*d.y;
  let stagger=select(-0.13,0.13,across>0.0);
  let center=select(-0.96-stagger,0.79+stagger,station>0.0);
  return vec2f(station-center-select(0.0,{{STRIDE}}(station,across),siege),abs(across)-0.52);
}
fn soil_load(p:vec2f,siege:bool)->vec2f {
  let u=foot_chart(p,siege);
  if abs(u.x)>0.68 || abs(u.y)>0.47 {return vec2f(0);}
  let k=select(1.0,1.31,siege);
  let phase=13.1*p.x-21.7*p.y;
  let broken=0.018*sin(phase)+0.012*sin(1.96*phase+u.x*24.0);
  let wall=length((u-vec2f(0.05,0))/vec2f(0.31,0.238))-1.0+broken*3.1;
  let bank=1.0-smoothstep(0.0,0.56,abs(wall-0.035));
  let toe=smoothstep(-0.24,0.22,u.x);
  let relief=bank*(0.047+broken)*(1.0-0.82*toe)-0.038*(1.0-smoothstep(-0.68,0.04,wall));
  return vec2f(k*relief,bank*(0.68+0.32*toe));
}
fn loaded_height(p:vec2f)->f32 {
  return earth_height(p)+soil_load(p,false).x+soil_load(p,true).x;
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
  let n=normalize(vec3f(-nx,1,-nz)+slope);
  let sun=normalize(frame.sun.xyz);
  let shade=vol_shadow_map_pcf(p,n,sun,0.008,pos.xy,3.2);
  let pigment=mix(vec3f(0.053,0.036,0.026),vec3f(0.189,0.129,0.078),0.78*loam+0.22*grit);
  let bank=soil_load(p.xz,false).y+soil_load(p.xz,true).y;
  let pressed=mix(pigment,pigment*vec3f(0.65,0.58,0.53),bank);
  let soil=pressed*(vec3f(0.23,0.26,0.30)+vec3f(1.15,0.88,0.65)*shade*max(dot(n,sun),0.0));
  let sky={{SKY}}(reflect(rd,n),sun);
  let fresnel=0.025+0.75*pow(1.0-saturate(dot(-rd,n)),5.0);
  let wet=mix(soil*0.50,sky,0.22*fresnel);
  let dry_wet=mix(soil,wet,water);
  let distant=smoothstep(25.0,86.0,dist);
  var rgb=mix(dry_wet,{{SKY}}(rd,sun),distant*0.93);
  if {{AOV_MODE}}u!=0u {rgb=n*0.5+0.5;}
  let clip=frame.view_proj*vec4f(p,1);
  // Fog and GTAO consume hit distance in metres in the second visibility word.
  return MudHit(vec4f(rgb,1),vec2u(0x777c0000u,bitcast<u32>(dist)),saturate(clip.z/clip.w));
}

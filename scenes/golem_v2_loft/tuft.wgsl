{{HAIR}}
// Use projected fibre scattering, which stays finite when a light grazes the ribbon.
fn strand_light(axis:vec3f,n:vec3f,v:vec3f,l:vec3f,t:f32,seed:f32)->vec3f {
  let z=tuft_unit(n-axis*dot(axis,n),tuft_unit(cross(axis,vec3f(1,0,0)),vec3f(0,1,0)));
  let local=transpose(mat3x3f(axis,cross(z,axis),z));
  let absorption=hair_sigma_from_melanin(mix(.64,.17,t),.31+.20*seed);
  let fibre=HairParams(absorption,.26+.09*seed,.34,1.55,.052,mix(-.72,.72,seed));
  return hair_scattering(fibre,local*v,local*l);
}
struct TuftBed { root:vec4f, tip:vec4f }
@group(1) @binding(2) var<storage,read> TuftBeds:array<TuftBed>;
struct TuftFrame { p:vec3f,t:vec3f,width:vec3f,up:vec3f }
fn tuft_unit(v:vec3f,fallback:vec3f)->vec3f {
  return select(fallback,v*inverseSqrt(max(1e-14,dot(v,v))),dot(v,v)>1e-12);
}
fn tuft_derivative(a:vec3f,b:vec3f,c:vec3f,d:vec3f,t:f32)->vec3f {
  let u=1.0-t;
  return u*u*(b-a)+2.0*u*t*(c-b)+t*t*(d-c);
}
fn tuft_frame(a:vec3f,b:vec3f,c:vec3f,d:vec3f,t:f32,bed:TuftBed)->TuftFrame {
  let s=saturate(t);
  let u=1.0-s;
  var axis=tuft_unit(b-a,vec3f(0,-1,0));
  let fallback=select(vec3f(1,0,0),vec3f(0,0,1),abs(axis.x)>0.8);
  var width=tuft_unit(cross(axis,bed.root.xyz),normalize(cross(axis,fallback)));
  for(var j=1u;j<=4u;j++){
    let next=tuft_unit(tuft_derivative(a,b,c,d,s*f32(j)*0.25),axis);
    let k=cross(axis,next);
    let bend=cross(k,width);
    width=tuft_unit(width+bend+cross(k,bend)/max(0.05,1.0+dot(axis,next)),width);
    width=tuft_unit(width-next*dot(width,next),width);
    axis=next;
  }
  let end_width=tuft_unit(cross(axis,bed.tip.xyz),width);
  let aligned=select(-end_width,end_width,dot(end_width,width)>0.0);
  width=tuft_unit(mix(width,aligned,0.72*smoothstep(0.1,0.89,s)),width);
  let up=normalize(cross(width,axis));
  let p=u*u*u*a+3.0*u*u*s*b+3.0*u*s*s*c+s*s*s*d;
  return TuftFrame(p+max(t-1.0,0.0)*axis*length(d-a),axis,width,up);
}
// A compressed oval broadens into a folded fan. Unequal taper on the two
// edges breaks up the silhouette, while the scallops continue onto its back.
fn tuft_section(t:f32,angle:f32,width:f32,depth:f32,seed:f32)->vec2f {
  let q=cos(angle);
  let side=sin(angle);
  let hand=select(-1.0,1.0,seed>0.5);
  let skew=0.14*hand*sin(3.141593*t);
  let top=0.45+0.55*smoothstep(0.0,0.27,t);
  let shoulder=0.35+0.16*seed+0.12*hand*q;
  let taper=max(0.001,(1.0-smoothstep(shoulder,1.0,t)));
  let rx=width*top*pow(taper,0.64)*(1.0-0.08*t);
  let ry=depth*(0.55+0.45*sin(3.141593*t))*(1.0-0.997*smoothstep(0.37,0.99,t));
  let flute=cos(q*(7.6+1.7*seed)+1.2*sin(5.0*t+3.0*seed)+1.7*seed);
  let felt=(0.81+0.25*flute+0.13*cos(2.0*q+3.8*t))*side;
  return vec2f((q+skew)*rx,(felt+0.28*q*q-0.17*hand*q)*ry);
}
fn tuft_point(f:TuftFrame,section:vec2f)->vec3f{
  return f.p+f.width*section.x+f.up*section.y;
}
// Across a fan, different meridians end at different positions along the
// guide. The two faces meet along this torn edge with no detached tip shells.
fn tuft_end(q:f32,seed:f32)->f32 {
  let mid=0.39*(seed-0.5);
  let main=1.0-0.89*abs(q-mid);
  let left=0.78+0.10*seed-1.14*abs(q+0.63);
  let right=0.88-0.14*seed-1.37*abs(q-0.72);
  return max(0.53,max(main,max(left,right)));
}
fn fan_section(t:f32,angle:f32,w:f32,h:f32,seed:f32)->vec2f {
  let body=tuft_section(t,angle,w,h,seed);
  return vec2f(body.x+0.41*w*cos(angle)*smoothstep(0.45,0.97,t),
               body.y*(1.0-smoothstep(0.94,1.0,t)));
}
struct FanPoint { p:vec3f,n:vec3f,axis:vec3f,width:vec3f,up:vec3f }
fn fan_point(a:vec4f,b:vec4f,c:vec4f,d:vec4f,bed:TuftBed,time:f32,phi:f32)->FanPoint {
  let t=clamp(time,0.0,1.0);
  let seed=bed.root.w;
  let fringe=smoothstep(0.17,1.0,t);
  let end=tuft_end(cos(phi),seed);
  let u=t+(end-1.0)*fringe;
  let f=tuft_frame(a.xyz,b.xyz,c.xyz,d.xyz,u,bed);
  let sec=fan_section(t,phi,a.w,b.w,seed);
  let p=tuft_point(f,sec);
  let dp=0.018;
  let width_change=fan_section(t,phi+dp,a.w,b.w,seed)-fan_section(t,phi-dp,a.w,b.w,seed);
  let length_change=(tuft_end(cos(phi+dp),seed)-tuft_end(cos(phi-dp),seed))*fringe;
  let velocity=3.0*tuft_derivative(a.xyz,b.xyz,c.xyz,d.xyz,u);
  let circum=f.width*width_change.x+f.up*width_change.y+velocity*length_change;
  let h=clamp((t-0.17)/0.83,0.0,1.0);
  let speed=1.0+(end-1.0)*6.0*h*(1.0-h)/0.83;
  let ds=0.002;
  let taper=(fan_section(min(t+ds,1.0),phi,a.w,b.w,seed)-fan_section(max(t-ds,0.0),phi,a.w,b.w,seed))/(2.0*ds);
  let tangent=tuft_unit(velocity*speed+f.width*taper.x+f.up*taper.y,f.t);
  let normal=tuft_unit(cross(tangent,circum),f.up);
  return FanPoint(p+tangent*max(time-1.0,0.0)*length(d.xyz-a.xyz),normal,tangent,f.width,f.up);
}
// The second fundamental form measured from the projected 3D patch gives
// mean curvature in inverse metres and the direction of greatest curvature.
fn tuft_curvature(mode:f32,p:vec3f,n:vec3f,sun:vec3f)->vec3f {
  let x=dpdx(p);
  let y=dpdy(p);
  let dx=dpdx(n);
  let dy=dpdy(n);
  let lx=max(length(x),1e-7);
  let e1=x/lx;
  let skew=dot(y,e1);
  let ortho=y-e1*skew;
  let ly=max(length(ortho),1e-7);
  let e2=ortho/ly;
  let dn1=dx/lx;
  let dn2=(dy-dn1*skew)/ly;
  let aa=dot(dn1,e1);
  let bb=0.5*(dot(dn1,e2)+dot(dn2,e1));
  let cc=dot(dn2,e2);
  let low=vec3f(0.21);
  let lit=0.63+0.37*saturate(dot(n,sun));
  let mean=clamp((aa+cc)*0.011,-25.0,25.0);
  if(mode<3.0){
    let tint=select(vec3f(0.037,0.30,0.78),vec3f(0.95,0.45,0.067),mean>=0.0);
    return mix(low,tint,abs(mean)/(1.0+abs(mean)))*lit;
  }
  let phi=0.5*atan2(2.0*bb,aa-cc+1.0e-7);
  let d1=e1*cos(phi)+e2*sin(phi);
  let axes=d1*d1;
  let color=axes.x*vec3f(0.88,0.23,0.075)+axes.y*vec3f(0.06,0.49,0.54)+axes.z*vec3f(0.28,0.15,0.70);
  return mix(low,color,smoothstep(2.0,16.0,length(vec2f(0.5*(aa-cc),bb))))*lit;
}

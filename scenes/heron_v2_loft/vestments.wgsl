{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{CLOTH}}
{{PLUM_STUDY}}
{{WOVEN}}
{{HAIR}}
{{GLINTS}}
{{SHADOW_PCF}}

const TAUC: f32 = 6.28318531;
const PIC: f32 = 3.14159265;

fn safe_unit(p: vec3f, fallback: vec3f) -> vec3f {
  return select(fallback, p*inverseSqrt(max(dot(p,p),1e-28)),dot(p,p)>1e-27);
}

fn head_world(p: vec3f) -> vec3f {
  return vec3f(-0.022,0.219,0.042) + vec3f(0.88295*p.x-0.46947*p.z,p.y,0.46947*p.x+0.88295*p.z);
}

{{MANTLE}}
{{PLUMAGE}}

// Two nested shoulder capes with their own pointed hems.
fn cape(u: f32, v: f32, upper: bool) -> vec3f {
  let a = mix(0.115,TAUC-0.115,u);
  let s=sin(a); let c=cos(a);
  let fall=select(0.084,0.047,upper);
  let flare=select(0.091,0.083,upper);
  let t=sin(v*1.5708);
  let ripple=(0.004+0.004*v)*sin(10.0*a+0.9*sin(3.0*a)+2.2*v);
  let tooth=pow(0.5+0.5*cos(13.0*a+0.65*sin(a*4.0)),1.5);
  let rx=0.038+flare*t+ripple;
  let rz=0.030+0.039*t+ripple;
  return vec3f(s*rx,0.118+select(0.0,0.009,upper)-fall*v*(1.12-0.30*c-0.14*s)-0.009*tooth*v*v,
               c*rz-0.012-0.016*v*(1.0-c));
}
fn stole(u: f32, v: f32) -> vec3f {
  let k=2.*u-1.;let taper=1.-smoothstep(.83,1.,v)*.41;
  let angle=-.032-.24*v+.066*sin(v*PIC)+k*(.174+.043*sin(v*PIC))*taper;
  let across=(angle+.94)/(TAUC-.24);
  let sv=min(1.,.05+.95*v);
  let face=mantle(across,sv);
  let n=cloth_normal(vec2f(across,sv));
  let bridge=max(0.,max(mantle(across,max(0.,sv-.075)).z,mantle(across,min(1.,sv+.075)).z)-face.z);
  let pendant=smoothstep(.91,1.,v)*(.018+.026*(1.-abs(k)));
  let scarf=face+n*(.0026+.0013*cos(k*2.7))+vec3f(.0005,-pendant,.85*bridge+.006*smoothstep(.68,1.,v));
  let pin=vec3f(.004+k*.013,.090,.069+.002*cos(k*3.));
  return mix(pin,scarf,smoothstep(0.,.12,v));
}

// The cloth runs from the almost closed nape to an irregular, forward-peaked opening.
fn cowl(u: f32, v: f32) -> vec3f {
  let a=u*TAUC; let s=sin(a); let c=cos(a);
  let scale=0.17+0.92*sin(v*1.90);
  let brow=max(c,0.0);
  let gutter=0.0052*sin(6.0*a+3.8*v)*smoothstep(0.15,0.5,v);
  let rx=0.053*scale+gutter;
  let ry=0.051*scale+gutter;
  let z=-0.092+0.105*v+pow(v,3.0)*(0.026*brow*brow-0.022*(1.0-c)*0.5);
  return head_world(vec3f(s*rx,c*ry+0.004+0.015*pow(brow,6.0)*v*v-0.015*(1.0-v),z));
}

// A narrow tang rises from the socket and flares into a forged heel. The crescent sweeps
// outward and aft, away from the skull, and its distal bevel tapers to a falling hook.
// The four handles share one plane; its normal faces the three-quarter camera.
const BLADE_A: vec3f = vec3f(0.1989,0.3100,-0.0892);
const BLADE_B: vec3f = vec3f(0.2413,0.3620,-0.1316);
const BLADE_C: vec3f = vec3f(0.3368,0.3880,-0.2271);
const BLADE_D: vec3f = vec3f(0.3601,0.2580,-0.2504);
fn blade_curve(v: f32) -> vec3f {
  let a=BLADE_A; let b=BLADE_B; let c=BLADE_C; let d=BLADE_D;
  return mix(mix(mix(a,b,v),mix(b,c,v),v),mix(mix(b,c,v),mix(c,d,v),v),v);
}
fn blade(u:f32,v:f32)->vec3f {
  let t=safe_unit(blade_curve(v+.0008)-blade_curve(v-.0008),vec3f(0,1,0));
  let plane=safe_unit(cross(BLADE_B-BLADE_A,BLADE_D-BLADE_A),vec3f(.7071,0,.7071));
  // The edge (k=+1) always faces the concave side of the crescent.
  let width_dir=safe_unit(cross(t,plane*select(-1.,1.,plane.x>0.)),vec3f(0,-1,0)); let face=normalize(cross(t,width_dir));
  let angle=u*TAUC; let k=cos(angle); let side=sin(angle);
  let heel=.47+.53*smoothstep(.008,.155,v);
  let breadth=heel*(.015+.0165*sin(PIC*pow(v,.64)))*pow(max(0.,1.-v),.79)+.00013;
  let spine=.55+.45*smoothstep(-.96,-.46,k);
  let grind=1.-.94*smoothstep(.30,.99,k);
  let gauge=(.0045*(1.-v)+.0001)*spine*grind;
  let flank=side*inverseSqrt(side*side+.025);
  return blade_curve(v)+width_dir*breadth*(k+.035)+face*gauge*flank;
}
fn gorget(u: f32, v: f32, layer: f32) -> vec3f {
  let a=u*TAUC; let s=sin(a); let c=cos(a);
  let shift=0.004*layer;
  let rx=0.039+0.015*v-shift;
  let rz=0.031+0.012*v-shift*0.6;
  return vec3f(-0.006+s*rx,0.130+0.010*layer-0.012*v-0.016*v*max(c,0.0),-0.029+c*rz);
}

// The seven crown plumes retain their own compact silhouette.
fn crest_vane(id:u32,u:f32,v:f32)->vec3f {
  let seed=fract(sin(f32(id)*78.233+1.43)*43758.5453);
  var root:vec3f;var control:vec3f;var tip:vec3f;var width:f32;var guide:vec3f;
  let plume=f32(id-57u);
  let flip=select(-1.0,1.0,id%2u==0u);
  let d=floor(plume/2.0);
  root=head_world(vec3f(flip*(0.009+0.009*d),0.046-0.007*d,-0.025-0.006*d));
  control=head_world(vec3f(flip*(0.024+0.013*d),0.087+0.010*d,-0.078-0.012*d));
  tip=head_world(vec3f(flip*(0.048+0.021*d),0.065-0.027*d+0.003*flip,-0.171+0.017*d));
  width=0.0094+0.0011*d; guide=normalize(vec3f(0.72,0.89*flip,0));
  let center=mix(mix(root,control,v),mix(control,tip,v),v);
  let axis=safe_unit(mix(control-root,tip-control,v),vec3f(0,-1,0));
  let side=safe_unit(guide-axis*dot(guide,axis),vec3f(1,0,0));
  let norm=normalize(cross(axis,side));
  let phase=TAUC*u; let k=cos(phase);
  let profile=pow(max(0.00004,sin(PIC*pow(v,0.78))),0.73);
  let barb=pow(0.5+0.5*cos(v*56.0+5.0*seed+2.0*k),7.0)*smoothstep(0.24,0.9,v);
  let w=width*profile*(1.0-0.22*barb);
  let ridge=profile*(0.0014+0.0012*max(1.0-5.0*abs(k),0.0));
  return center+side*(w*k)+norm*(sin(phase)*ridge-0.0020*k*k*profile);
}

// The back fall of the hood joins the high collar and frames the jaw in side view.
fn coif(u: f32,v: f32) -> vec3f {
  let a=mix(0.77,TAUC-0.74,u);
  let s=sin(a); let c=cos(a);
  let tuck=(0.0033+0.0039*v)*sin(7.0*a-9.0*v+0.52*sin(a*3.0));
  let gather=sin(PIC*v);
  let top=head_world(vec3f(s*0.050,-0.006-0.009*c,c*0.055-0.014));
  let base=vec3f(-0.003+s*0.065,0.110+0.013*c+0.004*sin(3.0*a),-0.017+c*0.048);
  return mix(top,base,v)+vec3f(s*(tuck-0.013*gather),0.005*sin(5.0*a-5.0*v)*gather,
      c*(tuck-0.011*gather)-0.024*gather);
}

struct Panel { id: u32, uv: vec2f }
fn unroll(vid: u32) -> Panel {
  const cloth=176u*72u*6u;
  const panels=cloth+9u*96u*40u*6u;
  const vanes=panels+64u*16u*48u*6u;
  var nx=176u;var ny=72u;var i=vid;var first=0u;
  if vid>=vanes {nx=176u;ny=4u;i=vid-vanes;first=74u;}
  else if vid>=panels {nx=16u;ny=48u;i=vid-panels;first=10u;}
  else if vid>=cloth {nx=96u;ny=40u;i=vid-cloth;first=1u;}
  let id=first+i/(nx*ny*6u);
  let quad=(i/6u)%(nx*ny); let corner=i%6u;
  let x=quad%nx+u32(corner==1u || corner==2u || corner==4u);
  let y=quad/nx+u32(corner==2u || corner>=4u);
  return Panel(id,vec2f(f32(x)/f32(nx),f32(y)/f32(ny)));
}
fn point(id: u32, uv: vec2f) -> vec3f {
  let u=uv.x; let v=uv.y;
  switch id {
    case 0u: { return mantle(u,v); }
    case 74u: { return mantle_facing(uv); }
    case 1u,2u: { return cape(u,v,id==2u); }
    case 3u: { return stole(u,v); }
    case 4u: { return cowl(u,v); }
    case 5u: { return blade(u,v); }
    case 6u,7u,8u: { return gorget(u,v,f32(id-6u)); }
    case 9u: { return coif(u,v); }
    default: {
      if id<67u { return scapular_surface(scapular_spine(id-10u),u,v,1.); }
      return crest_vane(id-10u,u,v);
    }
  }
}

struct Vertex { @builtin(position) clip: vec4f, @location(0) p: vec3f, @location(1) n: vec3f,
  @location(2) uv: vec2f, @location(3) @interpolate(flat) id: u32, @location(4) warp: vec3f, @location(5) curvature:vec4f, @location(6) edits:vec2f }
@vertex fn v_shadow(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let q=unroll(i); return frame.view_proj*vec4f(point(q.id,q.uv),1);
}
@fragment fn f_shadow() {}
@vertex fn v_regalia(@builtin(vertex_index) i: u32) -> Vertex {
  let q=unroll(i);
  // Compute the four brush-deformed handles once for all tangents of this vertex.
  if q.id>=10u && q.id<67u {
    let f=scapular_spine(q.id-10u);
    let u=q.uv.x; let v=q.uv.y; let ev=.001;
    let p=scapular_surface(f,u,v,1.);
    let t=scapular_surface(f,u+ev,v,1.)-scapular_surface(f,u-ev,v,1.);
    let b=scapular_surface(f,u,min(1.,v+ev),1.)-scapular_surface(f,u,max(0.,v-ev),1.);
    let n=safe_unit(cross(t,b),vec3f(0,1,0));
    var shape=ClothGeom(0.,vec3f(0),0.,0.);
    if {{DRAPE}}().y>1. {shape=scapular_geometry(f,q.uv);}
    return Vertex(frame.view_proj*vec4f(p,1),p,n,q.uv,q.id,safe_unit(b,vec3f(0,-1,0)),vec4f(abs(shape.axis),shape.h),vec2f(shape.residual,shape.anisotropy));
  }
  let p=point(q.id,q.uv);
  let du=vec2f(0.0007,0.0); let dv=du.yx;
  let t=point(q.id,clamp(q.uv+du,vec2f(0),vec2f(1)))-point(q.id,clamp(q.uv-du,vec2f(0),vec2f(1)));
  let b=point(q.id,clamp(q.uv+dv,vec2f(0),vec2f(1)))-point(q.id,clamp(q.uv-dv,vec2f(0),vec2f(1)));
  var shape=ClothGeom(0.,vec3f(0),0.,0.);
  if q.id==0u && {{DRAPE}}().y>1. {shape=cloth_geometry(q.uv);}
  return Vertex(frame.view_proj*vec4f(p,1),p,safe_unit(cross(t,b),vec3f(0,1,0)),q.uv,q.id,safe_unit(b,vec3f(0,-1,0)),vec4f(abs(shape.axis),shape.h),vec2f(shape.residual,shape.anisotropy));
}
struct Frag { @location(0) color: vec4f, @location(1) vis: vec2u }
@fragment fn f_regalia(h: Vertex) -> Frag {
  let v=normalize(frame.eye.xyz-h.p); let l=normalize(frame.sun.xyz);
  var n=safe_unit(h.n,vec3f(0,1,0)); if dot(n,v)<0.0 { n=-n; }
  let vis=vec2u(0x777b0000u|h.id,bitcast<u32>(length(frame.eye.xyz-h.p)));
  if {{NORMAL_VIEW}}u==1u { return Frag(vec4f(n*0.5+0.5,1),vis); }
  let mode={{DRAPE}}().y;
  let feather=h.id>=10u && h.id<67u;
  if (h.id==0u || feather) && mode>1. {
    let relief=.62+.38*max(dot(n,normalize(vec3f(.22,.72,.65))),0.);
    var col=vec3f(.22);
    if mode==2. {
      let H=clamp(h.curvature.w/select(73.,450.,feather),-1.,1.);
      col=mix(vec3f(.24,.23,.22),select(vec3f(.040,.41,.70),vec3f(.83,.39,.066),H>0.),abs(H));
    } else if mode==4. {
      let axis=safe_unit(h.curvature.xyz,vec3f(0,1,0));
      let tint=vec3f(.035)+.78*abs(axis);
      col=mix(vec3f(.14),tint,smoothstep(5.,22.,h.edits.y));
    } else if mode==6. {
      let delta=clamp(h.edits.x/select(.012,.010,feather),-1.,1.);
      col=mix(vec3f(.23),select(vec3f(.029,.44,.73),vec3f(.87,.36,.060),delta>0.),abs(delta));
    }
    return Frag(vec4f(col*relief,1),vis);
  }
  let uv=h.uv;
  let look={{LOOK}}();
  let dye={{GRAIN}}(h.p*vec3f(96,44,80));
  let slub={{GRAIN}}(h.p*vec3f(490,170,480));
  let warp=safe_unit(h.warp-n*dot(h.warp,n),vec3f(0,-1,0));
  let weft=safe_unit(cross(warp,n),vec3f(1,0,0));
  var structure=n;
  var ridge=0.;
  var iron=vec3f(.08,.095,.11);
  if h.id==3u {
    let edge=min(uv.x,1.0-uv.x);
    let border=1.0-smoothstep(0.016,0.038,abs(edge-0.091));
    let k=abs(uv.x-0.5)*2.0;
    let repeat=fract(uv.y*8.0+0.07);
    let pointed=abs(k-(0.43*pow(max(sin(PIC*repeat),0.0),1.38)));
    let quill=1.0-smoothstep(0.022,0.051,pointed);
    let stitch=(1.0-smoothstep(0.027,0.101,abs(fract(5.0*repeat+1.7*k)-0.5)))*
               (1.0-smoothstep(0.11,0.39,k));
    let braid=0.56*quill+0.24*stitch;
    ridge=max(braid,0.86*border);
  }
  if h.id==4u {
    let edge=smoothstep(0.944,0.956,uv.y)*(1.0-smoothstep(0.970,0.980,uv.y));
    let ket=abs(fract(24.0*uv.x)-0.5);
    let needle=1.0-smoothstep(0.003,0.011,abs(uv.y-(0.902+0.073*ket)));
    ridge=max(edge*.75,needle*.47);
  }
  if h.id==5u {
    let k=cos(TAUC*uv.x);
    let bevel=smoothstep(.62,.88,k);
    let pits={{GRAIN}}(h.p*vec3f(225,242,190));
    let blow={{GRAIN}}(h.p*vec3f(410,310,397)+vec3f(4,7,13));
    structure=normalize(n+look.y*mix(.105,.019,bevel)*((pits-.5)*weft+(blow-.5)*warp));
    iron=mix(vec3f(.064,.079,.095),vec3f(.101,.117,.133),pits);
  }
  if h.id>=10u && h.id<74u {
    let quill=1.0-smoothstep(0.025,0.14,abs(cos(TAUC*uv.x)));
    let tint=fract(sin(f32(h.id)*37.4)*283.12);
    let edge_dist=abs(cos(TAUC*uv.x));
    let ribs=uv.y*(38.+4.*tint)+edge_dist*(5.8-2.1*uv.y)+.45*sin(uv.y*8.+tint*4.);
    let filt=1.0-smoothstep(0.16,0.55,fwidth(ribs));
    let barb=TAUC*(ribs+.28*dye+.19*sin(uv.y*21.));
    structure=normalize(n+look.y*filt*(.15*sin(barb)*warp+.085*sin(barb+.6)*weft));
    ridge=quill;
  }
  if h.id<=4u || h.id==9u || h.id==74u {
    let thread=vec2f(uv.x*select(265.,30.,h.id==3u)+.48*dye,uv.y*121.+.65*slub);
    let filt=vec2f(1)-smoothstep(vec2f(.12),vec2f(.54),fwidth(thread));
    let yarn=cos(thread*TAUC)*filt;
    structure=normalize(n+look.y*(.074*yarn.x*weft+.043*yarn.y*warp));
  }
  let sh=vol_shadow_map_pcf(h.p,n,l,.0007,h.clip.xy,4.);
  let nl=max(dot(structure,l),0.);
  var lit=vec3f(0.);
  let pitch=max(.00002,max(length(dpdx(h.p)),length(dpdy(h.p))));
  if h.id>=10u && h.id<74u {
    let chart=vec3f(cos(TAUC*uv.x)*.015,uv.y*.12+f32(h.id)*.041,0);
    lit=vane_light(h.id,uv,chart,pitch,structure,warp,weft,v,l,sh,look.x)+ridge*vec3f(.055,.061,.065);
  } else if h.id<=4u || h.id==9u || h.id==74u {
    let lining=(h.id==0u && dot(h.n,v)>0.) || h.id==74u;
    lit=mantle_silk(uv,h.id,structure,warp,v,l,sh,pitch,ridge,lining)*(.86+.22*dye);
  } else if h.id==5u {
    let k=cos(TAUC*uv.x);
    let bevel=smoothstep(.41,.73,k);
    let hone=smoothstep(.84,.96,k);
    let peen=cs_hammer(vec2f(uv.y*236.,k*21.));
    let face=safe_unit(structure+(1.-bevel)*(peen.y*warp+peen.z*weft),structure);
    let local=transpose(openpbr_frame(face,warp));
    let bank=smoothstep(-.22,.55,reflect(-v,face).y);
    let steel=mix(iron,vec3f(.75,.82,.87),.50*bevel+.45*hone);
    let flakes=glint_eval(GlintParams(.33,22.,.065,steel),local*v,local*l,
                          vec2f(uv.y*.236,k*.021),pitch);
    lit=steel*(.22+.81*bank+.33*hone)+sh*nl*min(vec3f(.19),.032*flakes);
  } else {
    let seam=cs_seam(uv.x*260.,(uv.y-.5)*24.,13.,pitch*1000.);
    let hide=mix(vec3f(.12,.047,.019)*(.72+.5*dye),vec3f(.48,.29,.12),seam.stitch);
    let fill=saturate(dot(n,normalize(vec3f(.42,.66,.67))));
    lit=hide*(vec3f(.22,.26,.32)+fill*.52+nl*sh)
        +.13*seam.edge*pow(saturate(dot(n,safe_unit(l+v,n))),13.);
  }
  return Frag(vec4f(lit,1),vis);
}

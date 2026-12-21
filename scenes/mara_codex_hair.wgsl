// The groom is a set of closed tapered sweeps. Accessories use the same depth
// and shadow passes, so the leather cups can sit between two banks of fringe.
const TA:f32 = 6.283185307;
const PI_M:f32 = 3.141592654;
const HAIRS:u32 = 41u;
const H_VERT:u32 = 1728u; // 24 longitudinal segments, 12 around each oval
const P_VERT:u32 = 4608u; // 48 around, 16 along each accessory
fn roll(p:vec3f)->vec3f {
  return vec3f(.99488*p.x-.10106*(p.y+.08), .10106*p.x+.99488*(p.y+.08)-.08,p.z);
}
fn rand(i:f32)->f32 {return fract(sin(i*13.17+.75)*1374.61);}
struct Guide {a:vec3f,b:vec3f,c:vec3f,d:vec3f,width:f32,deep:f32}
fn guide(id:u32)->Guide {
  let i=f32(id);
  let seed=rand(i);
  if id<24u {
    // Broad overlapping outer waves turn under the occiput. Shorter locks
    // underneath fill the silhouette and emerge in groups at the nape.
    let outer=id<9u;
    let u=select((i-9.)/14.,i/8.,outer);
    let a=1.83+3.56*u+.078*sin(u*13.)+.04*(seed-.5);
    let sweep=.26+.15*sin(8.*u+.4);
    let root=a-.58; let mid=a-.30; let tip=a+sweep;
    let shell=select(.91,1.025,outer);
    let hem=-.059+.019*sin(2.1*a+.6)+.010*sin(4.2*a)
                +select(.005*cos(12.*u)-.009,.008*cos(7.*u),outer);
    return Guide(vec3f(.018+.024*sin(root),.130,.002+.021*cos(root)),
      vec3f(shell*.138*sin(mid)+.012,.161+.010*cos(a),shell*.137*cos(mid)-.009),
      vec3f(shell*.150*sin(a),-.030+.013*sin(a*2.),shell*.151*cos(a)-.016),
      vec3f(.074*sin(tip),hem,.080*cos(tip)-.018),
      select(.023+.006*seed,.032+.011*seed,outer),select(.012,.018,outer));
  }
  if id<31u {
    let u=(i-24.)/6.;
    return Guide(vec3f(.052+.009*u,.119+.013*u,.035-.065*u),
      vec3f(.032-.046*u,.068+.108*u,.129-.026*u),
      vec3f(-.071-.064*u,.087+.008*u,.110-.052*u),
      vec3f(-.084-.023*u,.014-.112*u+.014*sin(8.*u),.063-.064*u),
      .013+.010*u,.008+.006*u);
  }
  if id<34u {
    let u=(i-31.)*.5;
    return Guide(vec3f(.036,.131,.050-.048*u),vec3f(.106,.132,.077-.028*u),
      vec3f(.113,.043,.045-.038*u),vec3f(.091,.024-.036*u,-.043-.034*u),.019+.006*u,.009);
  }
  if id==34u {
    return Guide(vec3f(.013,.127,-.015),vec3f(.022,.184,-.026),
      vec3f(.071,.191,-.017),vec3f(.087,.162,.012),.0069,.0040);
  }
  if id==35u {
    return Guide(vec3f(.039,.112,.068),vec3f(.012,.060,.125),
      vec3f(-.102,.096,.095),vec3f(-.086,-.026,.065),.010,.0046);
  }
  if id==36u {
    return Guide(vec3f(-.054,.080,.085),vec3f(-.115,.081,.092),
      vec3f(-.080,-.029,.095),vec3f(-.065,-.048,.061),.0058,.0031);
  }
  if id==37u {
    return Guide(vec3f(.046,.123,.042),vec3f(.134,.105,.049),
      vec3f(.073,.038,.048),vec3f(.088,.008,.034),.0085,.0043);
  }
  if id==38u {
    return Guide(vec3f(.038,.122,.071),vec3f(.070,.086,.093),
      vec3f(.075,.065,.072),vec3f(.087,.046,.043),.014,.0072);
  }
  if id==39u {
    return Guide(vec3f(.053,.120,.057),vec3f(.107,.080,.068),
      vec3f(.091,.061,.043),vec3f(.091,.030,.039),.010,.0045);
  }
  return Guide(vec3f(-.092,.049,.044),vec3f(-.136,-.008,.009),
     vec3f(-.110,-.076,.004),vec3f(-.083,-.087,.018),.007,.0042);
}
fn spine(c:Guide,t:f32)->vec3f {
  let a=mix(c.a,c.b,t); let b=mix(c.b,c.c,t); let d=mix(c.c,c.d,t);
  return mix(mix(a,b,t),mix(b,d,t),t);
}
fn tangent(c:Guide,t:f32)->vec3f {
  return normalize(mix(mix(c.b-c.a,c.c-c.b,t),mix(c.c-c.b,c.d-c.c,t),t));
}
struct Vertex {
 @builtin(position) clip:vec4f,
 @location(0) pos:vec3f,
 @location(1) norm:vec3f,
 @location(2) tang:vec3f,
 @location(3) data:vec4f,
}
fn vertex(p:vec3f,n:vec3f,t:vec3f,data:vec4f)->Vertex {
 return Vertex(frame.view_proj*vec4f(p,1.),p,n,t,data);
}
fn rotated(d:vec3f)->vec3f {return vec3f(.99488*d.x-.10106*d.y,.10106*d.x+.99488*d.y,d.z);}
fn corner(vid:u32)->vec2u {
 let k=vid%6u;
 return vec2u(select(0u,1u,k==1u || k==2u || k==4u),select(0u,1u,k==2u || k==4u || k==5u));
}
fn hair_vertex(vid:u32)->Vertex {
 let id=vid/H_VERT; let q=(vid%H_VERT)/6u; let ij=vec2u(q%12u,q/12u)+corner(vid);
 let r=ij.y; let t=f32(r)/24.; let phi=f32(ij.x%12u)*TA/12.;
 let c=guide(id);
 let pos=spine(c,t); let dir=tangent(c,t);
 var prev=tangent(c,0.);
 var axis=normalize(cross(prev,normalize(c.a-vec3f(0.,.028,-.009))));
 // Shortest-arc rotation between successive tangents is discrete Bishop transport.
 for(var j=1u;j<=r;j++){
   let d=tangent(c,f32(j)/24.); let h=cross(prev,d);
   axis+=cross(h,axis)+cross(h,cross(h,axis))/max(1.+dot(prev,d),.001);
   prev=d;
 }
 axis=normalize(axis);
 let v=normalize(cross(axis,dir));
 let taper=sqrt(max(0.,sin(PI_M*t)))*(1.22-.38*t);
 // Collapsing both terminal rings makes the end caps watertight.
 let scale=select(taper,0.,r==0u || r==24u);
 let rib=1.+.043*cos(3.*phi+.6*sin(t*5.));
 let p=pos+scale*rib*(axis*cos(phi)*c.width+v*sin(phi)*c.deep);
 let radial=normalize(axis*cos(phi)/c.width+v*sin(phi)/c.deep);
 let slope=clamp((PI_M*cos(PI_M*t)*(1.22-.38*t)/max(.12,2.*sqrt(max(0.,sin(PI_M*t))))-.38*sqrt(max(0.,sin(PI_M*t)))) *
     length(axis*cos(phi)*c.width+v*sin(phi)*c.deep)/max(.01,3.*length(mix(mix(c.b-c.a,c.c-c.b,t),mix(c.c-c.b,c.d-c.c,t),t))),-2.,2.);
 let n=normalize(radial-dir*slope);
 return vertex(roll(p),rotated(n),rotated(dir),vec4f(t,f32(ij.x)/12.,f32(id),0.));
}
// Each accessory is a parametric surface in local dress/head coordinates.
// 0 crown underpainting, 1 jumper, 2 cuff, 3 strap, 4 bridge, 5 earring,
// 6/7 lens, 8/9 bezel, 10/11 leather cups, 12/13 keeper, 14/15 hinge pins.
fn surface(id:u32,u:f32,v:f32)->vec3f {
 let a=TA*u; let ca=cos(a); let sa=sin(a);
 if id==0u {
   let stop=1.00+1.53*(1.-ca)*.5+.18*max(-sa,0.)+.13*sin(3.*a+.7)+.09*sa;
   let b=.003+v*stop;
   return roll(vec3f(.097*sin(b)*sa,.031+.108*cos(b),-.007+.099*sin(b)*ca));
 }
 if id==1u {
   let span=.044+.127*smoothstep(.00,.57,v)+.017*v;
   let dep=.042+.051*smoothstep(.02,.75,v);
   return vec3f(span*sa+.012*v,-.096-.156*v+.013*ca*v+.008*sa,-.010+dep*ca);
 }
 if id==2u {
   let b=v*TA;
   let radius=.046+.012*cos(b)+.004*sin(2.*a+.5)+.0011*cos(56.*a+sin(b)*.5)+.004*cos(2.*b+a);
   return vec3f(sa*radius,-.103+.019*sin(b)+.007*sa+.004*cos(a*2.),-.009+ca*(radius+.002));
 }
 if id==3u {
   let y=.085+.018*ca+(v-.5)*.014;
   return roll(vec3f(.100*sa,y,-.007+.093*ca));
 }
 if id==4u {
   // Curved bridge with a low saddle between the lenses.
   let x=(v-.5)*.048;
   return roll(vec3f(x,.110+.006*(1.-4.*(v-.5)*(v-.5))+.0032*ca,.099+.0036*sa));
 }
 if id==5u {
   let b=TA*v; let r=.0126+.00165*cos(b);
   return roll(vec3f(.092+.78*r*ca+.625*.00165*sin(b),-.035+.0185*sa+.00165*sa*cos(b),.013-.625*r*ca+.78*.00165*sin(b)));
 }
 if id==16u {
   // The apron suspender follows the shoulder, widening into the bib below frame.
   let a2=.81-v*.31+(u-.5)*.24;
   let span=.044+.127*smoothstep(.00,.57,v)+.017*v;
   let dep=.042+.051*smoothstep(.02,.75,v);
   return vec3f((span+.0013)*sin(a2)+.012*v,-.096-.156*v+.013*cos(a2)*v+.008*sin(a2)+.0005,-.010+(dep+.0013)*cos(a2));
 }
 let side=select(-1.,1.,id%2u==1u);
 let gx=normalize(vec3f(.94,0.,-.34*side));
 let gz=normalize(vec3f(.32*side,.40,.83));
 let gy=normalize(cross(gz,gx));
 let center=vec3f(.041*side,.112,.084);
 var x=0.;var y=0.;var z=0.;
 if id<=7u {
   x=.028*v*ca; y=.0234*v*sa; z=.0142+.0038*(1.-v*v);
 }else if id<=9u {
   let b=TA*v; let tube=.0026*(1.+.105*cos(40.*a));
   x=(.0287+tube*cos(b))*ca;y=(.0243+tube*cos(b))*sa;z=.014+tube*sin(b);
 }else if id<=11u {
   x=(.030+.002*sin(v*PI_M))*ca;y=(.0254+.002*sin(v*PI_M))*sa;z=-.005+.019*v;
 }else if id<=13u {
   let b=v*TA;
   x=(.031+.00115*cos(b))*ca;y=(.0266+.00115*cos(b))*sa;z=.002+.0013*sin(b);
 }else{
   let b=PI_M*v;
   x=side*(.031+.0026*cos(b)); y=.0046*sin(b)*ca;z=.004+.0046*sin(b)*sa;
 }
 return roll(center+gx*x+gy*y+gz*z);
}
@group(1) @binding(0) var<storage,read> VolField:array<f32>;
fn cell(q:vec3u)->f32 {return VolField[q.x+128u*(q.y+128u*q.z)];}
fn field_at(p:vec3f)->f32 {
 let g=clamp((p-vec3f(-.154,-.159,-.154))/.00240625-.5,vec3f(0.),vec3f(126.999));
 let q=vec3u(g);let f=fract(g);let x=vec3u(1,0,0);let y=x.zxy;let z=x.yzx;
 return mix(mix(mix(cell(q),cell(q+x),f.x),mix(cell(q+y),cell(q+y+x),f.x),f.y),
            mix(mix(cell(q+z),cell(q+z+x),f.x),mix(cell(q+y+z),cell(q+y+z+x),f.x),f.y),f.z);
}
fn eye_to_world(e:vec3f,side:f32)->vec3f {
 return roll(vec3f(side*(.039+.93*e.x+.368*e.z),.019+e.y,.071-.368*e.x+.93*e.z));
}
fn lash_vertex(k:u32)->Vertex {
 let lock=k/(6u*6u*8u);let quad=(k/6u)%(6u*8u);
 let ij=vec2u(quad%6u,quad/6u)+corner(k);
 let t=f32(ij.y)/8.;let angle=TA*f32(ij.x%6u)/6.;
 let j=f32(lock%11u);let side=select(-1.,1.,lock>=11u);
 let u=-.61+.146*j+.025*sin(j*1.9);let weight=smoothstep(-.6,.80,u);
 let eye_x=.0285*u;
 let arch=(1.-u*u)*(1.+.19*u*u);
 let eye_y=.0022*u+(.0162+.0007*side)*arch*(1.-.09*u)+.00215;
 let forward=rotated(vec3f(side*.368,0.,.93));
 var root=eye_to_world(vec3f(eye_x,eye_y,.043),side);
 // Attach roots to the baked, stroked upper lid, including on a tilted head.
 for(var n=0u;n<12u;n++){root-=forward*clamp(field_at(root),0.,.0045);}
 let extent=(.0036+.0037*weight)*(.94+.11*sin(j*2.4));
 let fan=rotated(vec3f(side*(.11+.55*weight),.38+.39*weight,.63));
 let curl=rotated(vec3f(side*.33,.65,-.43));
 let tangent_l=normalize(fan+2.*t*curl);
 let a=normalize(cross(tangent_l,forward));let b=normalize(cross(tangent_l,a));
 let n=normalize(a*cos(angle)+b*sin(angle));
 let thickness=(.00052+.00044*weight)*(1.-t*t);
 let p=root-forward*.00042+extent*(t*fan+t*t*curl)+thickness*(a*cos(angle)+.66*b*sin(angle));
 return vertex(p,n,tangent_l,vec4f(t,0.,j,2.));
}
@vertex fn vs_atelier(@builtin(vertex_index) vid:u32)->Vertex {
 if vid>=HAIRS*H_VERT+17u*P_VERT {return lash_vertex(vid-HAIRS*H_VERT-17u*P_VERT);}
 if vid<HAIRS*H_VERT {return hair_vertex(vid);}
 let k=vid-HAIRS*H_VERT; let id=k/P_VERT;let quad=(k%P_VERT)/6u;
 let ij=vec2u(quad%48u,quad/48u)+corner(k);
 let uv=vec2f(ij)/vec2f(48.,16.);let u=uv.x;let v=uv.y;
 let p=surface(id,u,v);
 let vv=clamp(v,.0003,.9997);
 let du=surface(id,u+.0002,vv)-surface(id,u-.0002,vv);
 let dv=surface(id,u,vv+.0002)-surface(id,u,vv-.0002);
 let n=normalize(cross(dv,du)+vec3f(1e-15));
 return vertex(p,n,normalize(du+vec3f(1e-12)),vec4f(u,v,f32(id),1.));
}
@fragment fn fs_depth()->@location(0) vec4f {return vec4f(1.);}
struct Out {@location(0) col:vec4f,@location(1) vis:vec2u}
@fragment fn fs_atelier(i:Vertex)->Out {
 let p=i.pos;let v=normalize(frame.eye.xyz-p);
 var n=normalize(i.norm);n=select(-n,n,dot(n,v)>0.);
 let l=normalize(frame.sun.xyz);let nl=dot(n,l);
 let key=smoothstep(-.13,.82,nl);let fres=pow(max(1.-max(dot(n,v),0.),.0001),3.);
 let rim=fres*smoothstep(-.12,.7,dot(n,vec3f(.74,.27,-.59)));
 let h=normalize(v+l);let uv=i.data.xy;let id=u32(i.data.z+.5);
 var rgb=vec3f(0.);
 if i.data.w>1.5 {
   rgb=vec3f(.042,.016,.021)*(.70+.55*key)+vec3f(.015,.007,.009)*fres;
 }else if i.data.w<.5 {
   let theta=uv.y*TA;let t=uv.x;
   let grain=cos(theta*9.+.9*sin(7.*t+f32(id)*.8));
   let base=mix(vec3f(.102,.028,.024),vec3f(.38,.103,.042),.15+.73*smoothstep(0.,1.,t));
   let band=1.-abs(dot(normalize(i.tang),h));
   let gleam=pow(max(band,.0001),7.)*key;
   let lane=cos(theta*4.+1.48*sin(5.2*t+.7*f32(id))+.48*cos(theta*2.));
   let brush=smoothstep(.25,.74,lane)*(.16+.84*gleam)*smoothstep(.06,.30,t)*(1.-smoothstep(.57,.96,t));
   rgb=base*(.72+.48*rand(f32(id)))*(.90+.10*grain)*(vec3f(.33,.38,.53)+key*vec3f(1.10,.82,.57))+
       vec3f(.19,.083,.043)*gleam*(.77+.23*grain)+vec3f(.092,.032,.013)*brush+vec3f(.06,.19,.22)*rim;
 }else if id==0u {
   rgb=vec3f(.113,.039,.026)*(.55+key)*(.89+.11*cos(uv.x*TA*55.+uv.y*8.));
 }else if id==1u || id==2u {
   let a=TA*uv.x;
   let f=select(72.,56.,id==2u);
   let phase=a*f+.48*sin(uv.y*TA)+.15*sin(p.y*220.);
   let cable=.5+.5*cos(phase);
   let stitch=.5+.5*cos(p.y*2980.+2.7*abs(sin(phase*.5)));
   let motif=cos(a*19.+sin(uv.y*31.)*1.4)*cos(uv.y*200.+2.*sin(a*19.));
   let yoke=smoothstep(.10,.17,uv.y)*(1.-smoothstep(.28,.37,uv.y));
   let yarn=select(vec3f(.020,.081,.052)+vec3f(.012,.026,.017)*yoke*smoothstep(.16,.52,motif),vec3f(.024,.085,.057),id==2u);
   let m=yarn*(.64+.36*cable)*(.91+.09*stitch);
   let hem=select(0.,smoothstep(.80,.97,cos((uv.y-.23)*TA*3.))*smoothstep(.3,.8,sin(phase)),id==2u);
   rgb=m*(vec3f(.39,.47,.62)+vec3f(1.45,1.14,.85)*key)+vec3f(.013,.031,.022)*hem+vec3f(.020,.071,.078)*rim;
 }else if id==16u {
   let edgeDist=min(uv.x,1.-uv.x);
   let sewing=(1.-smoothstep(.010,.031,abs(edgeDist-.13)))*smoothstep(-.35,.30,cos(uv.y*TA*39.));
   let rivet=length((uv-vec2f(.50,.41))*vec2f(1.,5.8));
   rgb=mix(vec3f(.104,.047,.027),vec3f(.28,.16,.075),sewing)*(.50+key);
   rgb=mix(rgb,vec3f(.52,.31,.11)*(.68+key*.55),1.-smoothstep(.14,.18,rivet));
 }else if id==3u || id==10u || id==11u {
   let seam=select(abs(uv.y-.19),min(abs(uv.y-.15),abs(uv.y-.85)),id==3u);
   let stitch=(1.-smoothstep(.0,.044,seam))*smoothstep(-.1,.4,cos(uv.x*TA*36.));
   rgb=mix(vec3f(.075,.032,.025),vec3f(.32,.175,.083),stitch)*(.44+key)+fres*.034;
 }else if id==6u || id==7u {
   let pt=vec2f(cos(uv.x*TA),sin(uv.x*TA))*uv.y;
   let reflection=reflect(-v,n);
   let stripe=dot(reflection,normalize(vec3f(.6,.72,.35)));
   let window=smoothstep(.41,.47,stripe)*(1.-smoothstep(.66,.74,stripe));
   let rule=smoothstep(.84,.91,uv.y)*smoothstep(.67,.89,cos(uv.x*TA*32.));
   // A broken window reflection follows the convex lens; tiny engraving is lens-bound.
   rgb=mix(vec3f(.008,.024,.035),vec3f(.015,.077,.089),.25+.65*uv.y)+window*vec3f(.032,.096,.091)+rule*vec3f(.12,.11,.064)+.055*fres;
   let bar=abs(pt.y+.48*pt.x-.41);
   let pane=smoothstep(-.84,-.55,pt.x)*(1.-smoothstep(.04,.22,pt.x))*smoothstep(.010,.062,abs(pt.x+.25));
   rgb+=vec3f(.12,.18,.17)*pane*(1.-smoothstep(.022,.080,bar));
   let scratch=abs(pt.y+.37*pt.x-.16);
   rgb+=vec3f(.053,.073,.064)*(1.-smoothstep(.003,.016,scratch))*(1.-smoothstep(.18,.41,abs(pt.x+.39)));
 }else{
   let nick=smoothstep(.80,.99,cos(uv.x*TA*63.+sin(uv.y*TA)*.7))*smoothstep(.6,.98,cos(uv.x*TA*11.));
   let oxide=.5+.5*sin(uv.x*TA*7.+.65*sin(uv.x*TA*13.)+sin(uv.y*TA));
   let patina=smoothstep(.56,.91,oxide)*(1.-smoothstep(.48,.86,uv.y));
   let metal=mix(mix(vec3f(.35,.172,.053),vec3f(.17,.120,.064),patina*.66),vec3f(.62,.422,.193),nick*.81);
   let spec=pow(max(dot(n,h),.0001),20.);
   rgb=metal*(.40+key*1.13)+spec*vec3f(.62,.47,.26)+fres*vec3f(.12,.18,.16);
 }
 if {{AOV_MODE}}u==1u {rgb=n*.5+.5;}
 return Out(vec4f(rgb,1.),vec2u(select(0x77770008u,0x77770100u+id,i.data.w>.5 && i.data.w<1.5 && id>0u),0u));
}

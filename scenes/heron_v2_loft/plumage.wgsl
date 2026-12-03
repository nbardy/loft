// Shoulder tracts. The three feather lengths share a collar attachment and closed sections.
struct FeatherSpine {
  root:vec3f, first:vec3f, second:vec3f, tip:vec3f,
  bend:vec3f, trail:vec3f, guide:vec3f,
  breadth:f32, gauge:f32, twist:f32, seed:f32, tier:u32
}

fn feather_jitter(n:u32)->f32 {
  var x=(n+11u)*747796405u+2891336453u;
  x=((x>>((x>>28u)+4u))^x)*277803737u;
  return f32((x>>22u)^x)/4294967296.;
}

fn feather_brush(p:vec3f,outward:vec3f)->vec3f {
  var q=p;
  for(var i=0u;i<arrayLength(&VolSculptOps);i++) {
    let row=VolSculptOps[i];
    if row.config.w<.5 {break;}
    if row.start.w<=0. {continue;}
    let ab=row.end.xyz-row.start.xyz;
    let tool=u32(round(row.tool.w));
    if tool==7u {
      let k=clamp(1.-dot(q-row.start.xyz,q-row.start.xyz)/(row.start.w*row.start.w),0.,1.);
      q+=ab*(k*k*row.end.w);
    } else if tool==3u || tool==5u {
      let u=clamp(dot(q-row.start.xyz,ab)/max(dot(ab,ab),1e-10),0.,1.);
      let d=length(q-row.start.xyz-u*ab)/row.start.w;
      if d<1. {
        let k=1.-d*d;
        let relief=select(k*k,-k*k*k+.26*bell((d-.58)/.34),tool==3u);
        q+=outward*(row.end.w*relief);
      }
    }
  }
  return q-p;
}

fn scapular_spine(id:u32)->FeatherSpine {
  let cover=id>=15u; let short=id>=34u;
  let tier=select(select(0u,1u,cover),2u,short);
  let j=select(select(id,id-15u,cover),id-34u,short);
  let count=select(select(15.,19.,cover),23.,short);
  let z=feather_jitter(id); let h=feather_jitter(id+79u);
  let group=j%3u;
  let stagger=select(select(-.17,.13,group==1u),.04,group==2u);
  let spacing=(TAUC-1.42)/(count-1.);
  let a=.71+(f32(j)+stagger+.17*(h-.5))*spacing+f32(tier)*.039;
  let s=sin(a); let c=cos(a); let radial=vec3f(s,0,c); let side=vec3f(c,0,-s);
  let aft=.5-.5*c; let flank=abs(s);
  let fan={{DRAPE}}().z;
  let family=select(select(1.18,.80,group==1u),.98,group==2u);
  let root=vec3f(s*select(select(.063,.055,cover),.046,short),
                 select(select(.114,.126,cover),.134,short)+.004*c+.002*(z-.5),
                 -.016+c*select(select(.042,.039,cover),.034,short));
  let run=select(select(.080,.066,cover),.045,short)*(.84+.20*h)*mix(1.,family,.68);
  let drop=select(select(.143,.088,cover),.054,short)*(.86+.23*aft+.12*z)*family;
  let sweep=select(select(.099,.055,cover),.023,short)*(.40+.60*flank+.26*aft)*fan;
  let outward=vec3f(s*(run+.015*flank),0,c*run);
  // Neighbouring long vanes share the first bend, then separate on the descent.
  let roll=(z-.43)*select(.044,.020,cover)+.015*sin(a*2.+.4);
  let first=root+radial*select(.048,.038,cover)+vec3f(.004*s,.018+.009*h,-.008);
  let second=root+outward*(.95+.20*fan)+side*roll*.22+
      vec3f(.006*s,.011-.40*drop+.009*z,-sweep*.48);
  let twist_out=select(select(-.010,.015,group==1u),.004,group==2u);
  let tip=root+outward+side*(roll+twist_out*fan)+vec3f(.005*s,-drop,-sweep);

  let envelope=safe_unit(radial+vec3f(0,.47,0),vec3f(0,1,0));
  let bend=feather_brush(mix(first,second,.65),envelope);
  let trail=feather_brush(mix(second,tip,.42),envelope);
  let breadth=select(select(.0148,.0145,cover),.0120,short)*(.89+.22*z);
  let gauge=select(select(.00068,.00082,cover),.00096,short);
  let twist=(.22+.73*z)*s+.35*(h-.5);
  return FeatherSpine(root,first,second,tip,bend,trail,side,breadth,gauge,twist,z,tier);
}

fn scapular_surface(f:FeatherSpine,u:f32,v:f32,strength:f32)->vec3f {
  let p2=f.second+strength*f.bend*1.38;
  let p3=f.tip+strength*(.65*f.bend+f.trail);
  let r=mix(f.root,f.first,v);let m=mix(f.first,p2,v);let end=mix(p2,p3,v);
  let b=mix(r,m,v);let c=mix(m,end,v);let p=mix(b,c,v);
  let axis=safe_unit(c-b,vec3f(0,-1,0));
  let wide=safe_unit(f.guide-axis*dot(f.guide,axis),vec3f(1,0,0));
  let upper=safe_unit(cross(axis,wide),vec3f(0,1,0));
  let turn=f.twist*smoothstep(.12,.97,v);
  let side=wide*cos(turn)+upper*sin(turn);let dorsal=upper*cos(turn)-wide*sin(turn);
  let phase=TAUC*u;let x=cos(phase);let face=sin(phase);
  // A broad proximal fan closes progressively along the last third of the shaft.
  let attack=.09+f32(f.tier)*.035;
  let base=smoothstep(0.,attack+.16,v);
  let tip_start=.62+.13*f.seed;
  let distal=clamp((v-tip_start)/(1.-tip_start),0.,1.);
  // A finite closing angle keeps several thin triangles from projecting to a single pixel.
  let outer=1.-distal*distal*(2.-distal);
  let profile=.010*(1.-v)+1.12*base*(1.-.45*v)*outer;

  let asym=1.+(.19+.12*f.seed)*x;
  let split1=.54+.18*f.seed;let split2=.76+.10*f.seed;
  let left=smoothstep(-.12,.42,-x);let right=smoothstep(-.12,.42,x);
  let wear=select(.60,1.,f.tier==0u);
  let split=wear*((.18+.24*f.seed)*left*bell((v-split1+.045*(1.+x))/.029)
           +(.15+.29*(1.-f.seed))*right*bell((v-split2+.055*(1.-x))/.028));
  let w=f.breadth*profile*asym*(1.-split);
  let keel=exp(-x*x*42.);let edge=1.-x*x;
  let thickness=f.gauge*(.27+.73*edge+.90*keel)*profile;
  let camber=profile*(.00095*keel+.00075*edge-.0013*x*x+.0012*x);
  // Bundles of barbs rise diagonally from the rachis on both closed faces of the mesh.
  let barbs=cos(TAUC*(v*(6.+2.*f.seed)+abs(x)*(.78-.30*v)+f.seed));
  let relief=.00017*profile*barbs*(1.-keel)*edge;
  return p+side*(x*w)+dorsal*(face*(thickness+relief)+camber);
}

fn scapular_geometry(f:FeatherSpine,uv:vec2f)->ClothGeom {
  let e=.004;let c=clamp(uv,vec2f(e),vec2f(1.-e));
  let p=scapular_surface(f,c.x,c.y,1.);
  let u0=scapular_surface(f,c.x-e,c.y,1.);let u1=scapular_surface(f,c.x+e,c.y,1.);
  let v0=scapular_surface(f,c.x,c.y-e,1.);let v1=scapular_surface(f,c.x,c.y+e,1.);
  let mixed=scapular_surface(f,c.x+e,c.y+e,1.)-scapular_surface(f,c.x+e,c.y-e,1.)
           -scapular_surface(f,c.x-e,c.y+e,1.)+scapular_surface(f,c.x-e,c.y-e,1.);
  let n=safe_unit(cross(u1-u0,v1-v0),vec3f(0,1,0));
  let residual=dot(p-scapular_surface(f,c.x,c.y,0.),n);
  return principal_forms(p,u0,u1,v0,v1,mixed,e,n,residual);
}

fn vane_light(id:u32, uv:vec2f, chart:vec3f, pitch:f32, n:vec3f, shaft:vec3f,
              across:vec3f, v:vec3f, l:vec3f, sh:f32, rim_gain:f32)->vec3f {
  let crest=id>=67u;
  let primary=id<25u;
  let tip=uv.y;
  let x=cos(TAUC*uv.x);
  let m=plum_geometry(chart,vec3f(0,0,1),select(0u,2u,primary),pitch);
  let h=safe_unit(l+v,n);
  let barb=safe_unit(shaft*(.81+.14*tip)+across*x*.63,shaft);
  let axis=dot(barb,h);
  let catchlight=exp(-axis*axis*mix(16.,86.,f32(primary)))*pow(saturate(dot(n,h)),4.);
  let incidence=saturate(dot(n,l));
  let sky=.35+.38*saturate(n.y);
  var lit=m.base_color*(vec3f(.55,.72,.93)*sky+vec3f(.78,.94,1.12)*incidence*sh);
  if !primary && !crest {
    var coat=openpbr_defaults();
    coat.film_nm=209.; coat.film_ior=1.38; coat.coat_ior=1.57;
    let bank=pow(saturate(.5+.5*reflect(-v,n).y),2.);
    lit+=rim_gain*op_coat_fresnel(coat,saturate(dot(n,v)))*bank*vec3f(.74,1.06,1.22);
  }
  lit+=sh*incidence*catchlight*vec3f(.21,.32,.42);
  if crest || id>=44u {
    var fiber=hair_defaults();
    fiber.sigma_a=mix(vec3f(.55,.40,.31),vec3f(.12,.15,.19),tip);
    fiber.beta_m=.32; fiber.beta_n=.39; fiber.h=.63*x;
    let rim=hair_eval_world(fiber,shaft,v,l)*sqrt(saturate(1.-dot(l,shaft)*dot(l,shaft)));
    lit+=rim_gain*min(rim,vec3f(2.))*sh*mix(.17,.68,tip)*vec3f(.72,.90,1.13);
    if crest {lit+=vec3f(.18,.23,.24)*sky*smoothstep(.17,.95,tip);}
  }
  return lit;
}

// Linear pigment reflectance. Derivative triplets contain height, du, dv.
// The chart Jacobian is propagated through each fold; ties take one side.
struct BotanicalMaps {
    albedo:vec3f, tangent_normal:vec3f, roughness:f32, thickness:f32, cavity_ao:f32
}
alias loft_type_BotanicalMaps=BotanicalMaps;
fn bm_c(a:f32)->vec3f {return vec3f(a,0,0);}
fn bm_mul(a:vec3f,b:vec3f)->vec3f {return vec3f(a.x*b.x,a.yz*b.x+b.yz*a.x);}
fn bm_abs(a:vec3f)->vec3f {return a*sign(a.x);}
fn bm_cos(a:vec3f)->vec3f {return vec3f(cos(a.x),-sin(a.x)*a.yz);}
fn bm_sin(a:vec3f)->vec3f {return vec3f(sin(a.x),cos(a.x)*a.yz);}
fn bm_fold(a:vec3f)->vec3f {return bm_abs(a-bm_c(floor(a.x+0.5)));}
fn bm_smooth(lo:f32,hi:f32,a:vec3f)->vec3f {
    let t=clamp((a.x-lo)/(hi-lo),0,1);
    return vec3f(t*t*(3-2*t),a.yz*6*t*(1-t)/(hi-lo));
}
fn bm_normal(h:vec3f)->vec3f{return normalize(vec3f(-h.yz,1));}
fn bm_hash(i:vec2i)->vec2f {
    var s=bitcast<vec2u>(i)*vec2u(2246822519u,3266489917u);
    s=(s^s.yx)*vec2u(3266489917u,668265263u);
    return vec2f((s^(s>>vec2u(15)))>>vec2u(8))/16777216;
}
// u=-1..1 across a single pinna, v=0..1 from petiole to apex.
fn leaf_contour(uv:vec2f)->vec3f {
    let v=vec3f(uv.y,0,1);let u=bm_abs(vec3f(uv.x,1,0));
    let width=bm_c(.036)+.94*bm_sin(3.14159265*v);
    let tooth=bm_c(.962)+.038*bm_cos(100.531*v);
    return bm_mul(width,tooth)-u;
}
fn leaf_vein_maps(uv:vec2f,age:f32,side:bool,cycles:f32,vein_width:f32)->BotanicalMaps {
    let u=bm_abs(vec3f(uv.x,1,0));let v=vec3f(uv.y,0,1);
    let edge=leaf_contour(uv);
    let taper=bm_c(.049)-.032*v;
    let d0=u-taper;
    let mid=bm_c(1)-bm_smooth(-.009,.030,d0);
    let rib_phase=9*v-2.46*u-.77*bm_mul(u,u);
    let d1=bm_fold(rib_phase);
    let fade=smoothstep(.24,.95,cycles);
    let band=mix(bm_c(1)-bm_smooth(.018*vein_width,.115*vein_width,d1),bm_c(.133*vein_width),fade);
    let rib=bm_mul(bm_c(1)-mid,band);
    // Diagonal vascular anastomoses intersect the pinnate hierarchy.
    let a=bm_fold(22*u+3*bm_sin(6.283185*rib_phase)*.12);
    let b=bm_fold(3*rib_phase+2.25*u);
    let cells=mix(bm_mul(bm_smooth(.012,.29,a),bm_smooth(.016,.34,b)),
        bm_c((1-.012-.29)*(1-.016-.34)),smoothstep(.25,.9,cycles*2.6));
    let body=bm_smooth(.0,.10,edge);
    let relief=bm_mul(body,select(1.0,-1.0,side)*(.034*mid+.009* rib)+.0022*cells);
    let t=mix(.05,.22+.78*mid.x+.38*rib.x,body.x);
    let senesce=smoothstep(.5,1.05,age+.38*uv.y+.16*(1-body.x));
    let green=mix(vec3f(.033,.106,.028),vec3f(.115,.226,.045),.29+.52*cells.x);
    let russet=mix(vec3f(.086,.035,.012),vec3f(.265,.107,.026),uv.y);
    let pigment=mix(green,russet,senesce)*(1-.32*rib.x-.37*mid.x);
    let rough=mix(select(.72,.24,side),select(.85,.34,side),clamp(.6*cells.x+.4*age,0,1));
    return BotanicalMaps(pigment,bm_normal(relief),rough,clamp(t,0,1),1-.22*mid.x-.13*rib.x);
}
fn leaf_analytical_maps_filtered(uv:vec2f,age:f32,side:bool,cycles:f32)->BotanicalMaps {
    return leaf_vein_maps(uv,age,side,cycles,1.);
}
fn leaf_analytical_maps(uv:vec2f,age:f32,side:bool)->BotanicalMaps {
    return leaf_analytical_maps_filtered(uv,age,side,0.0);
}
// uv is a surface chart in metres, p its origin and n its outward normal.
fn moss_analytical_maps_filtered(p:vec3f,n:vec3f,uv:vec2f,moisture:f32,footprint:f32)->BotanicalMaps {
    let u=vec3f(uv.x,1,0);let v=vec3f(uv.y,0,1);
    let x=44*u+18*v+.64*bm_sin(39*v+13*u)+bm_c(.19*p.x);
    let y=40*v-16*u+.59*bm_sin(30*u-17*v)+bm_c(.13*p.z);
    let q=vec2f(x.x,y.x);let cell=vec2i(floor(q));
    var first=vec3f(1e4,0,0);var second=first;var phase=0.0;
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let k=cell+vec2i(i,j);let jitter=bm_hash(k);
        let d=q-(vec2f(k)+.5+.79*(jitter-.5));let rr=vec3f(dot(d,d),2*(d.x*x.yz+d.y*y.yz));
        if rr.x<first.x {second=first;first=rr;phase=6.283185*jitter.x;}
        else if rr.x<second.x {second=rr;}
    }}
    let f1=sqrt(max(first.x,1e-10));let f2=sqrt(max(second.x,1e-10));
    let gap=vec3f(f2-f1,second.yz/(2*f2)-first.yz/(2*f1));
    // Adjacent pillows interdigitate. Most boundaries support short shoots;
    // exposed peat occurs where local packing leaves a genuinely open fissure.
    let packing=bm_c(.5)+.5*bm_sin(2.1*x+1.7*y+.47*bm_sin(2.4*y));
    let edges=bm_smooth(.001,.055,gap);
    let mass=bm_c(1)-.80*first;
    let cushion=bm_mul(mass,bm_c(.54)+.46*edges);
    let su=149*u+38*v+.38*bm_sin(82*v+18*u);
    let sv=161*v-24*u+.36*bm_sin(66*u-33*v);
    let local=vec2f(su.x,sv.x);let shoot=fract(local)-.5-.31*(bm_hash(vec2i(floor(local)))-.5);
    let r=max(length(shoot),.00001);
    let radial=vec3f(r,(shoot.x*su.yz+shoot.y*sv.yz)/r);
    let angle=vec3f(atan2(shoot.y,shoot.x),(-shoot.y*su.yz+shoot.x*sv.yz)/(r*r));
    let blades=.5*(bm_c(1)+bm_cos(6*angle+5*radial+bm_c(phase+2.399963)));
    let resolved=bm_mul(blades,bm_c(1)-bm_smooth(.14,.52,radial));
    // Area-average of the six radial phyllids when a pixel spans the whorl.
    // Its angular mean is 1/2. Integrate the smooth radial taper over a cell.
    let blade=mix(resolved,bm_c(.181),smoothstep(.38,1.6,footprint*163));
    let pocket=bm_mul(bm_c(1)-edges,bm_smooth(.55,.94,packing));
    let profile=bm_mul(cushion,bm_c(1)-pocket);
    let z=clamp(profile.x*(.56+.44*blade.x),0,1);
    let relief=.0062*cushion+.0015*bm_mul(profile,blade)-.0014*pocket;
    let peat=vec3f(.027,.012,.006);
    let emerald=mix(vec3f(.057,.153,.025),vec3f(.024,.070,.020),moisture);
    let tip=vec3f(.278,.415,.051)*(.81+.19*abs(n.y));
    // Filter the pigment of the golden awns after their nonlinear response.
    // Averaging shoot height first would turn every distant hair point green.
    let blend=smoothstep(.38,1.6,footprint*163);
    let stem=clamp(profile.x,0,1);
    let reach=smoothstep(.04,.45,z);let awn=smoothstep(.42,.90,z);
    let body=mix(peat,emerald,reach);
    let young=mix(body,tip,awn)*(.83+.27*blade.x);
    let bed=mix(peat,emerald,smoothstep(.04,.45,.56*stem));
    let mature= mix(bed,mix(emerald,tip,smoothstep(.42,.90,stem)),.36);
    let pigment=mix(young,mature,blend);
    return BotanicalMaps(pigment,bm_normal(relief),mix(.89,.58,moisture*z),mix(.88,.04,smoothstep(.32,.94,z)),smoothstep(.0,.030,gap.x));
}
fn moss_analytical_maps(p:vec3f,n:vec3f,uv:vec2f,moisture:f32)->BotanicalMaps {
    return moss_analytical_maps_filtered(p,n,uv,moisture,0.0);
}
// u wraps a trunk once. v and height above the base are expressed in metres.
// y is held fixed inside this tangent chart when differentiating the relief.
fn cedar_bark_analytical_maps(uv:vec2f,y:f32,moisture:f32)->BotanicalMaps {
    let u=vec3f(uv.x,1,0);let v=vec3f(uv.y,0,1);
    // Cambium plates overlap along the grain. Their median axes spiral slowly
    // around the bole. A long weighted Voronoi cell supplies a finite fracture
    // and independent neighbours, so a furrow can fork or terminate in wood.
    let x=37*u+.09*v+.17*bm_sin(12.56637*u+.8*v);
    let yv=1.72*v+.13*bm_sin(18.84956*u);
    let cell=vec2i(floor(vec2f(x.x,yv.x)));
    var a=bm_c(1e5);var b=a;var axis=bm_c(0);var along=bm_c(0);var grain=vec2f(0);
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let k=cell+vec2i(i,j);let seed=bm_hash(vec2i((k.x%37+37)%37,k.y));
        let dy=yv-bm_c(f32(k.y)+.2+.6*seed.y);
        let dx=x-bm_c(f32(k.x)+.16+.68*seed.x)+(.22*seed.y-.11)*dy;
        let distance=bm_mul(dx,dx)+.72*bm_mul(dy,dy);
        if distance.x<a.x {b=a;a=distance;axis=dx;along=dy;grain=seed;}
        else if distance.x<b.x {b=distance;}
    }}
    let gap=b-a;let plate=bm_smooth(.018,.19,gap);
    let strand=13*axis+.20*bm_sin(8*along+bm_c(6.283185*grain.x));
    let split=bm_fold(strand);
    let fibre=bm_c(1)-bm_smooth(.027,.25,split);
    let tip=bm_smooth(-.48,.38,along);
    let peel=bm_mul(fibre,bm_mul(tip,plate));
    let cross=bm_fold(1.9*along+bm_c(grain.y)+.12*bm_sin(5*axis));
    let crack=bm_mul(plate,bm_c(1)-bm_smooth(.004,.039,cross));
    let h=.0064*plate+.00048*peel-.0017*crack;
    let wet=moisture*(1-plate.x);let climb=wet*exp(-max(y,0)/1.8);
    let fibrewood=mix(vec3f(.056,.036,.026),vec3f(.162,.102,.060),grain.x);
    let line=.68+.32*fibre.x;
    let wood=mix(vec3f(.018,.013,.010),fibrewood*line,plate.x)*(1-.48*crack.x);
    let fresh=peel.x*(.4+.6*grain.y);
    let surface=mix(wood,vec3f(.202,.097,.047),.48*fresh)*(1-.38*wet);
    return BotanicalMaps(mix(surface,vec3f(.044,.075,.021),climb),bm_normal(h),
      .84-.33*wet+.04*fibre.x,.83+.15*plate.x,.42+.58*plate.x);
}

fn fern_pinna_chart(uv:vec2f)->vec2f {
    let x=2*uv.x-1;let t=uv.y;
    let envelope=pow(max(.0001,sin(3.14159265*t)),.72)*(1.14-.29*t);
    let w=abs(x)/max(.035,envelope);
    let phase=t*16-.93*w-.11*w*w+select(.04,.48,x>0);
    return vec2f((fract(phase)-.5)*2.72,w);
}
// A flattened Thuja fan has secondary branchlets bearing decussate scale
// leaves. Each bifurcating rank tapers into individual sprays at its margin.
fn cedar_fan_contour(uv:vec2f,seed:f32)->f32 {
    let t=uv.y;let x=2*uv.x-1;let ax=abs(x);let phase=fract(seed*.618034);
    let width=(.79+.09*sin(11*t+phase*6))*pow(max(.0001,sin(3.14159*t)),.55);
    let reach=ax/max(width,.014);
    let rank=6*t-1.49*reach+.24*reach*reach+select(phase*.25,.43+phase*.25,x>0);
    let dy=fract(rank)-.50;
    let stem=(.080-.044*reach)-abs(dy);
    let fork=fract(reach*6.2-.88*abs(dy)+.32*sin(rank*1.4))-.5;
    let spurs=min(.36-.23*reach-abs(dy),.34-.28*reach-abs(fork));
    return max(.028*(1-.66*t)-ax,min(1-reach,max(stem,spurs)));
}

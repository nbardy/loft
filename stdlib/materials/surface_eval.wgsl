// Shared local-frame closure. Evaluation returns f(v,l)*abs(n.l).
struct SurfaceClosure { n:vec3f, body:vec3f, through:vec3f, rough:f32, coat:f32, fuzz:f32, f0:vec3f }
alias loft_type_SurfaceClosure=SurfaceClosure;
fn surface_closure(n:vec3f,pigment:vec3f,rough:f32,t:f32,coat:f32,sheet:f32,fuzz:f32)->SurfaceClosure {
    let transmission=saturate(sheet)*pow(1-saturate(t),2);
    let body=clamp(pigment,vec3f(0),vec3f(.95))*(1-.35*transmission);
    let tau=.75*transmission*vec3f(.70,.85,.26)*exp(-vec3f(4.1,1.55,7.5)*saturate(t));
    return SurfaceClosure(n,body,min(vec3f(1)-body,tau),clamp(rough,.11,.94),saturate(coat),saturate(fuzz),vec3f(.038));
}
fn surface_eval(s:SurfaceClosure,v:vec3f,l:vec3f)->vec3f {
    let signed_mu=dot(s.n,l);let ml=abs(signed_mu);let mv=max(.0001,dot(s.n,v));
    let wrap=(1+.72*(1-1.5*mv)*(1-1.5*ml))*.318309886;
    if signed_mu<0 {
        let g=.72;let phase=(1-g*g)/ (12.566371*pow(max(.001,1+g*g+2*g*dot(v,l)),1.5));
        return (1-s.coat)*s.through*ml*(.79*wrap+.21*phase);
    }
    let h=(v+l)/max(length(v+l),1e-7);let nh=saturate(dot(s.n,h));
    let g=.72;
    let hair=(1-g*g)/(12.566371*pow(max(.001,1+g*g+2*g*dot(v,l)),1.5));
    let velvet=.76*.318309886*(1-nh*nh)+.24*(1-mv)*(1-ml)*hair;
    let F=s.f0+(1-s.f0)*pow(1-saturate(dot(v,h)),5);
    return (1-s.coat)*s.body*ml*mix(wrap,velvet,s.fuzz)
        +vec3f(s.coat*F*leaf_ggx(nh,mv,ml,s.rough).x);
}
fn surface_prob(s:SurfaceClosure)->vec2f {
    let y=vec3f(.2126,.7152,.0722);
    let reflect_prob=clamp(.06+.54*s.coat,.05,.72);
    let t=dot(s.through,y);let r=dot(s.body,y);
    return vec2f(reflect_prob,(1-reflect_prob)*t/max(1e-8,r+t));
}
fn surface_pdf(s:SurfaceClosure,v:vec3f,l:vec3f)->f32 {
    let prob=surface_prob(s);let ml=dot(s.n,l);
    if ml<=0 {return -ml*.318309886*prob.y;}
    let nh=saturate(dot(s.n,normalize(v+l)));
    return ml*.318309886*(1-prob.x-prob.y)+prob.x*leaf_ggx(nh,max(.0001,dot(s.n,v)),ml,s.rough).y;
}
fn surface_sample(s:SurfaceClosure,v:vec3f,u:f32,xi:vec2f)->SlabSample {
    let prob=surface_prob(s);let basis=leaf_basis(s.n);var l=vec3f(0);
    if u<prob.x {
        let wo=transpose(basis)*v;
        l=basis*reflect(-wo,leaf_sample_vndf(wo,s.rough,xi));
        if dot(s.n,l)<=0 {return SlabSample(l,vec3f(0),0,false);}
    }else{
        let xy=sqrt(xi.x)*vec2f(cos(6.2831853*xi.y),sin(6.2831853*xi.y));
        l=basis*vec3f(xy,select(1.,-1.,u>=1-prob.y)*sqrt(1-xi.x));
    }
    let p=surface_pdf(s,v,l);return SlabSample(l,surface_eval(s,v,l)/max(p,1e-16),p,dot(l,s.n)<0);
}
// E+ and E- store irradiance/pi. Integrate the cosine and zero-mean wrap
// analytically; projected HG, sheen and the coat use low-order environment terms.
fn surface_sky(s:SurfaceClosure,v:vec3f,front:vec3f,back:vec3f,specular:vec3f)->vec3f {
    let mv=saturate(dot(s.n,v));
    // A rough coat integrates many half-vectors at grazing incidence. Limit
    // the cached Fresnel asymptote to the smooth fraction of the interface.
    let fr=s.f0+(max(s.f0,vec3f(1-s.rough))-s.f0)*pow(1-mv,5);
    // Project the g=.72 HG lobe onto the incident hemisphere. This cubic
    // fits the hemispherical integral to 0.0013 over the full view hemisphere.
    let projected=.15504+mv*(.38735+mv*(.35016-.14158*mv));
    return (1-s.coat)*(s.body*front*(1-.6*s.fuzz)+s.through*back*(.79+.21*projected))+s.coat*fr*specular;
}

fn mapped_normal(detail:vec3f,raw:vec3f,across:vec3f,view:vec3f)->vec3f {
    let tx=across-raw*dot(across,raw);
    let tangent=select(leaf_basis(raw)[0],tx/max(length(tx),1e-7),dot(tx,tx)>.0000001);
    let v=detail;
    let n=normalize(v.z*raw+v.x*tangent+v.y*cross(raw,tangent));
    return select(-n,n,dot(n,view)>=0);
}
fn mineral(p:vec3f)->f32 {
    let c=carve_cell(p);
    return lattice(vec3i(round(2*(p-c))));
}
fn granite_surface(p:vec3f,n:vec3f,wet:f32,foot:f32)->SurfaceClosure {
        let q=p+vec3f(.018*sin(9*p.y),.013*sin(13*p.z),.02*sin(8*p.x));
        let facies=grain3(q*4.2);let grain=mineral(q*172.0);let coarse=mineral(q*64.0);
        let quartz=smoothstep(.64,.89,grain);let mica=1-smoothstep(.04,.23,grain);
        let grains=mix(mix(vec3f(.16,.116,.086),vec3f(.35,.34,.30),quartz),vec3f(.065,.066,.058),mica);
        let filtered=mix(grains,vec3f(.179,.163,.140),.36+.64*smoothstep(.0008,.007,foot));
        let seam=grain3(q*vec3f(18,2.1,18));
        let bio=smoothstep(.51,.78,seam)*(1-smoothstep(.23,.89,abs(n.y)));
        let lichen=smoothstep(.57,.74,facies+.19*(coarse-.5))*smoothstep(.32,.73,coarse);
        let dry=mix(filtered*(.61+.52*coarse+.25*facies),vec3f(.259,.304,.184),lichen*.74)*(1-.48*bio);
        // Internally reflected wet-body series, excluding the outgoing air-water specular.
        let pore=dry*(1-.68*.0364/(dry+.04));let Ri=1-(1-.066)/(1.333*1.333);
        let w=clamp(.35+wet*.45+.32*bio+.19*(1-grain),0,1);
        let rgb=mix(dry,(1-.066)*(1-Ri)*pore/(1-Ri*pore),w);
        let pit=carve_dome(q,vec3f(214,178,238));let chip=carve_dome(q.zxy,vec3f(55,69,33)).yzxw;
        let grad=-.00049*(1-smoothstep(.001,.006,foot))*pit.xyz+.00073*chip.xyz;
        let normal=normalize(n-grad+n*dot(n,grad));
        var stone=surface_closure(normal,rgb,mix(.67,.31,w)*(.87+.28*grain),1.,.25+.27*w,0.,0.);
        stone.f0=vec3f(mix(.045,.02037,w));return stone;
}
fn cedar_surface(q:vec3f,n:vec3f,height:f32,wet:f32,basal:f32,heart:bool,log_top:bool)->SurfaceClosure {
    let mottle=grain3(q*vec3f(6.1,.88,6.1));let fib=grain3(q*vec3f(108,5.6,108)+.49*sin(q.yzx*5.1));
    let pale=smoothstep(.48,.86,.49*fib+.34*height+.32*mottle);
    let tear=smoothstep(.57,.82,grain3(q*vec3f(24,2.7,24)));
    let inner=mix(vec3f(.067,.032,.016),vec3f(.252,.103,.044),tear);
    var rgb=mix(inner,vec3f(.259,.224,.177),pale)*(.86+.28*fib);
    if heart {rgb=mix(rgb,vec3f(.26,.082,.035),.46);}
    let crust=smoothstep(.53,.69,.67*mottle+.33*fib);
    rgb=mix(rgb,vec3f(.106,.137,.054),basal*(.24+.65*crust));
    if log_top {rgb=mix(rgb,vec3f(.122,.163,.038),smoothstep(.05,.71,n.y)*(.68+.27*fib));}
    // Finite raised splinters turn silver at the exposed lip of a strip.
    // Their short ends expose damp cinnamon fibre below the outer bark.
    let fray=carve_dome(q+.008*sin(q.zxy*16.),vec3f(124,6.4,109));
    let split=smoothstep(.36,.73,tear)*fray.w;
    rgb=mix(rgb*(.69+.60*fib),vec3f(.296,.241,.188),.43*split);
    let grad=.00074*fray.xyz*tear;
    let detailed=normalize(n-grad+n*dot(n,grad));
    return surface_closure(detailed,rgb,.72-.33*wet*tear,1.,.17,0.,.11*pale);
}
fn moss_surface(q:vec3f,n:vec3f,shoot:f32,wet:f32,sheet:bool)->SurfaceClosure {
    let mottle=.67*grain3(q*4.2)+.33*grain3(q*1.7+vec3f(.41,.21,1.79));let fibre=grain3(q*vec3f(180,87,159));
    let z=saturate(.52*shoot+.38*mottle+.26*fibre);
    let mat=mix(vec3f(.021,.017,.010),vec3f(.034,.090,.024),smoothstep(.16,.51,z))*(1-.31*wet);
    let tips=smoothstep(.41,.78,z+.16*(fibre-.5)+.32*(mottle-.5));
    let felt=mix(mat,mix(vec3f(.125,.213,.054),vec3f(.212,.277,.065),mottle),tips);
    return surface_closure(n,felt,.76,mix(.56,.04,tips),.12,select(0.,.63,sheet),.30);
}
fn interpolate_surface(a:SurfaceClosure,b:SurfaceClosure,w:f32)->SurfaceClosure {
    return SurfaceClosure(normalize(mix(a.n,b.n,w)),mix(a.body,b.body,w),mix(a.through,b.through,w),
        mix(a.rough,b.rough,w),mix(a.coat,b.coat,w),mix(a.fuzz,b.fuzz,w),mix(a.f0,b.f0,w));
}

// Fallen needles lie in discrete, jittered beds. Distance is to a finite
// tapered segment. Both ends and the direction are stable in world space.
fn litter_surface(p:vec3f,n:vec3f,wet:f32,foot:f32)->SurfaceClosure {
    let humus=grain3(p*3.2);let crumb=grain3(p*vec3f(41,33,53));
    var base=mix(vec3f(.010,.006,.003),vec3f(.074,.039,.018),humus)*(.69+.66*crumb);
    let q=p.xz*13.;let ij=vec2i(floor(q));let pixel=max(.006,foot*13.);
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let cell=ij+vec2i(i,j);let k=bitcast<u32>(cell.x)*73856093u^bitcast<u32>(cell.y)*19349663u;
        let center=vec2f(cell)+vec2f(rnd(k),rnd(k+11u));let angle=6.283185*rnd(k+47u)+.73*humus;
        let axis=vec2f(cos(angle),sin(angle));let delta=q-center;let u=dot(delta,axis);
        let span=.12+.32*rnd(k+29u);let nearest=delta-clamp(u,-span,span)*axis;
        let radius=.009+.007*(1-saturate(abs(u)/span));
        let mask=(1-smoothstep(max(0.,radius-pixel),radius+pixel,length(nearest)))*min(1.,radius/pixel);
        base=mix(base,mix(vec3f(.094,.050,.018),vec3f(.185,.098,.041),rnd(k+83u)),mask*(1-.47*wet));
    }}
    return surface_closure(n,base,.72-.17*wet,1.,.12,0.,0.);
}

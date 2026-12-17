// Include with fn alloy_load(i:u32)->u32 for packAlloy().
// Supply the position, geometric normal and lights in the same object frame.
// For a traced surface supply explicit rest-space derivatives. Fragment
// callers can keep the implicit wrappers before any divergent exits.
struct AlloyFootprint {
    dx:vec3f, dy:vec3f, nx:vec3f, ny:vec3f, du:vec2f, dv:vec2f,
}
fn alloyFootprint(p:vec3f,n:vec3f,uv:vec2f)->AlloyFootprint {
    return AlloyFootprint(dpdx(p),dpdy(p),dpdx(n),dpdy(n),dpdx(uv),dpdy(uv));
}

const MATTE=0i;
const ENAMEL=1i;
const BLUED=2i;
const MACHINED=3i;
const COPPER=4i;
const BRASS=5i;
const PRIMER=6i;
const GLAZE=7i;
const BLACKENED=8i;
const NICKEL=9i;
const LEATHER=10i;
const RUBBER=11i;

struct Alloy {
    base:vec3f, normal:vec3f, tangent:vec3f,
    metal:f32, rough:f32, aniso:f32, occlusion:f32,
}

// The sheet and wear maps are linear RGBA8. Scores store signed slope,
// raw second moment and signed displacement in two half pairs.
const RA_WEAR=262143u;
const RA_DIE=611668u;
// The portable profile has no unpack2x16float. Die values are finite.
// Normal halves use the same significand with a rebased exponent. At
// subnormal magnitudes each low bit is worth exactly 2^-24.
fn raHalfPair(word:u32)->vec2f {
    let bits=vec2u(word & 65535u,word>>16u);
    let mag=bits & vec2u(32767u);
    let normal=bitcast<vec2f>((mag<<vec2u(13u))+vec2u(0x38000000u));
    let value=select(vec2f(mag)*(1./16777216.),normal,mag>=vec2u(1024u));
    return select(value,-value,bits>=vec2u(32768u));
}

fn raTexel(start:u32,i:u32)->vec4f {
    if start==RA_DIE {
        let j=start+2u*i;
        return vec4f(raHalfPair(alloy_load(j)),raHalfPair(alloy_load(j+1u)));
    }
    let t=unpack4x8unorm(alloy_load(start+i));
    if start>=RA_WEAR {return t;}
    // Mips store r^4 + 1/2 Var(slope) under a fourth root. Reconstruct
    // the raw moment *before* bilinear, trilinear or anisotropic sampling.
    // Opposite slopes must broaden a reflection when their mean cancels.
    let s=(255.*t.rg-128.)/480.;
    let r2=t.a*t.a;
    return vec4f(s,t.b,r2*r2+.5*dot(s,s));
}

fn raBilinear(start:u32,size:u32,level:u32,uv:vec2f)->vec4f {
    let side=max(1u,size>>level);
    let offset=4u*(size*size-side*side)/3u;
    if side==1u {return raTexel(start,offset);}
    let st=fract(uv)*f32(side)-.5;
    let f=fract(st);
    let mask=vec2u(side-1u);
    // At the repeat seam tap -1 wraps to the last column.
    let lo=vec2u(vec2i(floor(st))) & mask;
    let hi=(lo+1u) & mask;
    let a=offset+lo.y*side;
    let b=offset+hi.y*side;
    return mix(mix(raTexel(start,a+lo.x),raTexel(start,a+hi.x),f.x),
               mix(raTexel(start,b+lo.x),raTexel(start,b+hi.x),f.x),f.y);
}

fn raSample(start:u32,size:u32,uv:vec2f,lod:f32)->vec4f {
    let level=u32(lod);
    let a=raBilinear(start,size,level,uv);
    if fract(lod)==0. {return a;}
    return mix(a,raBilinear(start,size,level+1u,uv),fract(lod));
}

// Use the principal axes of the projected pixel. Choosing the longer
// screen derivative instead flips the sampling line during a camera roll.
fn raFilter(start:u32,size:u32,uv:vec2f,dx:vec2f,dy:vec2f)->vec4f {
    let diag=dx*dx+dy*dy;
    let xy=dx.x*dx.y+dy.x*dy.y;
    let mid=.5*(diag.x+diag.y);
    let gap=length(vec2f(.5*(diag.x-diag.y),xy));
    let major2=mid+gap;
    let minor2=max(mid-gap,major2/16.);
    let texel=1./f32(size);
    let width2=max(texel*texel,minor2);
    let lod=.5*log2(min(1.,width2)*f32(size*size));
    if major2<=width2 || width2>=1. {return raSample(start,size,uv,lod);}
    let axis=select(vec2f(xy,major2-diag.x),vec2f(major2-diag.y,xy),diag.x>=diag.y);
    let dir=axis*inverseSqrt(max(1.e-30,dot(axis,axis)));

    // A box of width L has variance L²/12. Supply just the part missing
    // from the mip. At 2:1 each tap splits into a coincident pair, then
    // separates continuously until all four cover equal spans at 4:1.
    let split=major2>4.*width2;
    let outer=sqrt(min(major2/16.,(major2-width2)/12.));
    let inner=sqrt(max(0.,(.25*major2-width2)/12.));
    let taps=select(2u,4u,split);
    var sum=vec4f(0.);
    for(var i=0u;i<taps;i++){
        let d=select(-outer,outer,(i&1u)!=0u)+select(-inner,inner,i>=2u);
        sum+=raSample(start,size,uv+d*dir,lod);
    }
    return sum/f32(taps);
}

fn raWeights(n:vec3f)->vec3f {
    let n2=n*n;
    let w=n2*n2*n2;
    return w/max(1.e-8,w.x+w.y+w.z);
}

struct RaDetail { slope:vec3f, response:vec2f }

// Project signed slopes into object space before blending. A change of
// chart alone must not introduce variance, so subtract the visible energy
// independently on each chart before weighting residuals.
fn raDetail(start:u32,p:vec3f,dx:vec3f,dy:vec3f,w:vec3f)->RaDetail {
    let size=select(256u,select(512u,2048u,start==RA_DIE),start>=RA_WEAR);
    // At 48 texels per pixel the die's mean slope is nearly zero. Sample
    // the last mip once, retaining both signed stain and raw slope energy.
    // Fade the raw moments before subtracting any visible slope below.
    var far=0.;
    var mean=vec4f(0.);
    if start==RA_DIE {
        let footprint=f32(size)*sqrt(length(cross(dx,dy)));
        far=smoothstep(16.,48.,footprint);
        if far>0. {mean=raBilinear(start,size,11u,vec2f(0.));}
        if far>=1. {return RaDetail(vec3f(0.),vec2f(dot(w,w)*mean.b,mean.a));}
    }
    var slope=vec3f(0.);
    var response=vec2f(0.);
    let offsets=array<vec2f,3>(vec2f(.297,.094),vec2f(.749,.614),vec2f(.129,.856));
    for(var i=0u;i<3u;i++){
        if w[i]==0. {continue;}
        let u=select(2u,0u,i==2u);
        let v=select(1u,0u,i==1u);
        let uv=vec2f(p[u],p[v])+select(vec2f(0.),offsets[i],start==RA_WEAR);
        var t=raFilter(start,size,uv,vec2f(dx[u],dx[v]),vec2f(dy[u],dy[v]));
        if start==RA_WEAR {
            t=vec4f((255.*t.rg-128.)/320.,t.b*(255./1536.),t.a);
        }
        if start==RA_DIE {t=mix(t,mean,far);}
        slope[u]+=w[i]*t.x;
        slope[v]+=w[i]*t.y;
        if start<RA_WEAR {
            response+=w[i]*vec2f(t.b,max(0.,t.a-.5*dot(t.rg,t.rg)));
        }else{
            response+=vec2f(w[i]*w[i]*max(0.,t.b-dot(t.rg,t.rg)),w[i]*t.a);
        }
    }
    if start<RA_WEAR {
        response.x-=128./255.;
        response.y=sqrt(sqrt(response.y));
    }
    return RaDetail(slope,response);
}

fn raTangent(n:vec3f,axis:vec3f)->vec3f {
    let t=axis-n*dot(n,axis);
    if dot(t,t)>1.e-12 {return normalize(t);}
    // At a pole any tangent is valid. Use the better-conditioned plane.
    return normalize(cross(n,select(vec3f(1.,0.,0.),vec3f(0.,0.,1.),abs(n.z)<.8)));
}

// Pigment is sRGB. Chart +/-1 marks the manufactured edge of a blank,
// with zero in continuous directions. Base reflectance is returned linear.
fn rolledAlloy(p:vec3f,gn:vec3f,pigment:vec3f,finish:i32,uv:vec2f,polished:f32,bakedAccess:f32)->Alloy {
    return formedAlloy(p,gn,pigment,finish,uv,polished,bakedAccess,false);
}

// For physically modelled returns, latches and fasteners. Follow the long
// axis of the formed blank, retaining only the small radius of its cut edge.
fn formedAlloy(p:vec3f,gn:vec3f,pigment:vec3f,finish:i32,uv:vec2f,polished:f32,bakedAccess:f32,formed:bool)->Alloy {
    return formedAlloyAt(p,gn,pigment,finish,uv,polished,bakedAccess,formed,alloyFootprint(p,gn,uv));
}

fn formedAlloyAt(p:vec3f,gn:vec3f,pigment:vec3f,finish:i32,uv:vec2f,polished:f32,bakedAccess:f32,formed:bool,foot:AlloyFootprint)->Alloy {
    let panel=finish==ENAMEL || finish==BLUED;
    let copper=finish==COPPER || finish==BRASS;
    let tool=finish==MACHINED || copper || finish==BLACKENED || finish==NICKEL;
    let soft=finish==LEATHER || finish==RUBBER;
    let primer=finish==PRIMER;
    let polish=select(0.,polished,(panel || tool) && !copper);

    // Contract normal derivatives against the inverse surface metric.
    // This keeps curvature and the chart bevel independent of camera roll.
    let dx=foot.dx;
    let dy=foot.dy;
    let nx=foot.nx;
    let ny=foot.ny;
    let du=foot.du;
    let dv=foot.dv;
    let x2=max(1.e-12,dot(dx,dx));
    let y2=max(1.e-12,dot(dy,dy));
    let xy=dot(dx,dy);
    let area2=max(x2*y2-xy*xy,1.e-6*x2*y2);
    let curve=(y2*dot(nx,dx)+x2*dot(ny,dy)-xy*(dot(nx,dy)+dot(ny,dx)))/area2;
    let rim=smoothstep(6.,44.,curve);
    let u=(y2*dx-xy*dy)/area2;
    let v=(x2*dy-xy*dx)/area2;
    var i=u*du.x+v*dv.x;
    var j=u*du.y+v*dv.y;
    let span=1./max(vec2f(.001),vec2f(length(i),length(j)));
    let sheetAxis=select(i,j,span.x<span.y);
    i*=span.x*sign(uv.x);
    j*=span.y*sign(uv.y);
    let dist=max(vec2f(0.),1.-abs(uv))*span;
    let small=min(span.x,span.y);
    let radius=select(clamp(.12*small,.001,.007),clamp(.043*small,.00023,.00135),formed);
    let pixel=clamp(sqrt(sqrt(area2)),.00015,.012);
    let rounding=(1.-smoothstep(vec2f(0.),vec2f(radius+.45*pixel),dist))*min(1.,1.6*radius/pixel);
    let edge=min(dist.x,dist.y);
    let margin=1.-smoothstep(.002,.026,edge);
    var roll=i*rounding.x+j*rounding.y;
    let seam=(1.-smoothstep(0.,.002+pixel,edge))*smoothstep(.009,.035,small);

    // Recessed fasteners along the long sides. fract wraps negative
    // coordinates the same way as GLSL mod with a positive divisor.
    let along=span*uv;
    let pitch=fract((along+.038)/.076)*.076-.038;
    var jointAt=vec2f(pitch.x,dist.y-.014);
    var socketDir=-i*sign(uv.x)*jointAt.x+j*jointAt.y;
    if span.x<span.y {
        jointAt=vec2f(pitch.y,dist.x-.014);
        socketDir=-j*sign(uv.y)*jointAt.x+i*jointAt.y;
    }
    let socket=length(jointAt);
    let row=select(0.,smoothstep(.017,.036,max(dist.x,dist.y)),!formed && panel && small>.049 && max(span.x,span.y)<2.);
    let screw=row*(1.-smoothstep(.003,.006+pixel*.45,socket));
    let hole=screw*smoothstep(.001,.004,socket);
    roll-=socketDir*(135.*hole);

    let w=raWeights(gn);
    let bath=.49*p+vec3f(.37,.72,.19);
    let mip=clamp(log2(125.*sqrt(max(x2,y2))),3.5,8.);
    let film=dot(w,vec3f(raSample(87381u,256u,bath.zy,mip).b,
                         raSample(87381u,256u,bath.zx,mip).b,
                         raSample(87381u,256u,bath.xy,mip).b))-128./255.;
    let oil=(1.-smoothstep(-.022,.004,film))*(1.-rim);
    let phase=pigment.g*vec3f(1.37,.69,2.31);
    let scale=select(select(1.23,2.67,tool),select(38.,18.,finish==LEATHER),soft);
    // The first donor includes a stamped lap and countersinks. They make
    // sense on an uncut sheet, but leave phantom holes when laid across
    // several real panels. Formed parts start with uninterrupted stock.
    let cutSheet=formed && (panel || primer);
    let start=select(select(0u,87381u,tool || cutSheet),174762u,soft);
    let stamp=raDetail(start,p*scale+phase,dx*scale,dy*scale,w);
    let brush=raDetail(87381u,6.13*p-phase.yzx,6.13*dx,6.13*dy,w);
    let plate=stamp.response;
    let grain=brush.response;
    let joint=select(0.,smoothstep(.073,.24,-plate.x),panel && !formed);
    let lip=smoothstep(.036,.103,plate.x)*(1.-smoothstep(.26,.346,plate.y));
    let wear=saturate(lip+(.24+.76*rim)*smoothstep(.024,.14,-plate.x)
                     +rim*smoothstep(-.028,.025,grain.x))*(1.-joint);
    let scuff=margin*smoothstep(-.037,.044,grain.x-.42*plate.x)*(.25+.75*oil);
    let chip=select(0.,saturate(wear+.85*scuff+screw),panel || primer);
    var relief=select(select(0.,.55,primer),1.,panel || tool);

    var base=mix(pigment/12.92,pow((pigment+.055)/1.055,vec3f(2.4)),step(vec3f(.04045),pigment));
    var metal=0.;
    var rough=select(.49,.105,finish==GLAZE);
    let iron=vec3f(.526,.553,.577);
    if panel {
        let enamel=finish==ENAMEL;
        let steel=vec3f(.312,.352,.391)*clamp(1.79*pigment.g,.53,1.12);
        base=mix(select(steel,base,enamel),vec3f(.585,.606,.626),polish);
        metal=mix(select(.81,.34,enamel),.98,polish);
        rough=plate.y+select(-.019,.015,enamel)+select(0.,select(.066,.106,enamel),cutSheet);
    }else if tool {
        let bright=mix(iron,vec3f(.735,.763,.781),smoothstep(.44,.68,pigment.g));
        let warm=select(vec3f(.814,.391,.221),vec3f(.873,.567,.239),finish==BRASS);
        base=select(bright,warm,copper);
        metal=.976;
        rough=plate.y+select(.012,.067,copper);
        if finish==BLACKENED {
            let rub=saturate(.27*wear+.2*scuff+.36*polish);
            let dark=vec3f(.045,.055,.064)+.31*pigment*pigment;
            base=mix(dark,iron,rub);
            metal=mix(.79,.98,rub);
            rough+=.127-.125*rub;
            relief=.52;
        }else if finish==NICKEL {
            base=vec3f(.668,.626,.535);
            rough-=.031;
            relief=.36;
        }
    }else if soft {
        let hide=select(0.,1.,finish==LEATHER);
        let rub=hide*max(rim,margin)*smoothstep(-.06,.015,plate.x);
        base*=clamp(1.+4.1*plate.x+grain.x+.18*rub,.36,1.4);
        rough=plate.y+.072*(1.-hide)-.115*rub;
        relief=mix(.42,.94,hide)-.26*rub;
    }else if primer {
        base=mix(base,vec3f(.135,.036,.018),.48);
    }
    base=mix(base,iron,chip);
    metal=mix(metal,.97,chip);
    if !soft {base*=1.+relief*clamp(3.3*plate.x+1.3*grain.x-.19*oil-.29*margin,-.68,.21);}
    base*=1.-.56*hole;
    rough=mix(rough,.207,chip);
    if !soft {rough+=relief*(.78*(grain.y-.24)-.065*oil-.031*rim)+.115*joint;}
    rough=clamp(rough*(1.-.4*polish),.105,.68);

    let cutDepth=select(1.46,1.,cutSheet);
    let slope=relief*(1.-.42*polish)*(cutDepth*stamp.slope+.65*brush.slope)-.68*roll;
    let n=normalize(gn-(slope-gn*dot(gn,slope)));
    // The stock mips include lost grain energy. The analytic bevel and
    // geometric normal still require their own subpixel variance.
    let grad=sqrt(du*du+dv*dv)*span;
    let bevel=min(vec2f(1.),grad/radius)*min(vec2f(1.),4.*rounding);
    let variance=min(.044,.0833*(dot(nx,nx)+dot(ny,ny))+.029*dot(bevel,bevel)+.018*screw);
    rough=sqrt(sqrt(rough*rough*rough*rough+variance));
    let follow=formed && dot(sheetAxis,sheetAxis)>.001;
    let axis=select(select(vec3f(1,0,0),vec3f(0,0,1),abs(n.z)<.95),sheetAxis,follow);
    // Fade on square blanks where slight compression can exchange the axes.
    let fit=smoothstep(.06,.46,1.-small/max(span.x,span.y));
    let aniso=select(select(0.,.42,panel),.69,tool)*select(1.-smoothstep(.77,.94,abs(n.z)),fit,follow)*(1.-.58*polish);
    return Alloy(base,n,raTangent(n,axis),metal,rough,aniso,bakedAccess*(1.-.54*joint)*(1.-.54*seam)*(1.-.62*hole));
}

fn wearCoat(a:Alloy,p:vec3f,n:vec3f,chart:vec2f,strength:f32)->Alloy {
    return wearCoatAt(a,p,n,chart,strength,alloyFootprint(p,n,chart));
}

fn wearCoatAt(a:Alloy,p:vec3f,n:vec3f,chart:vec2f,strength:f32,foot:AlloyFootprint)->Alloy {
    let dx=foot.dx;
    let dy=foot.dy;
    if strength<=0. {return a;}
    let d=raDetail(RA_WEAR,p/.637,dx/.637,dy/.637,raWeights(n));
    let gradient=d.slope-n*dot(d.slope,n);
    let edge=smoothstep(.63,.985,max(abs(chart.x),abs(chart.y)));
    let gain=strength*(.78+.22*edge);
    let bed=gain*d.response.y;
    let shoulder=gain*min(1.,5.8*length(gradient))*(1.-d.response.y);
    let steel=vec3f(.184,.141,.102)*(.64+.36*a.metal);
    var b=a;
    b.base=mix(a.base,steel,bed*.89);
    b.base=mix(b.base,vec3f(.55,.578,.595),.22*shoulder);
    b.metal=mix(a.metal,.48,.84*bed);
    b.metal=mix(b.metal,.98,shoulder*.73);
    b.occlusion*=1.-.32*bed;
    b.normal=normalize(a.normal-gain*gradient);
    b.tangent=raTangent(b.normal,a.tangent);
    let r=clamp(a.rough+.16*bed-.099*shoulder,.103,.84);
    b.rough=min(1.,sqrt(sqrt(r*r*r*r+.5*gain*gain*d.response.x)));
    return b;
}

// A maintenance pass leaves long scuffs in the direction the skin was
// stripped. A larger impression of the same scoring die leaves a broad burr.
fn scourAlloy(a:Alloy,p:vec3f,n:vec3f,chart:vec2f,paint:vec3f,strength:f32)->Alloy {
    return scourAlloyAt(a,p,n,chart,paint,strength,alloyFootprint(p,n,chart));
}

fn scourAlloyAt(a:Alloy,p:vec3f,n:vec3f,chart:vec2f,paint:vec3f,strength:f32,foot:AlloyFootprint)->Alloy {
    let dx=foot.dx;
    let dy=foot.dy;
    let edgeWidth=abs(foot.du)+abs(foot.dv);
    if strength<=0. {return a;}
    let w=raWeights(n);
    // The rolling direction is along the keel. Stops, wiped streaks and
    // exposed margins break up broad highlights on the radiator and pods.
    let pitch=vec3f(1.93,1.93,.69);
    let seed=paint.g*vec3f(2.17,4.35,3.09);
    let stock=raDetail(87381u,p*pitch+seed,dx*pitch,dy*pitch,w);
    let scuff=raDetail(RA_DIE,p/2.74-seed.zxy,dx/2.74,dy/2.74,w);
    let open=smoothstep(.21,.86,a.occlusion);
    let width=min(vec2f(.36),.47*edgeWidth);
    let edge=max(vec2f(0.),abs(chart)-width);
    let rim=smoothstep(.65,.98,max(edge.x,edge.y));
    let drag=stock.response.x;
    let exposed=smoothstep(-.012,.032,drag+.023*rim);
    let grime=smoothstep(.005,.042,-drag+.026*(1.-open));
    let load=strength*(.22+.78*open)*(.28+.72*max(exposed,rim));
    let trough=saturate(-scuff.response.y*2.8)*(1.-.78*smoothstep(.85,2.,-scuff.response.y));
    let polish=load*saturate(2.4*scuff.response.y+.76*rim*exposed);
    // The burr exposes cold metal. Debris in the trough dulls that
    // return. Use the same mask for slope, scattering and oxide coverage.
    var b=a;
    b.base*=1.+strength*clamp(4.6*drag-.22*grime,-.39,.19);
    b.base=mix(b.base,vec3f(.095,.059,.037),.55*load*trough);
    b.base=mix(b.base,vec3f(.56,.571,.578),polish*.81);
    b.metal=mix(a.metal,.32,.67*load*trough);
    b.metal=mix(b.metal,.975,polish);
    // A coordinate stretch also stretches the slope (the transpose of the
    // texture Jacobian). Keep the across-grain depth constant. Compaction
    // reduces relief and gloss width together along the rubbed shoulder.
    let gain=load*(.17+.72*saturate(3.6*abs(scuff.response.y)))*(1.-.39*polish);
    let brush=strength*(.59-.32*polish+.23*grime);
    let delta=gain*scuff.slope+brush*stock.slope*(pitch/pitch.x);
    b.normal=normalize(a.normal-(delta-n*dot(delta,n)));
    b.tangent=raTangent(b.normal,a.tangent);
    let r=clamp(a.rough+strength*(.107*grime-.034*exposed)+.145*load*trough-.084*polish,.14,.79);
    b.rough=min(1.,sqrt(sqrt(r*r*r*r+.5*gain*gain*scuff.response.x)));
    return b;
}

fn scoreAlloy(a:Alloy,p:vec3f,gn:vec3f,pigment:vec3f,chart:vec2f,strength:f32,polish:f32)->Alloy {
    return scoreAlloyAt(a,p,gn,pigment,chart,strength,polish,alloyFootprint(p,gn,chart));
}

fn scoreAlloyAt(a:Alloy,p:vec3f,gn:vec3f,pigment:vec3f,chart:vec2f,strength:f32,polish:f32,foot:AlloyFootprint)->Alloy {
    let dx=foot.dx;
    let dy=foot.dy;
    let fp=sqrt(length(cross(dx,dy)));
    let amount=strength*(1.-.48*polish);
    if amount<=0. {return a;}
    let w=raWeights(gn);
    let phase=pigment*vec3f(2.37,4.13,1.67);
    let broad=raDetail(RA_DIE,p/.416+phase,dx/.416,dy/.416,w);
    let fine=raDetail(RA_DIE,p/.109-phase.zxy,dx/.109,dy/.109,w);
    let rim=max(smoothstep(.78,.995,max(abs(chart.x),abs(chart.y))),
                smoothstep(.12,.42,length(a.normal-gn)));
    let mark=broad.response.y+.58*fine.response.y;
    let pit=smoothstep(1.,2.3,-mark);
    let gain=amount*(1.14+.43*rim)*mix(1.,.29+.71*rim,pit);
    let slope=gain*(broad.slope+.64*fine.slope);
    var b=a;
    b.normal=normalize(a.normal-(slope-gn*dot(gn,slope)));
    b.tangent=raTangent(b.normal,a.tangent);

    // Oxide scatters in the trench. The compacted burr exposes metal.
    let lip=gain*saturate(mark*1.85);
    let bed=gain*saturate(-mark);
    b.base*=1.+.39*lip-.30*bed;
    b.occlusion*=1.-.26*bed;
    b.metal=mix(a.metal,.98,min(.86,lip));
    let r=clamp(a.rough+.113*bed-.151*lip,.09,.85);
    let residual=broad.response.x+.64*.64*fine.response.x;
    let r4=r*r*r*r;
    let scale=.5*gain*gain;
    // Resolve the actual burr up close. Across a wider footprint the
    // stock already carries casting grain. On the scoring die, texels
    // clear of a cut and its slope stencil average .00377 slope². The
    // remaining .00816 at the mean covers ~49% of the die (Poisson
    // coverage 1-exp(-82*.00816)). Preserve local clusters via the mip.
    let weight=(1.+.64*.64)*max(1.e-8,dot(w,w));
    let excess=max(0.,residual-.00377*weight);
    let coverage=1.-exp(-82.*excess/weight);
    // Match the GGX peak of uncut stock and a rougher cut occupying
    // fraction c. Their inverse peak is the weighted harmonic mean of
    // r4 and r4+variance/c. One lobe then suffices for every light.
    let variance=scale*excess;
    let peakFit=r4*coverage*variance/max(1.e-10,r4*coverage+(1.-coverage)*variance);
    let unresolved=smoothstep(2.,8.,fp*(2048./.416));
    b.rough=min(1.,sqrt(sqrt(r4+mix(scale*residual,peakFit,unresolved))));
    return b;
}

// Brush a field of fine cuts along a unit stock direction. A compressed
// texture coordinate stretches the marks. Its transpose also acts on the
// slopes, so the grooves get longer without growing deeper. Stock lengths
// are in the same units as p. The die stores the two-axis residual energy.
fn brushAlloyAt(a:Alloy,p:vec3f,gn:vec3f,axis:vec3f,pitch:f32,aspect:f32,
                 gain:f32,foot:AlloyFootprint)->Alloy {
    if gain<=0. {return a;}
    let r=1./max(1.,aspect);
    let stretch=(1.-r)*axis;
    let x=foot.dx-stretch*dot(axis,foot.dx);
    let y=foot.dy-stretch*dot(axis,foot.dy);
    let q=(p-stretch*dot(axis,p))/pitch;
    let field=raDetail(RA_DIE,q,x/pitch,y/pitch,raWeights(gn));
    let slope=gain*(field.slope-stretch*dot(axis,field.slope));
    var b=a;
    b.normal=normalize(a.normal-(slope-gn*dot(gn,slope)));
    let t=raTangent(b.normal,a.tangent);
    let v=cross(b.normal,t);
    let tool=vec2f(dot(t,axis),dot(v,axis));

    // In the local tangent plane add the covariance of the lost slopes
    // to the existing GGX widths. The draw can cross an earlier pass at
    // any angle. Keeping only the diagonal would rotate the glint at 45°.
    let variance=.5*gain*gain*field.response.x;
    let width=a.rough*a.rough*vec2f(1./(1.+a.aniso),1.+a.aniso);
    let k=variance*(r*r-1.);
    let d=width*width+variance+k*tool*tool;
    let xy=k*tool.x*tool.y;
    let avg=.5*(d.x+d.y);
    let spread=length(vec2f(.5*(d.x-d.y),xy));
    let lo=max(.000016,avg-spread);
    let hi=max(lo,avg+spread);
    let dir=select(vec2f(-xy,d.x-lo),vec2f(d.y-lo,-xy),d.x<=d.y);
    b.tangent=t;
    if dot(dir,dir)>1.e-18 {b.tangent=normalize(t*dir.x+v*dir.y);}
    b.rough=min(1.,sqrt(sqrt(sqrt(lo*hi))));
    b.aniso=sqrt(sqrt(hi/lo))-1.;
    let cut=clamp(gain*field.response.y,-.52,.62);
    b.base=mix(b.base,vec3f(.539,.562,.58),max(0.,cut))*(1.+.33*min(0.,cut));
    b.metal=mix(b.metal,.979,max(0.,cut));
    return b;
}

// Integrated source radiance, directions away from the surface. Broaden
// GGX in half-vector space, keeping masking at the original roughness.
// The rank-one term vanishes for circular emitters.
fn metalStrip(a:Alloy,view:vec3f,l:vec3f,radiance:vec3f,axis:vec3f,halfLength:f32,radius:f32)->vec3f {
    let frame=mat3x3f(a.tangent,cross(a.normal,a.tangent),a.normal);
    let wi=l*frame;
    let wo=view*frame;
    if wi.z<=0. || wo.z<=0. {return vec3f(0.);}
    let h=normalize(wi+wo);
    let axes=a.rough*a.rough*vec2f(1./(1.+a.aniso),1.+a.aniso);
    let width2=axes*axes+.25*radius*radius;
    let dir=((axis-l*dot(axis,l))*frame).xy;
    let along=dir*inverseSqrt(max(1.e-8,dot(dir,dir)));
    let k=.25*max(0.,halfLength*halfLength-radius*radius);
    let det=width2.x*width2.y+k*dot(width2.yx,along*along);
    let across=dot(h.xy,vec2f(-along.y,along.x));
    let q=(dot(h.xy*h.xy,width2.yx)+k*across*across)/det+h.z*h.z;
    let distribution=.318309886/(sqrt(det)*q*q);
    let mask=wo.z*length(vec3f(wi.xy*axes,wi.z))+wi.z*length(vec3f(wo.xy*axes,wo.z));
    let fresnel=mix(mix(vec3f(.04),a.base,a.metal),vec3f(1.),pow(saturate(1.-dot(wi,h)),5.));
    let diffuse=(1.-fresnel)*(1.-a.metal)*a.base*.318309886;
    return radiance*wi.z*(diffuse+fresnel*(.5*distribution/max(.0001,mask)));
}

fn metalLight(a:Alloy,view:vec3f,l:vec3f,radiance:vec3f,angularRadius:f32)->vec3f {
    return metalStrip(a,view,l,radiance,vec3f(0.),angularRadius,angularRadius);
}

// A line on a flat source subtends an arc l(t) = x sin(t) + y cos(t).
// The two endpoints bound t. In normalized half-vector slopes s(t), GGX
// has a sharp factor 1/(1+|s|²)². Linearize s at the mirror direction,
// integrate this peak analytically and sample only the smooth difference.
// This keeps an edge-on source visible between quadrature points.
fn raArc(x:vec3f,y:vec3f,limits:vec2f,o:vec3f,axes:vec2f,a:Alloy)->vec3f {
    let mirror=vec3f(-o.xy,o.z);
    var t=clamp(atan2(dot(mirror,x),max(1.e-7,dot(mirror,y))),limits.x,limits.y);
    var slope=vec2f(0.);
    var rate=vec2f(0.);
    var l=vec3f(0.);
    var A=0.;
    var B=0.;
    for(var k=0;k<2;k++){
        l=x*sin(t)+y*cos(t);
        let dl=x*cos(t)-y*sin(t);
        let z=max(1.e-6,l.z+o.z);
        slope=(l.xy+o.xy)/(axes*z);
        rate=(dl.xy/axes-dl.z*slope)/z;
        A=max(1.e-8,dot(rate,rate));
        B=dot(rate,slope);
        if k==0 {t=clamp(t-clamp(B/A,-.3,.3),limits.x,limits.y);}
    }
    // For q(u)=A*u²+2*B*u+C, use A*C-B²=A+cross(rate,slope)².
    // The latter avoids cancellation at a grazing incidence.
    let C=1.+dot(slope,slope);
    let det=rate.x*slope.y-rate.y*slope.x;
    let d2=A+det*det;
    let d=sqrt(d2);
    let q=(A*(limits-t)+B)/d;
    let primitive=atan(q)+q/(1.+q*q);
    let integral=.5*A*(primitive.y-primitive.x)/(d2*d);
    // A tangent extrapolated too far can add a second, nonexistent peak.
    // Taper that control term on *both* sides of the subtraction.
    let trust=saturate(1.55*d2/(A*C)-.22);
    let f0=mix(vec3f(.04),a.base,a.metal);
    var conductor=a;
    conductor.base=f0;
    conductor.metal=1.;
    let peak=metalLight(conductor,o,l,vec3f(1.),0.)*(trust*cos(t)*C*C);
    var sum=peak*integral;
    for(var i=0u;i<2u;i++){
        let width=limits[i]-t;
        for(var j=0u;j<2u;j++){
            let u=width*select(.2113248654,.7886751346,j==1u);
            let dir=x*sin(t+u)+y*cos(t+u);
            let value=cos(t+u)*metalLight(a,o,dir,vec3f(1.),0.);
            let s=slope+rate*u;
            let divisor=1.+dot(s,s);
            sum+=.5*abs(width)*(value-peak/(divisor*divisor));
        }
    }
    return max(sum,vec3f(0.));
}

// One-sided rectangular emitter. U and V are perpendicular half edges,
// cross(U,V) points out of the luminous face. Supply linear radiance
// before solid-angle weighting. The source can straddle the horizon.
fn metalRectangle(a:Alloy,view:vec3f,offset:vec3f,U:vec3f,V:vec3f,radiance:vec3f)->vec3f {
    if dot(cross(U,V),offset)>=0. {return vec3f(0.);}
    let frame=mat3x3f(a.tangent,cross(a.normal,a.tangent),a.normal);
    let o=view*frame;
    let p=offset*frame;
    let u=U*frame;
    let v=V*frame;
    if o.z<=.0001 || p.z+abs(u.z)+abs(v.z)<=0. {return vec3f(0.);}
    // Slice parallel to the receiving horizon. In this direction, l.z
    // varies smoothly even on a tall light seen at a grazing angle.
    let face=normalize(cross(u,v));
    let depth=-dot(face,p);
    let axis=select(vec2f(face.y,-face.x),u.xy,dot(face.xy,face.xy)<1.e-10);
    let x=vec3f(normalize(axis),0.);
    let y=cross(face,x);
    let run=vec2f(dot(u,x),dot(v,x));
    let stepY=vec2f(dot(u,y),dot(v,y));
    let span=abs(stepY.x)+abs(stepY.y);
    let kink=abs(abs(stepY.x)-abs(stepY.y));
    let bottom=max(-span,-p.z/max(y.z,1.e-8));
    if bottom>=span {return vec3f(0.);}
    let mirror=vec3f(-o.xy,o.z);
    let focus=depth*dot(y,mirror)/max(.0001,-dot(face,mirror))-dot(p,y);
    let width=5.6*a.rough*a.rough*length(p);
    // Split also where the mirror meridian enters and leaves the panel.
    // On a tilted, thin lamp those events may be much closer together
    // than the corner heights alone suggest.
    let h=vec3f(o.y,-o.x,0.);
    let b=vec2f(dot(u,h),dot(v,h));
    let t=-dot(p,h);
    var range=vec2f(bottom);
    if abs(t)<abs(b.x)+abs(b.y) {
        let k=u32(abs(b.y)>abs(b.x));
        let j=1u-k;
        let r=(vec2f(t)+vec2f(-1.,1.)*abs(b[k]))/max(1.e-10,abs(b[j]));
        let w=clamp(r,vec2f(-1.),vec2f(1.))*select(1.,-1.,b[j]<0.);
        range=stepY[j]*w+stepY[k]*(t-b[j]*w)/b[k];
    }
    var cuts=array<f32,9>(bottom,-kink,kink,range.x,range.y,focus-width,focus,focus+width,span);
    for(var i=1u;i<8u;i++){
        let z=clamp(cuts[i],bottom,span);
        var j=i;
        while j>0u && cuts[j-1u]>z {cuts[j]=cuts[j-1u];j--;}
        cuts[j]=z;
    }
    let denom=select(vec2f(-1.),vec2f(1.),run>=vec2f(0.))*max(abs(run),vec2f(1.e-10));
    let edge=vec2f(dot(u,u),dot(v,v))/abs(denom);
    let grad=-stepY/denom;
    let axes=a.rough*a.rough*vec2f(1./(1.+a.aniso),1.+a.aniso);
    // Work in the local basis throughout, including the point evaluations.
    var local=a;
    local.normal=vec3f(0.,0.,1.);
    local.tangent=vec3f(1.,0.,0.);
    let knots=vec3f(-.774596669,0.,.774596669);
    let weights=vec3f(.555555556,.888888889,.555555556);
    var total=vec3f(0.);
    for(var i=1u;i<9u;i++){
        let halfWidth=.5*(cuts[i]-cuts[i-1u]);
        if halfWidth<=1.e-8 {continue;}
        for(var j=0u;j<3u;j++){
            let z=cuts[i-1u]+(1.+knots[j])*halfWidth;
            let start=grad*z-edge;
            let end=grad*z+edge;
            let origin=p+z*y;
            let dx=dot(origin,x);
            let foot=origin-x*dx;
            let r2=max(1.e-12,dot(foot,foot));
            let r=sqrt(r2);
            let limits=atan2(dx+vec2f(max(start.x,start.y),min(end.x,end.y)),vec2f(r));
            if limits.y<=limits.x {continue;}
            let beam=raArc(x,foot/r,limits,o,axes,local);
            total+=beam*(weights[j]*halfWidth*depth/r2);
        }
    }
    return radiance*saturate(total);
}

// A sphere seen from outside subtends a circular cap. As for the panel,
// integrate horizontal arcs so each row is wholly above the horizon.
// Substituting sin(theta)=k*sin(t) removes the square-root ends of the
// cap and preserves the solid angle even for a distant bead.
fn metalSphere(a:Alloy,view:vec3f,offset:vec3f,radius:f32,radiance:vec3f)->vec3f {
    let frame=mat3x3f(a.tangent,cross(a.normal,a.tangent),a.normal);
    let o=view*frame;
    let p=offset*frame;
    let dist=length(p);
    if radius<=0. || dist<=radius || o.z<=.0001 || p.z<=-radius {return vec3f(0.);}
    let k=radius/dist;
    let rim=sqrt(1.-k*k);
    let axis=p/dist;
    let x=normalize(select(vec3f(axis.y,-axis.x,0.),vec3f(1.,0.,0.),dot(axis.xy,axis.xy)<1.e-10));
    let y=cross(x,axis);
    let top=1.570796327;
    let bottom=asin(clamp(-p.z/radius,-1.,1.));
    let mirror=vec3f(-o.xy,o.z);
    let centre=atan2(dot(mirror,y),max(.000001,dot(mirror,axis)));
    let halfAngle=asin(k);
    let width=5.6*a.rough*a.rough;
    let slice=clamp(vec3f(centre)+vec3f(-width,0.,width),vec3f(-halfAngle),vec3f(halfAngle));
    let cuts=asin(clamp(sin(slice)/k,vec3f(-1.),vec3f(1.)));
    let axes=a.rough*a.rough*vec2f(1./(1.+a.aniso),1.+a.aniso);
    var local=a;
    local.normal=vec3f(0.,0.,1.);
    local.tangent=vec3f(1.,0.,0.);
    let knots=vec4f(-.861136312,-.339981044,.339981044,.861136312);
    let weights=vec4f(.347854845,.652145155,.652145155,.347854845);
    var total=vec3f(0.);
    var lo=bottom;
    let ends=vec4f(cuts,top);
    for(var i=0u;i<4u;i++){
        let hi=ends[i];
        if hi<=lo {continue;}
        let halfWidth=.5*(hi-lo);
        for(var j=0u;j<4u;j++){
            let t=lo+halfWidth*(1.+knots[j]);
            let s=k*sin(t);
            let c=sqrt(max(.0000001,1.-s*s));
            let z=k*cos(t);
            let extent=atan2(z,rim);
            let beam=raArc(x,axis*c+y*s,vec2f(-extent,extent),o,axes,local);
            total+=beam*(weights[j]*halfWidth*z/c);
        }
        lo=hi;
    }
    return radiance*saturate(total);
}

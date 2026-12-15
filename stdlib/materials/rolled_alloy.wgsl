// Include in a fragment stage with fn alloy_load(i:u32)->u32 for packAlloy().
// Supply the position, geometric normal and lights in the same object frame.
// Call all three material functions before divergent exits for derivatives.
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
    return unpack4x8unorm(alloy_load(start+i));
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
            response+=w[i]*t.ba;
        }else{
            response+=vec2f(w[i]*w[i]*max(0.,t.b-dot(t.rg,t.rg)),w[i]*t.a);
        }
    }
    if start<RA_WEAR {
        slope=(255.*slope-128.*(1.-w))/480.;
        response.x-=128./255.;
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
    let panel=finish==ENAMEL || finish==BLUED;
    let copper=finish==COPPER || finish==BRASS;
    let tool=finish==MACHINED || copper || finish==BLACKENED || finish==NICKEL;
    let soft=finish==LEATHER || finish==RUBBER;
    let primer=finish==PRIMER;
    let polish=select(0.,polished,(panel || tool) && !copper);

    // Contract normal derivatives against the inverse surface metric.
    // This keeps curvature and the chart bevel independent of camera roll.
    let dx=dpdx(p);
    let dy=dpdy(p);
    let nx=dpdx(gn);
    let ny=dpdy(gn);
    let du=dpdx(uv);
    let dv=dpdy(uv);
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
    i*=span.x*sign(uv.x);
    j*=span.y*sign(uv.y);
    let dist=max(vec2f(0.),1.-abs(uv))*span;
    let small=min(span.x,span.y);
    let radius=clamp(.12*small,.001,.007);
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
    let row=select(0.,smoothstep(.017,.036,max(dist.x,dist.y)),panel && small>.049 && max(span.x,span.y)<2.);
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
    let start=select(select(0u,87381u,tool),174762u,soft);
    let stamp=raDetail(start,p*scale+phase,dx*scale,dy*scale,w);
    let brush=raDetail(87381u,6.13*p-phase.yzx,6.13*dx,6.13*dy,w);
    let plate=stamp.response;
    let grain=brush.response;
    let joint=select(0.,smoothstep(.073,.24,-plate.x),panel);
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
        rough=plate.y+select(-.019,.015,enamel);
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

    let slope=relief*(1.-.42*polish)*(1.46*stamp.slope+.65*brush.slope)-.68*roll;
    let n=normalize(gn-(slope-gn*dot(gn,slope)));
    // The stock mips include lost grain energy. The analytic bevel and
    // geometric normal still require their own subpixel variance.
    let grad=sqrt(du*du+dv*dv)*span;
    let bevel=min(vec2f(1.),grad/radius)*min(vec2f(1.),4.*rounding);
    let variance=min(.044,.0833*(dot(nx,nx)+dot(ny,ny))+.029*dot(bevel,bevel)+.018*screw);
    rough=sqrt(sqrt(rough*rough*rough*rough+variance));
    let axis=select(vec3f(1,0,0),vec3f(0,0,1),abs(n.z)<.95);
    let aniso=select(select(0.,.42,panel),.69,tool)*(1.-smoothstep(.77,.94,abs(n.z)))*(1.-.58*polish);
    return Alloy(base,n,raTangent(n,axis),metal,rough,aniso,bakedAccess*(1.-.54*joint)*(1.-.54*seam)*(1.-.62*hole));
}

fn wearCoat(a:Alloy,p:vec3f,n:vec3f,chart:vec2f,strength:f32)->Alloy {
    let dx=dpdx(p);
    let dy=dpdy(p);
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

fn scoreAlloy(a:Alloy,p:vec3f,gn:vec3f,pigment:vec3f,chart:vec2f,strength:f32,polish:f32)->Alloy {
    let dx=dpdx(p);
    let dy=dpdy(p);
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

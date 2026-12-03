// Each relief chart is local XY in physical mm. The public evaluators blend
// orthogonal charts across curved specimens at the end of this module.
fn moss_chart(p: vec3f) -> vec2f { return 1000.*p.xy; }
fn moss_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }
fn moss_axis(angle: f32) -> vec2f { return vec2f(cos(angle),sin(angle)); }
fn moss_local(v: vec2f, axis: vec2f) -> vec2f {
    return vec2f(dot(v,axis),dot(v,vec2f(-axis.y,axis.x)));
}

// Gradient lobes group neighbouring shoots. Their shared depression is still
// present when a leaf is smaller than the footprint and its pigment averages out.
fn moss_bank(mm: vec2f) -> vec3f {
    let dx=noised2(mm/105.+3.);
    let dy=noised2(mm/113.-4.);
    let q=NOISE_ROT*mm/66.+.41*(2.*vec2f(dx.x,dy.x)-1.)+vec2f(3.6,1.7);
    let a=gradnoise2(q); let b=gradnoise2(1.67*NOISE_ROT*q+4.7);
    let c=gradnoise2(3.13*q-2.);
    let drift=gradnoise2(NOISE_ROT*mm/207.+vec2f(3.8,7.6));
    let g=1.52*a.yz+.58*1.67*(transpose(NOISE_ROT)*b.yz)+.16*3.13*c.yz;
    // Chain rule through both rows of the warped chart.
    let slope=transpose(NOISE_ROT)*(g/66.+.21*drift.yz/207.)+
        .82*(g.x*dx.yz/105.+g.y*dy.yz/113.);
    return vec3f(1.52*a.x+.58*b.x+.16*c.x+.21*drift.x,slope);
}
fn moss_ease_slope(lo: f32,hi: f32,x: f32) -> f32 {
    let t=saturate((x-lo)/(hi-lo));
    return 6.*t*(1.-t)/(hi-lo);
}

fn moss_finish(p: vec3f,n: vec3f,fp: f32,col: vec3f,h: f32,slope: vec2f,rough: f32,grit: f32) -> MicroSurface {
    return moss_finish_differentials(p,n,fp,col,h,slope,rough,grit,dpdx(p),dpdy(p));
}

fn moss_finish_differentials(p: vec3f,n: vec3f,fp: f32,col: vec3f,h: f32,
    slope: vec2f,rough: f32,grit: f32,px: vec3f,py: vec3f) -> MicroSurface {
    let scale=fp/max(1e-9,max(length(px),length(py)));
    let dx=1000.*px; let dy=1000.*py;
    let residual=mc_microrelief_differentials(moss_chart(p)/.72,1.,scale,
        dx.xy/.72,dy.xy/.72,dx,dy,vec2f(0));
    // Differentiate the load-bearing envelope in its physical chart. A
    // screen quad may straddle two disjoint parallax hits on a shoot tip.
    let g=vec3f(slope,0.);
    let micro=mc_normal_from_differentials(n,dx,dy,grit*residual.yz);
    let ng=normalize(micro-(g-dot(g,n)*n));
    var s=micro_surface_default(max(col,vec3f(.003)),ng);
    s.height_m=.001*(h+grit*residual.x);
    s.roughness=mc_fold_roughness(rough,grit*grit*residual.w);
    return s;
}

struct MossSprig { blade: f32, tip: f32, stem: f32, capsule: f32, axis: vec2f, slope: vec2f, cover: f32 }
// One generation of shoots. A rachis curves through paired, staggered pinnae.
// The outer envelope tapers both ends, including each pinna's projecting point.
fn moss_sprigs(mm: vec2f,pitch: f32,flow: f32,fp: f32,curl: f32) -> MossSprig {
    let q=mm/pitch; let cell=vec2i(floor(q));
    var s=MossSprig(0.,0.,0.,0.,moss_axis(flow),vec2f(0),0.);
    for(var y=-1;y<=1;y++) { for(var x=-1;x<=1;x++) {
        let k=cell+vec2i(x,y); let id=vec3i(k,17);
        let d=pitch*(q-mc_site(k,.9));
        let seed=lattice(id); let axis=moss_axis(flow+4.2*(seed-.5));
        let local=moss_local(d,axis);
        let len=pitch*(.56+.34*lattice(id+4))*(1.-.24*curl);
        let t=local.x/len;
        if abs(t)>1. { continue; }
        let arch=1.-t*t;
        let v=local.y-len*(.22+curl*.16)*(seed-.42)*(t*t-.35)-.11*len*sin(2.7*t+5.*seed);
        let span=pitch*(.25+.21*lattice(id+3))*arch*(1.12-.38*t);
        let u=abs(v)/max(.01,span);
        let leaf_pitch=pitch*(.082+.055*seed)*(1.+.14*curl);
        let insertion=local.x-abs(v)*(.28+.68*t+curl*.26)-(.08+curl*.65)*v*v/max(.13,span);
        let twist=.41*sin(2.8*t+seed*12.)+.24*sin(6.7*t+seed*7.);
        let rank=insertion/leaf_pitch+select(.41,0.,v>0.)+seed+twist;
        let node=floor(rank+.5);
        let bud=lattice(vec3i(k,i32(node)+78+select(0,64,v>0.)));
        let edge=u/(.66+.48*bud);
        let scale=fract(rank+.5)-.5;
        let profile=abs(scale);
        // Short pointed leaves overlap like shingles along each lateral branch.
        let phyllotaxy=4.8*edge+bud+.65*scale;
        let cusp=abs(2.*fract(phyllotaxy)-1.);
        let keel=1.-smoothstep(.20,.91,cusp);
        let half_width=(.16+.26*(1.-abs(2.*saturate(edge)-1.)))*(.70+.46*keel);
        let aa=.34*fp/leaf_pitch+.025;
        let blade=1.-smoothstep(.24*half_width,half_width+aa,profile);
        let end=1.-smoothstep(.69,1.04+.17*fp,edge);
        let pinna=blade*end*smoothstep(.0,.075,arch);
        let ridge=pinna*(.56+.28*keel+.16*bud);
        let midrib=(1.-smoothstep(.065,.26+.28*fp,abs(v)))*smoothstep(0.,.12,arch);
        let tip=pinna*saturate(.18+.52*edge+.44*t+.24*keel+.14*bud);
        let cover=arch*(1.-smoothstep(.2,1.12,edge))*(.45+.53*seed);
        s.cover=max(s.cover,cover);
        if ridge>s.blade {
            s.blade=ridge; s.tip=tip; s.axis=axis;
            // Fold each leaf about its insertion line. The two banks turn
            // towards opposite lights while the rachis stays fixed.
            s.slope=axis*(.28*scale/(half_width+.06)+.10*(keel-.5))*pinna
                +vec2f(-axis.y,axis.x)*sign(v)*(.11-.20*edge)*pinna;
        }
        s.stem=max(s.stem,midrib);
        // The seta grows out of the central shoot, then curves into its capsule.
        if seed>.78 && curl>.0 {
            let stalk_y=v-pitch*(.04+.21*t+.14*t*t);
            let stalk=(1.-smoothstep(.035,.10+.35*fp,abs(stalk_y)))*smoothstep(-.72,-.57,t)
                *(1.-smoothstep(.65,.71,t));
            let head=(local-vec2f(.67*len,local.y-stalk_y))/vec2f(.69,.29);
            s.capsule=max(s.capsule,max(.53*stalk,1.-smoothstep(.52,1.12,length(head))));
        }
    }}
    return s;
}

// Adjacent mats overgrow one another. An elongated cushion has a finite
// footprint and a rounded shoulder. Their sum leaves connecting peat gullies.
fn moss_cushions(mm: vec2f) -> vec3f {
    let spacing=77.; let q=mm/spacing+.31;
    let cell=vec2i(floor(q)); var cushion=vec3f(0);
    for(var y=-1;y<=1;y++) { for(var x=-1;x<=1;x++) {
        let k=cell+vec2i(x,y); let seed=lattice(vec3i(k,96));
        let axis=moss_axis(3.14*seed+1.3);
        let delta=moss_local((q-mc_site(k,.80))*spacing,axis);
        let radii=vec2f(61.+26.*seed,32.+17.*lattice(vec3i(k,12)));
        let d=delta/radii; let cap=max(0.,1.-dot(d,d));
        let gradient=-4.*cap*d/radii;
        cushion+=vec3f(cap*cap,axis*gradient.x+vec2f(-axis.y,axis.x)*gradient.y);
    }}
    return cushion-vec3f(.48,0,0);
}
fn moss_canopy(p: vec3f,n: vec3f,fp_m: f32,dry: f32) -> MicroSurface {
    return moss_canopy_differentials(p,n,fp_m,dry,dpdx(p),dpdy(p));
}

fn moss_canopy_differentials(p: vec3f,n: vec3f,fp_m: f32,dry: f32,dx: vec3f,dy: vec3f) -> MicroSurface {
    let mm=moss_chart(p); let fp=1000.*fp_m;
    let field=.74*moss_bank(mm)+.62*moss_cushions(mm); let bank=field.x;
    let bed=moss_noise(NOISE_ROT*mm/12.+7.);
    let crown=smoothstep(-.52,.74,bank+.076*bed);
    let turf=smoothstep(-.76,-.25,bank+.11*bed);
    let flow=2.1*moss_noise(mm/37.+6.)+.8*moss_noise(mm/15.-3.);
    let soil=moss_sprigs(transpose(NOISE_ROT)*mm+13.,2.6,2.3-flow,fp,dry);
    let lower=moss_sprigs(NOISE_ROT*mm+9.,4.6,1.5+flow,fp,dry);
    let upper=moss_sprigs(mm,9.2,flow,fp,dry);
    let tufts=.6*gradnoise2(mm/3.9+.26*bed).x+.40*gradnoise2(NOISE_ROT*mm/2.2+4.).x;
    // The sub-mm leaf margins merge before the shoots themselves disappear.
    // Preserve their mean coverage underneath the surviving shoot envelope.
    let keep=1.-smoothstep(.045,.51,fp);
    let sprig=max(.85*lower.blade,upper.blade);
    let cover=.12+.28*upper.cover+.14*lower.cover;
    let leaves=mix(cover,max(.62*soil.blade,sprig),keep);
    let tips=mix(.11,max(.63*lower.tip,upper.tip),keep);
    let stems=keep*max(.41*lower.stem,upper.stem);
    let seta=keep*upper.capsule;
    let peat=mix(vec3f(.026,.018,.010),vec3f(.066,.039,.019),
        keep*(.23*soil.blade+.26*lower.stem))*(.88+.14*bed);
    let depth=.84+.22*max(.58*lower.cover,upper.cover)+.07*soil.cover;
    let canopy=depth*mix(vec3f(.019,.044,.024),vec3f(.159,.249,.060),crown)*(.94+.18*tufts+.07*bed);
    let young=mix(vec3f(.068,.137,.044),vec3f(.262,.337,.079),crown);
    let bleached=smoothstep(.18,.96,crown+.13*bed);
    let mantle=mix(canopy,vec3f(.167,.134,.052)*(.94+.18*tufts),dry*bleached*.78);
    let growing=mix(young,mix(vec3f(.185,.075,.023),vec3f(.361,.239,.071),crown),dry*bleached);
    let foot=field.yz;
    let slope=foot*(19.8*moss_ease_slope(-.52,.74,bank+.076*bed)
        +5.2*moss_ease_slope(-.76,-.25,bank+.11*bed)+2.5);
    var color=mix(peat,mantle,turf);
    color=mix(color,growing,turf*min(1.,.69*leaves+.87*tips));
    color=mix(color,vec3f(.148,.057,.021),(.39*stems+.88*seta)*turf);
    let leaf_slope=.86*keep*turf*(upper.slope+.38*transpose(NOISE_ROT)*lower.slope);
    let needle_luster=turf*tips*(1.-.84*dry);
    let h=19.8*(crown-.5)+5.2*(turf-.5)+2.5*bank+.48*bed+
        turf*(.21*leaves+.12*tips+.09*stems+.40*seta+.45*tufts+.67*upper.cover);
    var s=moss_finish_differentials(p,n,fp_m,color,h,slope+leaf_slope,.72+.08*dry-.065*needle_luster,.013,dx,dy);
    s.ior=1.40; s.micro_ao=.82+.18*turf;
    s.anisotropy=.19*turf; s.tangent=vec3f(upper.axis,.12);
    s.sss_weight=(1.-.74*dry)*.17*tips*turf;
    s.sss_color=vec3f(.30,.67,.125); s.sss_radius_mm=1.45;
    return s;
}

// Distances to the two closest growth centres. Only their narrow contacts
// open through the dry cortex. A warped chart breaks the polygonal junctions.
fn moss_contacts(q: vec2f) -> vec2f {
    let cell=vec2i(floor(q)); var near=8.; var next=8.; var mineral=0.;
    for(var y=-1;y<=1;y++) { for(var x=-1;x<=1;x++) {
        let k=cell+vec2i(x,y); let d=q-mc_site(k,.86); let d2=dot(d,d);
        if d2<near { next=near; near=d2; mineral=lattice(vec3i(k,63)); }
        else { next=min(next,d2); }
    }}
    return vec2f(sqrt(next)-sqrt(near),mineral);
}

fn moss_lichen_chart(p: vec3f,n: vec3f,fp_m: f32) -> MicroSurface {
    let mm=moss_chart(p); let fp=fp_m*1000.;
    let field=moss_bank(mm+vec2f(19,37)); let bank=field.x;
    let weather=moss_noise(NOISE_ROT*mm/14.-3.);
    let fracture=bank+.072*weather+.024*moss_noise(mm/4.8);
    let joint=exp(-abs(fracture)*47.);
    let water=exp(-abs(fracture+.13)*2.6);
    let stone=gradnoise2(NOISE_ROT*mm/2.8+3.).x;
    let tide=smoothstep(-.34,.51,bank+.08*weather);
    let powder=.58*gradnoise2(mm/1.18+.56*weather).x+.42*gradnoise2(NOISE_ROT*mm/.57).x;
    let fleck=.56*gradnoise2(mm/3.7+.84*weather).x+.44*gradnoise2(mm/7.8-4.).x;
    let q=NOISE_ROT*mm/22.+2.8;
    var margin_slope=vec2f(0.); var fluting=0.;
    let cell=vec2i(floor(q));
    var colony=0.; var lip=0.; var pigment=0.;
    for(var y=-1;y<=1;y++) { for(var x=-1;x<=1;x++) {
        let k=cell+vec2i(x,y); let id=vec3i(k,54);
        let d=q-mc_site(k,.95); let seed=lattice(id);
        let theta=atan2(d.y,d.x);
        let ray=theta*(6.+floor(5.*seed))+1.7*sin(3.*theta+4.*seed)+.51*weather;
        let toes=.12*cos(ray)+.046*cos(2.*ray+.8)+.084*cos(3.*theta+2.);
        let radius=(.16+.69*tide+.16*water)*(.69+.49*seed);
        let r=radius*(1.+toes)+.071*weather+.045*fleck+.023*stone-length(d);
        let body=smoothstep(-.030-fp/55.,.064+fp/55.,r);
        if body>colony {
            colony=body; pigment=seed;
            // Radial furrows open between adjoining marginal lobes and close
            // again inside the older, areolate centre.
            fluting=smoothstep(.39,.85,length(d)/radius)*smoothstep(.27,.90,-cos(ray))*
                smoothstep(.035,.11,r)*body;
        }
        let ledge=body*exp(-abs(r-.05)*15.);
        if ledge>lip {
            lip=ledge; margin_slope=transpose(NOISE_ROT)*(-d)/max(.012,length(d))*ledge;
        }
    }}
    let crust=colony*smoothstep(-.53,-.06,bank+.17*weather+.042*stone);
    let centres=moss_contacts(NOISE_ROT*mm/1.85+.67*vec2f(fleck,stone));
    let keep=1.-smoothstep(.12,.91,fp);
    let plate=smoothstep(.018,.19+.13*fp,centres.x);
    let fissure=(1.-plate)*keep*crust*(.22+.51*smoothstep(-.55,.4,weather));
    let mineral=(centres.y-.5)*plate*keep;
    let rock=mix(vec3f(.060,.081,.091),vec3f(.226,.240,.225),tide)+
        vec3f(.084,.070,.051)*mineral+.022*stone+.016*weather+.023*fleck;
    let calcium=smoothstep(-.57,.65,weather+.75*fleck+.2*(pigment-.5));
    let cortex=mix(vec3f(.245,.284,.208),vec3f(.333,.343,.308),calcium)
        +.027*weather+.018*mineral+.036*fleck;
    let discs=smoothstep(.77,.93,centres.y)*smoothstep(.22,.63,centres.x)*keep
        *smoothstep(-.02,.43,fleck+.23*weather);
    let col=mix(rock*(1.-.24*joint),cortex+.035*lip-.041*fluting-.052*fissure+.039*powder*keep-.112*discs,crust);
    let h=5.1*bank+.81*weather-1.26*joint*(1.-.8*crust)+.11*stone+.12*mineral+
        crust*(.88+.23*lip-.21*fluting)-.13*fissure;
    var s=moss_finish(p,n,fp_m,col,h,5.1*field.yz+.12*transpose(NOISE_ROT)*noised2(NOISE_ROT*mm/14.-3.).yz+.30*margin_slope*crust,mix(.48,.846+.048*pigment,crust),.014);
    s.coat=.16*water*(1.-crust); s.coat_rough=.33;
    return s;
}

struct MossFall { body: f32, spine: f32, tint: f32, slope: vec2f }
// A broken cedar spray retains several rows of appressed scales. Single needles
// and long snapped twigs have different aspect ratios and broken ends.
fn moss_fall(mm: vec2f,pitch: f32,fp: f32,fan: f32,woody: f32) -> MossFall {
    let q=mm/pitch; let cell=vec2i(floor(q));
    var z=MossFall(0.,0.,0.,vec2f(0));
    for(var y=-1;y<=1;y++) { for(var x=-1;x<=1;x++) {
        let k=cell+vec2i(x,y); let id=vec3i(k,78); let seed=lattice(id);
        let axis=moss_axis(6.28318*seed);
        let d=moss_local(pitch*(q-mc_site(k,.97)),axis);
        let t=d.x/(pitch*(.42+.55*lattice(id+8)));
        if abs(t)>=1. { continue; }
        let v=d.y-pitch*(.02+.08*seed)*(t*t-.3);
        let knots=sin(6.4*t+seed*5.)+.42*sin(13.2*t+seed);
        let base=mix(.26+.26*seed,.86+.67*seed,woody)*(1.+woody*.18*knots);
        let leaf=pitch*(.07+.085*seed)*(1.-t*t);
        let step_mm=1.1+.86*seed;
        let seam=abs(fract((d.x-.62*abs(v))/step_mm+.45*step(0.,v))-.5);
        let branch=(1.-smoothstep(.26,.43,seam))*fan;
        let radius=base*(1.-(.52-.36*woody)*t)+leaf*branch;
        let edge=smoothstep(-.18-.34*fp,.41+.34*fp,radius-abs(v))
            *smoothstep(0.,.07+.2*fp/pitch,1.-abs(t));
        if edge>z.body {
            z.body=edge; z.spine=edge*(1.-smoothstep(0.,radius+.15,abs(v)));
            z.tint=seed;
            z.slope=-vec2f(-axis.y,axis.x)*clamp(v/radius,-1.,1.)*edge;
        }
    }}
    return z;
}
fn moss_humus_chart(p: vec3f,n: vec3f,fp_m: f32) -> MicroSurface {
    let mm=moss_chart(p); let fp=1000.*fp_m;
    let drainage=vec2f(.72*mm.x+.33*mm.y,1.07*mm.y-.52*mm.x)+vec2f(152.,-81.);
    let field=moss_bank(drainage); let bank=field.x;
    let clod=moss_noise(mm/12.7+7.1);
    let raised=smoothstep(-.51,.56,bank+.09*clod);
    let deposit=smoothstep(-.47,.60,bank+.24*clod);
    let needles=moss_fall(NOISE_ROT*mm+33.,7.1,fp,0.,0.);
    let fans=moss_fall(mm,17.,fp,1.,0.);
    let buried=moss_fall(NOISE_ROT*mm+11.,10.3,fp,1.,0.);
    let sticks=moss_fall(mm+47.,58.,fp,0.,1.);
    let keep=1.-smoothstep(.17,.88,fp);
    let needle=deposit*mix(.12,needles.body,keep);
    let fan=deposit*fans.body; let old=deposit*buried.body;
    let humified=smoothstep(-.37,.35,clod+.56*bank);
    let stick=sticks.body*(.43+.52*deposit);
    let silt=moss_contacts(mm/1.5+vec2f(.32*clod,.19*sin(mm.y*.64)));
    let quartz=smoothstep(.72,.92,silt.y)*smoothstep(.06,.49,silt.x)*bandlimit_weight(1.,fp/1.5);
    let rot=NOISE_ROT*mm; let fibre=gradnoise2(rot/vec2f(1.3,3.9)+.6*clod).x;
    let crumb=.69*gradnoise2(mm/3.4+.51*clod).x+.31*fibre;
    let earth=6.2*moss_ease_slope(-.51,.56,bank+.09*clod)+2.5;
    let g=earth*field.yz;
    let slope=vec2f(.72*g.x-.52*g.y,.33*g.x+1.07*g.y);
    let mud=mix(vec3f(.014,.010,.008),vec3f(.156,.090,.043),raised)*(.96+.18*crumb+.09*clod);
    var col=mix(mud,mix(vec3f(.052,.029,.015),vec3f(.124,.071,.034),buried.tint),.64*old);
    col=mix(col,mix(vec3f(.084,.050,.028),vec3f(.203,.117,.048),needles.tint)*(.87+.21*humified),.70*needle);
    col=mix(col,mix(vec3f(.099,.047,.021),vec3f(.237,.112,.051),fans.tint),.88*fan);
    col=mix(col,mix(vec3f(.068,.047,.030),vec3f(.167,.103,.062),sticks.tint),stick);
    col+=.019*quartz*vec3f(.94,.94,1.);
    let wet=(1.-raised)*(1.-max(stick,max(needle,max(old,fan))));
    let h=6.2*(raised-.5)+2.5*bank+(.22+.74*raised)*clod+.055*quartz+(.28+.55*raised)*crumb+
        .18*needle+fan*(.23+.14*fans.spine)+stick*(.80+.39*sticks.spine);
    var s=moss_finish(p,n,fp_m,col,h,slope+.26*stick*sticks.slope+.12*fan*fans.slope+.07*old*transpose(NOISE_ROT)*buried.slope,mix(.80,.47,wet),mix(.018,.006,wet));
    s.ior=1.46; s.coat=.32*wet; s.coat_rough=.37;
    return s;
}

fn moss_at(p: vec3f,n: vec3f,fp: f32,finish: u32) -> MicroSurface {
    switch finish {
        case 0u: { return moss_canopy(p,n,fp,0.); }
        case 1u: { return moss_canopy(p,n,fp,1.); }
        case 2u: { return moss_lichen_chart(p,n,fp); }
        default: { return moss_humus_chart(p,n,fp); }
    }
}

fn moss_material(p: vec3f,n: vec3f,fp: f32,finish: u32) -> MicroSurface {
    // Chart choice depends on the geometric normal. Coordinates stay in
    // object space when the camera moves. Axis-aligned slabs use one chart.
    let a=abs(n); let square=a*a; let weights=square*square*square;
    if weights.x+weights.y<.000001 { return moss_at(p,n,fp,finish); }
    var total=0.; var result=micro_surface_default(vec3f(0),n);
    for(var axis=0u;axis<3u;axis++) {
        let w=weights[axis];
        if w<.000001 { continue; }
        var q=p; var ng=n;
        if axis==0u { q=p.yzx; ng=n.yzx; }
        if axis==1u { q=p.zxy; ng=n.zxy; }
        var s=moss_at(q,ng,fp,finish);
        if axis==0u { s.normal=s.normal.zxy; s.tangent=s.tangent.zxy; }
        if axis==1u { s.normal=s.normal.yzx; s.tangent=s.tangent.yzx; }
        if total==0. { result=s; total=w; continue; }
        total+=w; let t=w/total;
        result.base_color=mix(result.base_color,s.base_color,t);
        result.normal=mix(result.normal,s.normal,t);
        result.height_m=mix(result.height_m,s.height_m,t);
        let r=vec2f(result.roughness,s.roughness); let alpha=r*r;
        result.roughness=sqrt(sqrt(mix(alpha.x*alpha.x,alpha.y*alpha.y,t)));
        result.anisotropy=mix(result.anisotropy,s.anisotropy,t);
        // A fibre axis has no polarity. Align signs before interpolation.
        let tangent=select(-s.tangent,s.tangent,dot(result.tangent,s.tangent)>=0.);
        result.tangent=mix(result.tangent,tangent,t);
        result.coat=mix(result.coat,s.coat,t);
        result.sss_weight=mix(result.sss_weight,s.sss_weight,t);
        result.micro_ao=mix(result.micro_ao,s.micro_ao,t);
    }
    result.normal=normalize(result.normal);
    result.coat_normal=result.normal;
    result.bent_normal=result.normal;
    return result;
}

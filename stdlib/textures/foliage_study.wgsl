// Leaf coordinates and relief below are in millimetres. margin is positive
// inside the blade. u runs along its midrib, v is signed distance across it.
struct LeafBlade {
    uv: vec2f, margin: f32, span: f32, width: f32, seed: f32,
    arch: f32, maturity: f32, stem: f32, level: f32, layers: f32
}
fn leaf_rotate(p: vec2f, a: f32) -> vec2f {
    let cs=vec2f(cos(a),sin(a));
    return vec2f(dot(p,cs),dot(p,vec2f(-cs.y,cs.x)));
}
fn leaf_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }

// A pair of staggered pinnae leaves a short exposed length of rachis.
// Solve for the attachment before measuring the gap between adjacent pinnae.
fn fern_blade(q: vec2f, pitch: f32, layer: f32, seed: f32, dry: f32, fp: f32) -> LeafBlade {
    let length_mm=pitch*(1.94+.62*seed);
    let t=saturate(.5+q.y/length_mm);
    let bend=pitch*(.075*sin(t*4.4+seed*6.)+.065*(2.*t-1.)*(2.*t-1.));
    let ax=q.x-bend;
    let cy=q.y+.5*length_mm;
    let envelope=pow(max(.001,sin(3.14159*t)),.68);
    let reach=pitch*(.39+.17*seed)*envelope;
    let spacing=pitch*(.085+.032*seed);
    let u=abs(ax);
    let sweep=(.25+.27*t)*u+.0009*u*u+1.2*sin(t*13.+seed*8.);
    let attach=(cy-sweep)/spacing+select(.38,0.,ax>0.);
    let id=floor(attach+.5);
    let rndleaf=lattice(vec3i(i32(seed*65535.),i32(id),31));
    let span=max(3.,reach*(.83+.17*rndleaf));
    let along=clamp(u/span,0.,1.);
    let v=(attach-id)*spacing-2.15*(rndleaf-.5)*sin(3.14159*along);
    let heel=1.3*exp(-abs(along-.14)*10.)*smoothstep(-1.,1.,v);
    let halfw=spacing*(.42+.055*rndleaf)*pow(max(0.,sin(3.14159*pow(along,.76))),.70)+heel;
    let phase=fract(u/1.52+seed+.085*sin(u/3.4));
    let saw=min(phase/.81,(1.-phase)/.19);
    let tooth=(.25+.32*dry)*(.5+(saw-.5)*bandlimit_weight(1.,fp/1.52));
    let split=dry*2.4*smoothstep(.38,.85,leaf_noise(vec2f(u/3.7,id)));
    let d=min(halfw-abs(v)+tooth-split,span-u);
    let stalk=(1.15-.62*t)-u;
    let margin=min(max(stalk,d),min(t,1.-t)*length_mm-.75);
    let folded=1.-saturate(abs(v)/max(.8,halfw));
    let arch=dry*1.6*along*along+.98*folded*(1.-.65*along)+1.7*envelope-2.*along+1.6*sin(along*3.+seed*5.)+v*(.16+.21*rndleaf)+1.1*layer;
    return LeafBlade(vec2f(u,v),margin,span,max(.8,halfw),seed+.16*rndleaf,arch,
        .28+.41*envelope+.22*seed-.23*along,smoothstep(-.55,.55,stalk-d),layer,0.);
}

// The local origin is the centre of a blade or trifoliate rosette.
fn broad_blade(q: vec2f, pitch: f32, layer: f32, seed: f32, sorrel: bool, dry: f32, fp: f32) -> LeafBlade {
    var span=pitch*(.82+.32*seed);
    var u=q.y+span*.5;
    var v=q.x-2.9*sin(u/span*3.9+seed);
    var halfw=0.;
    var heart=1e4;
    if sorrel {
        // Three obcordate leaflets meet at the petiole. The distal notch
        // splits the rounded shoulders; the shared proximal end is narrow.
        let angle=atan2(q.y,q.x);
        let sector=floor((angle+1.047198)/2.094395);
        let fan=leaf_rotate(q,sector*2.094395);
        u=fan.x; v=fan.y;
        span=pitch*(.49+.050*sin(sector*3.2+seed*17.));
        let x=v/(.57*span);
        let y=2.22*u/span-1.;
        let x23=pow(max(.00001,abs(x)),.666667);
        let implicit_shape=1.-x*x-y*y+x23*y;
        heart=span*.28*implicit_shape;
        halfw=span*.57*max(.12,sin(saturate(u/span)*2.35));
    } else {
        let t=saturate(u/span);
        halfw=span*(.28+.035*seed)*pow(max(0.,sin(3.14159*pow(t,.79))),.83);
    }
    let t=saturate(u/span);

    let scuff=(.8+2.8*dry)*smoothstep(.30,.71,leaf_noise(vec2f(u/3.3+seed*17.,sign(v))));
    let serr=.35*(1.+dry)*(.5+(fract(u/2.35)-.5)*bandlimit_weight(1.,fp/2.35));
    let d=select(min(min(u,span-u),halfw-abs(v)-scuff-serr),heart,sorrel);
    let crossv=clamp(v/max(2.,halfw),-1.,1.);
    let camber=sin(3.14159*t)*(1.-crossv*crossv);
    let arch=2.9*camber+(seed-.46)*.13*v+.018*u+dry*3.6*crossv*crossv+1.15*layer;
    return LeafBlade(vec2f(u,v),d,span,max(1.,halfw),seed,arch,
        .20+.38*seed+.32*camber,0.,layer,0.);
}

// An older, sheltered blade has its own curved rib behind the exposed
// leaves. Carry its height through the next lip for a finite shadow slope.
fn leaf_ground(mm: vec2f) -> LeafBlade {
    let q=leaf_rotate(mm,.84)+vec2f(21.*leaf_noise(mm/47.),15.*leaf_noise(mm/62.+3.));
    let v=25.*leaf_noise(q/vec2f(33,79));
    return LeafBlade(vec2f(q.y,v),18.,89.,28.,.31,-2.1+.55*leaf_noise(mm/32.),.25,0.,0.,0.);
}
fn leaf_over(under: LeafBlade, top: LeafBlade) -> LeafBlade {
    if top.margin<=0. { return under; }
    var b=top;
    let cover=smoothstep(0.,1.15,top.margin);
    // A crossed blade must climb over the earlier surface even when its tip droops.
    let rise=max(0.,top.arch-under.arch-.73);
    b.arch=under.arch+.73*cover+rise*smoothstep(0.,6.8,top.margin);
    b.layers=under.layers+cover;
    return b;
}

// Search adjacent sites too: a frond can cross a bin with its rachis intact.
// The anisotropic search bounds enclose the whole rotated frond plus site jitter.
fn leaf_stratum(mm: vec2f, pitch: f32, layer: f32, kind: u32, density: f32, fp: f32, under: LeafBlade) -> LeafBlade {
    let fern=kind==0u || (kind==3u && layer<3.5);
    let box=pitch*select(vec2f(1.),vec2f(1.57,1.62),fern);
    let centre=vec2i(floor(mm/box+.5));
    var blade=under;
    for (var j=-1;j<=1;j++) { for (var i=-1;i<=1;i++) {
        let site=vec3i(centre+vec2i(i,j),i32(layer*19.));
        let seed=lattice(site);
        let stand=vec2f(site.xy)*box;
        let crowd=.5+.5*leaf_noise(stand/248.+vec2f(layer,9.));
        if seed>mix(density,1.,crowd) { continue; }
        let jitter=vec2f(lattice(site+vec3i(0,0,53)),lattice(site+vec3i(0,0,111)))-.5;
        let local=mm-(vec2f(site.xy)+.94*jitter)*box;
        if any(abs(local)>box*vec2f(.95)) { continue; }
        let turn=lattice(site+vec3i(0,0,23))-.5;
        let scale=pitch*(.85+.21*lattice(site+vec3i(0,0,9)));
        let dry=select(0.,1.,kind==3u);
        if fern {
            let q=leaf_rotate(local,6.28318*turn);
            blade=leaf_over(blade,fern_blade(q,scale,layer,seed,dry,fp));
        } else {
            let q=leaf_rotate(local,6.28318*turn);
            blade=leaf_over(blade,broad_blade(q,scale,layer,seed,kind==2u,dry,fp));
        }
    }}
    return blade;
}

struct LeafFinish {
    shade: vec3f, face: vec3f, fiber: vec3f, trans: vec3f,
    rough: f32, coat: f32, scatter: f32, radius: f32, dry: f32, dew: f32, net: f32
}
fn leaf_layout(mm: vec2f, kind: u32, fp: f32) -> LeafBlade {
    // Curl of a smooth potential is divergence-free before the finite displacement.
    let roots=mm+select(vec2f(0),vec2f(26.,98.),kind==0u);
    let drift=gradnoise2(roots/687.+vec2f(3.7,-1.9)).yz;
    let q=roots+66.*vec2f(drift.y,-drift.x)+36.*vec2f(leaf_noise(roots/431.+4.),leaf_noise(roots/1090.-2.));
    var leaf=leaf_ground(q);
    if kind==0u {
        leaf=leaf_stratum(leaf_rotate(q,1.85)-vec2f(18,52),78.,.4,1u,.9,fp,leaf);
    }
    leaf=leaf_stratum(leaf_rotate(q,-.87)+vec2f(17,65),92.,1.,kind,1.,fp,leaf);
    leaf=leaf_stratum(leaf_rotate(q,1.13)+vec2f(59,-37),106.,2.,kind,.82,fp,leaf);
    leaf=leaf_stratum(leaf_rotate(q,.36)+vec2f(8,20),130.,3.,kind,.65,fp,leaf);
    if kind==3u {
        leaf=leaf_stratum(leaf_rotate(q,-.52)+vec2f(61,41),138.,3.6,kind,.64,fp,leaf);
    }
    return leaf;
}
// Box-filter an exponential rib across the physical footprint. The second
// moment minus the squared mean slope is the unresolved variance for GGX.
fn leaf_rib(distance: f32, width: f32, fp: f32) -> vec2f {
    let aperture=max(.04,fp);
    let ends=distance+vec2f(-.5,.5)*aperture;
    let e=exp(-abs(ends)/width);
    let F=sign(ends)*(1.-e);
    let G=sign(ends)*(1.-e*e);
    let slope=(e.y-e.x)/aperture;
    return vec2f(width*(F.y-F.x)/aperture,max(0.,(G.y-G.x)/(2.*width*aperture)-slope*slope));
}
fn leaf_tissue(mm: vec2f,kind: u32,f: LeafFinish,fp: f32) -> MicroSurface {
    return leaf_chart_tissue(mm,kind,f,fp,leaf_layout(mm,kind,fp),false);
}

// The study lays out its own blades. A mesh can supply the same anatomy
// directly in physical millimetres, with a full radial fan for peltate pads.
fn leaf_chart_tissue(mm: vec2f,kind: u32,f: LeafFinish,fp: f32,b: LeafBlade,radial: bool) -> MicroSurface {
    let blade=smoothstep(0.,.86,b.layers);
    let u=b.uv.x; let v=b.uv.y;
    let t=saturate(select(u,length(b.uv),radial)/b.span);
    let across=saturate(select(abs(v),length(b.uv),radial)/b.width);
    let w=.25+.72*(1.-t);
    let midrib=leaf_rib(v,w,fp);
    let spine=select(blade*midrib.x,0.,radial);
    let pitch=clamp(b.span*.095,2.4,9.8);
    let curve=.64*abs(v)+(.006+.015*f.net)*v*v+.22*pitch*sin(u/(pitch*1.8)+b.seed*11.)+.08*v*sin(u/12.);
    // Sorrel veins fan out from the petiole; the other blades carry arcing laterals.
    // An integer number of spokes closes the full circle without a seam.
    let angle=atan2(v,select(max(.6,u),u+1e-6,radial));
    let fan=angle*select(1./.205,19./6.2831853,radial)+.24*across*sin(4.1*t+b.seed);
    let fanned=kind==2u || radial;
    let phase=select((u-curve)/pitch+.21*sign(v)+.16*sin(t*13.+b.seed*7.),fan,fanned);
    let vein_pitch=select(pitch,max(.8,select(.205,6.2831853/19.,radial)*length(b.uv)),fanned);
    let dist=abs(fract(phase+.5)-.5)*vein_pitch;
    let fork=abs(fract(phase+.5+.28*smoothstep(.25,.89,across))-.5)*vein_pitch;
    let side=leaf_rib(dist,.14+.018*pitch,fp);
    let branch=leaf_rib(fork,.21,fp);
    let attachment=select(1.,smoothstep(.06,.26,across)*smoothstep(.06,.19,t),fanned);
    let side_mask=blade*attachment*bandlimit_weight(1.,fp/vein_pitch)*(.9-.59*across);
    let fork_mask=.5*smoothstep(.26,.72,across);
    let veins=side_mask*(side.x+fork_mask*branch.x);
    let areole=abs(fract(v/3.8+.29*sin(phase*6.283)+.44*leaf_noise(vec2f(u/3.9,v/3.6))+.5)-.5)*3.8;
    let loops=smoothstep(.07,.24,dist/pitch)*(.7+.3*sin(phase*8.));
    let mesh=blade*f.net*.61*exp(-areole/.22)*loops*smoothstep(.05,.38,across)*bandlimit_weight(1.,fp/2.5);
    let fiber=saturate(spine+.68*veins+mesh+b.stem*.85);
    let cut=1.-smoothstep(.1,1.3,b.margin);
    let wrinkle=leaf_noise(vec2f(u/8.,v/2.1)+b.seed*25.)*bandlimit_weight(1.,fp/2.1);
    let leafiness=b.level/3.;
    // Neighboring fronds share a crown, with overlapping shoulders at two scales.
    let bank=mm+vec2f(22.*leaf_noise(mm/124.+3.),25.*leaf_noise(mm/147.-7.));
    let stand=bank/array(vec2f(74.,81.),vec2f(51.8),vec2f(94.,79.),vec2f(51.8))[kind];
    let ridge=.88*gradnoise2(leaf_rotate(stand,.53)+2.7).x
        +.72*gradnoise2(leaf_rotate(stand,-.82)*.78-5.1).x
        +.48*gradnoise2(leaf_rotate(stand,1.12)*1.56+7.2).x;
    let fleck=leaf_noise(mm/113.+vec2f(-11.,2.));
    let age=saturate(.69*b.maturity+.23*leafiness+.52*ridge+.13*fleck+.10);
    let shelter=.79+.21*leafiness;
    let compound=select(1.,0.,kind==1u || kind==2u);
    let crown=exp2(ridge*(2.95+1.40*compound));
    let cells=vec2f((u-.53*abs(v))/3.3,v/1.8);
    let fabric=leaf_noise(cells+2.6*b.seed)*bandlimit_weight(1.,fp/1.8);
    let tissue=leaf_noise(mm/5.8+.32*fabric)*bandlimit_weight(1.,fp/5.8);
    let fold=smoothstep(-.45,.55,sin(.15*u+b.seed*8.))*(.45+.55*across);
    let curl=f.dry*fold*across*across;
    let stain=f.dry*smoothstep(-.25,.58,leaf_noise(mm/19.)+.23*wrinkle);
    let dapple=mix(vec3f(1),vec3f(.74,.47,.28),stain*.69);
    var color=mix(f.shade,f.face,age*age)*shelter;
    color=mix(color,f.fiber,(.28+.32*f.dry)*fiber*leafiness);
    color=mix(color,color*vec3f(1.17,.85,.66),curl*.66);
    color*=dapple*crown*(1.+(.068+.095*f.dry)*fabric+.092*tissue)*(1.-cut*(.14+.30*f.dry));
    let drop_cell=vec2i(floor(mm/7.));
    let drop_seed=lattice(vec3i(drop_cell,49));
    let drop_pos=vec2f(.25+.5*drop_seed,.25+.5*lattice(vec3i(drop_cell,61)));
    let r=.22+.76*drop_seed;
    let dist_mm=length(7.*(fract(mm/7.)-drop_pos));
    let bead=blade*f.dew*smoothstep(.66,.90,drop_seed-.20*fleck)*saturate(1.-dist_mm*dist_mm/(r*r))
        *bandlimit_weight(1.,fp/(2.*r))*smoothstep(1.,3.,b.margin);
    let lip=1.-smoothstep(.1,3.5,b.margin);
    let edge=smoothstep(0.,1.25,b.margin);
    let fold_mm=.46*wrinkle*across*f.dry+.32*mesh;
    let accent=edge*(1.18*spine+.64*veins+.61*b.stem+fold_mm+.90*bead);
    let gain=select(2.27,1.74+.26*f.dry,compound>.5);
    let form=1.36+.25*f.dry;
    let h=(10.+3.*compound)*ridge+gain*(form*b.arch+1.17*accent)+(.17+.38*f.dry)*lip;
    var s=micro_surface_default(min(color,vec3f(.9)),vec3f(0,0,1));
    s.height_m=h*.001;
    s.ior=1.44; s.roughness=f.rough+.044*(1.-age)-.14*bead;
    s.coat=f.coat*(.50+.50*age)+.42*bead;
    s.coat_rough=select(.31,.38,kind==0u)-.18*bead;
    let resolved=1.17*gain*edge;
    // A single directional rib contributes half its slope variance per isotropic GGX axis.
    let missed=.5*resolved*resolved*(select(1.18*1.18*blade*blade*midrib.y,0.,radial)
        +.64*.64*side_mask*side_mask*(side.y+fork_mask*fork_mask*branch.y));
    s.roughness=mc_fold_roughness(s.roughness,missed);
    s.coat_rough=mc_fold_roughness(s.coat_rough,missed);
    // Reflected pigment can vary strongly across a crown. The absorption
    // length must still distinguish a thin lamina from a thick vein at the rim.
    let anatomy=max(b.stem,smoothstep(.14,.76,spine+.99*veins+.47*mesh));
    let lamina=.18+.14*saturate(.58*(1.-age)+.28*f.dry+.14*across);
    let vein_mm=mix(.95,1.65,max(spine,b.stem));
    let extra=mix(.63,1.36,.32+.41*b.seed+.27*f.dry);
    let layers=saturate(b.layers-1.);
    s.thickness_mm=mix(2.45,mix(lamina,vein_mm,anatomy)+extra*layers,smoothstep(0.,.85,b.layers));
    // Crowns shelter the low growth. This varies at shoot scale in both
    // studios; the thickness above controls the direct rear-light path.
    let exposure=smoothstep(-.42,.40,ridge+.12*leafiness);
    s.micro_ao=mix(select(.32,.16,kind==0u),1.,exposure);
    s.sss_radius_mm=f.radius;
    // Young crowns transmit more green light. Multiple pigmented cell layers
    // in the shaded backing absorb the rear strip even between plant silhouettes.
    let chlorophyll=clamp(exp2(-4.2*ridge-.32*(age-.5))+.50*(1.-blade),.34,3.6);
    s.sss_color=pow(f.trans,vec3f(chlorophyll));
    s.sss_weight=f.scatter+(.055-.023*f.dry)*(age-.5);
    return s;
}
// At occlusions a screen quad can straddle distant leaves. Differentiate
// the physical chart at fixed offsets before projecting onto the 3D tangent.
fn leaf_surface(p: vec3f,n: vec3f,fp_m: f32,kind: u32,f: LeafFinish) -> MicroSurface {
    let point=1000.*p; let mm=point.xy; let fp=fp_m*1000.;
    let dx=vec2f(.16,0.);
    let offsets=array(vec2f(0),dx,-dx,dx.yx,-dx.yx);
    var gradient=vec2f(0);
    var s: MicroSurface;
    for (var i=0u;i<5u;i++) {
        let tap=leaf_tissue(mm+offsets[i],kind,f,fp);
        if i==0u { s=tap; }
        gradient+=offsets[i]*tap.height_m;
    }
    gradient*=500./(dx.x*dx.x);
    let scale=fp_m/max(1e-9,max(length(dpdx(p)),length(dpdy(p))));
    let micro=mc_microrelief(mm/.73,point,.010+.010*f.dry,scale);
    let fabric_n=mc_reconstruct_normal(point,n,vec2f(0),micro.yz);
    // Project the chart gradient directly. A parallax hit near an occlusion can
    // have a singular screen Jacobian even though both chart slopes are finite.
    let chart=vec3f(gradient,0.);
    s.normal=normalize(fabric_n/max(1e-5,dot(fabric_n,n))-(chart-n*dot(chart,n)));
    s.coat_normal=s.normal;
    s.bent_normal=s.normal;
    s.height_m+=micro.x*.001;
    s.roughness=mc_fold_roughness(s.roughness,micro.w);
    return s;
}
fn leaf_finish(kind: u32) -> LeafFinish {
    switch kind {
        case 0u: { return LeafFinish(vec3f(.030,.082,.030),vec3f(.12,.30,.069),
        vec3f(.135,.216,.074),vec3f(.125,.445,.040),.50,.38,.58,.71,0.,0.,0.); }
        case 1u: { return LeafFinish(vec3f(.011,.039,.027),vec3f(.040,.153,.071),
        vec3f(.19,.26,.12),vec3f(.120,.41,.042),.46,.46,.54,.65,0.,1.,1.); }
        case 2u: { return LeafFinish(vec3f(.039,.094,.026),vec3f(.19,.38,.066),
        vec3f(.31,.41,.12),vec3f(.23,.54,.062),.54,.05,.62,.59,0.,0.,.31); }
        default: { return LeafFinish(vec3f(.045,.014,.006),vec3f(.232,.073,.021),
        vec3f(.033,.012,.005),vec3f(.59,.245,.042),.72,0.,.31,.68,1.,0.,.6); }
    }
}

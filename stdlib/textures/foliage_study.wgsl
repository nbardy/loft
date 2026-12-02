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
fn fern_blade(mm: vec2f, pitch: f32, layer: f32, dry: f32, fp: f32) -> LeafBlade {
    let bend=leaf_noise(mm/119.+layer);
    let x=mm.x+23.*bend+8.*sin(mm.y*.022+.9*bend);
    let col=floor(x/pitch+.5);
    let ax=x-col*pitch;
    let cy=mm.y+pitch*lattice(vec3i(i32(col),11,9));
    let length_mm=2.95*pitch;
    let row=floor(cy/length_mm+.5);
    let seed=lattice(vec3i(i32(col),i32(row),23+i32(layer)));
    let t=fract(cy/length_mm+.5);
    let envelope=pow(max(.001,sin(3.14159*t)),.55);
    let reach=pitch*(.42+.055*seed)*envelope;
    let u=abs(ax);
    let spacing=pitch*(.092+.019*seed);
    let sweep=(.25+.27*t)*u+.0009*u*u+1.2*sin(t*13.+seed*8.);
    let attach=(cy-sweep)/spacing+select(.38,0.,ax>0.);
    let id=floor(attach+.5);
    let rndleaf=lattice(vec3i(i32(col),i32(id),31));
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
    let arch=1.9*envelope-1.5*along+.8*sin(along*3.+seed*5.)+v*(.09+.13*rndleaf)+.68*layer;
    return LeafBlade(vec2f(u,v),margin,span,max(.8,halfw),seed+.16*rndleaf,arch,
        .28+.41*envelope+.22*seed-.23*along,smoothstep(-.55,.55,stalk-d),layer,0.);
}

// Offset strata expose older plates between young ones. Each leaf closes
// inside its own rotated cell, so a wrap can occur only outside its margin.
fn broad_blade(mm: vec2f, pitch: f32, layer: f32, sorrel: bool, dry: f32, fp: f32) -> LeafBlade {
    let cell=vec2i(floor(mm/pitch+.5));
    let seed=lattice(vec3i(cell,i32(layer)+37));
    var q=(fract(mm/pitch+.5)-.5)*pitch;
    q=leaf_rotate(q,(seed-.5)*3.1);
    var span=pitch*(.78+.11*seed);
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
        span=pitch*(.40+.035*sin(sector*3.2+seed*17.));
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
    let arch=2.9*camber+(seed-.46)*.13*v+.018*u+dry*2.8*crossv*crossv+1.15*layer;
    return LeafBlade(vec2f(u,v),d,span,max(1.,halfw),seed,arch,
        .20+.38*seed+.32*camber,0.,layer,0.);
}

// An older, sheltered blade has its own curved rib behind the exposed
// leaves. Carry its height through the next lip for a finite shadow slope.
fn leaf_ground(mm: vec2f) -> LeafBlade {
    let q=leaf_rotate(mm,.84)+13.*leaf_noise(mm/35.);
    let v=(fract(q.x/51.+.21*sin(q.y/42.))-.5)*51.;
    return LeafBlade(vec2f(q.y,v),14.,79.,27.,.31,-2.+.7*leaf_noise(mm/22.),.35,0.,0.,0.);
}
fn leaf_over(under: LeafBlade, top: LeafBlade) -> LeafBlade {
    if top.margin<=0. { return under; }
    var b=top;
    let cover=smoothstep(0.,1.8,top.margin);
    b.arch=mix(under.arch,top.arch,cover);
    b.layers=under.layers+cover;
    return b;
}
fn fern_layers(mm: vec2f, dry: f32, fp: f32) -> LeafBlade {
    let low=fern_blade(leaf_rotate(mm,-.73)+vec2f(32,90),93.,1.,dry,fp);
    let mid=fern_blade(leaf_rotate(mm,1.18)+vec2f(64,-105),125.,2.,dry,fp);
    let high=fern_blade(leaf_rotate(mm,.39)+vec2f(9,22),148.,3.,dry,fp);
    return leaf_over(leaf_over(leaf_over(leaf_ground(mm),low),mid),high);
}
fn broad_layers(mm: vec2f, sorrel: bool, dry: f32, fp: f32) -> LeafBlade {
    let low=broad_blade(leaf_rotate(mm,-.81)+vec2f(13,58),81.,1.,sorrel,dry,fp);
    let mid=broad_blade(leaf_rotate(mm,1.04)+vec2f(49,-27),105.,2.,sorrel,dry,fp);
    let high=broad_blade(leaf_rotate(mm,-.38)+vec2f(5,11)+8.*vec2f(leaf_noise(mm/70.),leaf_noise(mm/83.+4.)),118.,3.,sorrel,dry,fp);
    return leaf_over(leaf_over(leaf_over(leaf_ground(mm),low),mid),high);
}

struct LeafFinish {
    shade: vec3f, face: vec3f, fiber: vec3f, trans: vec3f,
    rough: f32, coat: f32, scatter: f32, radius: f32, dry: f32, dew: f32, net: f32
}
fn leaf_layout(mm: vec2f, kind: u32, fp: f32) -> LeafBlade {
    switch kind {
      case 0u: { return fern_layers(mm,0.,fp); }
      case 1u: { return broad_layers(mm,false,0.,fp); }
      case 2u: { return broad_layers(mm,true,0.,fp); }
      default: {
        let fallen=broad_blade(leaf_rotate(mm,-.86)+vec2f(62,49),148.,3.4,false,1.,fp);
        return leaf_over(fern_layers(mm,1.,fp),fallen);
      }
    }
}
fn leaf_tissue(mm: vec2f,kind: u32,f: LeafFinish,fp: f32) -> MicroSurface {
    let b=leaf_layout(mm,kind,fp);
    let u=b.uv.x; let v=b.uv.y;
    let t=saturate(u/b.span); let across=saturate(abs(v)/b.width);
    let w=.19+.61*(1.-t);
    // Preserve the rib's integrated width when a tap covers both sides.
    let rib_width=max(w,.48*fp);
    let spine=(w/rib_width)*exp(-abs(v)/rib_width);
    let pitch=clamp(b.span*.095,2.4,9.8);
    let curve=.64*abs(v)+(.006+.015*f.net)*v*v+.22*pitch*sin(u/(pitch*1.8)+b.seed*11.)+.08*v*sin(u/12.);
    let phase=(u-curve)/pitch+.21*sign(v);
    let dist=abs(fract(phase+.5)-.5)*pitch;
    let fork=abs(fract(phase+.5+.28*smoothstep(.25,.89,across))-.5)*pitch;
    let veins=(exp(-dist/(.11+.016*pitch))+.50*exp(-fork/.19)*smoothstep(.26,.72,across))
        *bandlimit_weight(1.,fp/pitch)*(.9-.59*across);
    let areole=abs(fract(v/3.8+.29*sin(phase*6.283)+.44*leaf_noise(vec2f(u/3.9,v/3.6))+.5)-.5)*3.8;
    let loops=smoothstep(.07,.24,dist/pitch)*(.7+.3*sin(phase*8.));
    let mesh=f.net*.61*exp(-areole/.22)*loops*smoothstep(.05,.38,across)*bandlimit_weight(1.,fp/2.5);
    let fiber=saturate(spine+.68*veins+mesh+b.stem*.85);
    let cut=1.-smoothstep(.1,1.3,b.margin);
    let wrinkle=leaf_noise(vec2f(u/8.,v/2.1)+b.seed*25.)*bandlimit_weight(1.,fp/2.1);
    let leafiness=b.level/3.;
    // Neighboring fronds rise together over a crown. Sampling both sides
    // of its shoulder bounds the wavelength of the elevation and young growth.
    let canopy=leaf_rotate(mm,.53)/54.+.34*vec2f(leaf_noise(mm/84.+3.),leaf_noise(mm/97.-7.));
    let ridge=.5*(leaf_noise(canopy+2.7)-leaf_noise(canopy+vec2f(3.63,3.15)));
    let age=saturate(.69*b.maturity+.23*leafiness+.45*ridge+.10);
    let shelter=.79+.21*leafiness;
    let compound=select(1.,0.,kind==1u || kind==2u);
    let crown=exp2(ridge*(1.60+2.00*compound));
    let cells=vec2f((u-.53*abs(v))/3.3,v/1.8);
    let fabric=leaf_noise(cells+2.6*b.seed)*bandlimit_weight(1.,fp/1.8);
    let tissue=leaf_noise(mm/5.8+.32*fabric)*bandlimit_weight(1.,fp/5.8);
    let fold=smoothstep(-.45,.55,sin(.15*u+b.seed*8.))*(.45+.55*across);
    let curl=f.dry*fold*across*across;
    let stain=f.dry*smoothstep(-.25,.58,leaf_noise(mm/19.)+.23*wrinkle);
    let dapple=mix(vec3f(1),vec3f(.74,.47,.28),stain*.69);
    var color=mix(f.shade,f.face,age*age)*shelter;
    color=mix(color,f.fiber,(.60+.29*f.dry)*fiber*leafiness);
    color=mix(color,color*vec3f(1.17,.85,.66),curl*.66);
    color*=dapple*crown*(1.+(.068+.095*f.dry)*fabric+.092*tissue)*(1.-cut*(.14+.30*f.dry));
    let drop_cell=vec2i(floor(mm/7.));
    let drop_seed=lattice(vec3i(drop_cell,49));
    let drop_pos=vec2f(.25+.5*drop_seed,.25+.5*lattice(vec3i(drop_cell,61)));
    let r=.18+.65*drop_seed;
    let dist_mm=length(7.*(fract(mm/7.)-drop_pos));
    let bead=f.dew*smoothstep(.63,.8,drop_seed)*saturate(1.-dist_mm*dist_mm/(r*r))
        *bandlimit_weight(1.,fp/(2.*r))*smoothstep(1.,3.,b.margin);
    let lip=1.-smoothstep(.1,3.5,b.margin);
    let h=(6.8+4.2*compound)*ridge+.63*b.arch-.053*min(18.,abs(v))+.29*spine+.11*veins+.18*b.stem
        +(.11+.65*f.dry)*lip+.19*f.dry*wrinkle+1.55*curl+.40*bead;
    var s=micro_surface_default(min(color,vec3f(.9)),vec3f(0,0,1));
    s.height_m=h*.001;
    s.ior=1.44; s.roughness=f.rough+.044*(1.-age)-.14*bead;
    s.coat=f.coat*(.50+.50*age)+.42*bead;
    s.coat_rough=.31-.14*bead;
    // Reflected pigment can vary strongly across a crown. The absorption
    // length must still distinguish a thin lamina from a thick vein at the rim.
    s.sss_color=f.trans*(.83+.15*age+.045*ridge);
    let lamina=mix(.22,.42,f.dry)+.06*(1.-age);
    let tissue_mm=lamina+1.12*fiber+1.85*saturate(b.layers-1.);
    s.thickness_mm=mix(2.4,tissue_mm,smoothstep(0.,.7,b.layers));
    s.sss_radius_mm=.15*f.radius*(1.-.43*fiber)*(1.+.18*cut);
    s.sss_weight=f.scatter*(1.-.49*fiber)*(.78+.22*leafiness);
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
    let micro=mc_microrelief(mm/.73,point,.004+.005*f.dry,scale);
    let dh=vec2f(dot(gradient,dpdx(mm)),dot(gradient,dpdy(mm)));
    s.normal=mc_reconstruct_normal(point,n,dh,micro.yz);
    s.height_m+=micro.x*.001;
    s.roughness=mc_fold_roughness(s.roughness,micro.w);
    return s;
}
fn leaf_finish(kind: u32) -> LeafFinish {
    switch kind {
        case 0u: { return LeafFinish(vec3f(.011,.042,.021),vec3f(.039,.162,.050),
        vec3f(.135,.216,.074),vec3f(.11,.46,.075),.46,.40,.145,5.0,0.,0.,0.); }
        case 1u: { return LeafFinish(vec3f(.011,.039,.027),vec3f(.040,.153,.071),
        vec3f(.19,.26,.12),vec3f(.12,.42,.10),.46,.46,.15,4.2,0.,1.,1.); }
        case 2u: { return LeafFinish(vec3f(.039,.094,.026),vec3f(.19,.38,.066),
        vec3f(.31,.41,.12),vec3f(.44,.68,.13),.57,.033,.48,6.1,0.,0.,.31); }
        default: { return LeafFinish(vec3f(.045,.014,.006),vec3f(.232,.073,.021),
        vec3f(.033,.012,.005),vec3f(.52,.24,.058),.73,0.,.12,4.5,1.,0.,.6); }
    }
}

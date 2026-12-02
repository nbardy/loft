// Slab coordinates and relief are in mm. A continuous oblique chart keeps the
// threads registered across the sphere and the three faces of the inspection ridge.
const CS_SKEW = vec2f(.38,-.29);
fn cs_mm(p: vec3f) -> vec2f { return 1000.*(p.xy+p.z*CS_SKEW); }
fn cs_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }
fn cs_surface(n: vec3f,base: vec3f,h: f32,g: vec2f,r: f32,variance: f32,t: vec2f) -> MicroSurface {
    let grad=vec3f(g,dot(g,CS_SKEW));
    let ng=normalize(n-(grad-n*dot(grad,n)));
    var s=micro_surface_default(base,ng);
    s.height_m=.001*h;
    s.roughness=mc_fold_roughness(r,variance);
    // The material tangent lies along a chart iso-line, including on the side wall.
    let across=vec2f(-t.y,t.x);
    s.tangent=cross(vec3f(across,dot(across,CS_SKEW)),n);
    return s;
}

// Hanging yarn bundles share a slowly drifting suspension line. In each bay a
// rounded catenary pulls the weft down, opening a valley below the neighboring crest.
fn cs_drape(q: vec2f) -> vec2f {
    let drift=gradnoise2(q/184.+vec2f(4.13,1.46)).x;
    let span=q.x+.21*q.y+35.*sin(q.y*.004+.6)+51.*drift
        +16.*sin(q.x/57.+q.y/217.)+16.*cs_noise(q/137.+9.);
    let valley=OP_TAU*(span/141.+.083*sin(q.y/75.-q.x/160.));
    let crown=.5+.5*cos(valley);
    let sag=cosh(.96*sin(OP_PI*span/166.))-1.;
    let v=q.y+.32*q.x+89.*sag;
    let gather=.50+.50*cs_noise(q/vec2f(111.,152.)+1.);
    let pleat=(6.4+7.8*gather)*(crown*1.65+crown*crown*.62-1.)
        +4.9*gather*sin(v*.045+.7)+2.2*drift;
    return vec2f(pleat,crown);
}

// Two beating sheds exchange which yarn sits on top; the slub adds girth along
// just one length of warp. Filter the yarn and retain its rejected slope moment.
struct CsYarn { height: f32, slope: vec2f, pigment: f32, variance: f32 }
fn cs_yarn(q: vec2f,pitch: f32,spacing: vec2f,amp: f32) -> CsYarn {
    let bent=q+vec2f(.47*cs_noise(q/vec2f(6.,19.))+.12*cs_noise(q/2.9),
        .39*cs_noise(q/vec2f(17.,5.)+9.)+.09*cs_noise(q/2.3+4.));
    let uv=bent/spacing;
    let yarn=floor(uv+.5);
    let slub=vec2f(cs_noise(vec2f(yarn.x*.83,uv.y*.055)),
                    cs_noise(vec2f(uv.x*.049,yarn.y*.73)+4.));
    let radius=vec2f(.435)+.092*slub;
    let across=(uv-yarn)/radius;
    let cap=max(vec2f(0),1.-across*across);
    let keep=vec2f(bandlimit_weight(1.,pitch/spacing.x),bandlimit_weight(1.,pitch/spacing.y));
    // Opposite sheds: only the upper yarn crests at a crossing. The flatter
    // underpass disappears behind it, then resurfaces on the next pick.
    let shed=cos(OP_PI*uv.x)*cos(OP_PI*uv.y);
    let top=vec2f(.64+.35*shed,.64-.35*shed);
    let h=cap*top*(1.+.32*slub);
    let blend=smoothstep(-.10,.10,h.x-h.y);
    let cover=mix(h.y,h.x,blend);
    let envelope=vec2f(blend,1.-blend)*(1.+.32*slub)*top;
    let g=keep*envelope*(-2.*across)/(radius*spacing)*step(vec2f(.0001),cap);
    let color=mix(slub.y,slub.x,blend)*.58+1.5*(cover-.45);
    let rej=amp*amp*dot(vec2f(1.)/(spacing*spacing),1.-keep*keep)*1.65;
    return CsYarn(amp*(cover-.45)*min(keep.x,keep.y),amp*g,color*min(keep.x,keep.y),rej);
}
fn cs_linen(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let q=cs_mm(p); let d=cs_drape(q); let e=.24;
    let g=vec2f(cs_drape(q+vec2f(e,0)).x-d.x,cs_drape(q+vec2f(0,e)).x-d.x)/e;
    let turn=.086+.056*cos(q.y/121.);
    let loom=vec2f(q.x+.086*q.y+6.8*sin(q.y/121.),q.y-.09*q.x);
    let y=cs_yarn(loom,1000.*fp,vec2f(.84,.69),.031);
    let hem=q.y+33.+6.*sin(q.x/43.)+6.5*cs_noise(q/52.)+2.*cs_noise(q/5.7);
    let wick=(1.-smoothstep(-6.,10.+5.*cs_noise(q/vec2f(2.8,12.)),hem))*(.36+.64*exp(-abs(hem)/36.));
    let sage=.5+.5*cs_noise(q/70.+3.);
    let base=mix(vec3f(.48,.369,.246),vec3f(.295,.306,.206),sage)
        *(.83+.20*d.y+.14*y.pigment)*(1.-.37*wick);
    let g2=vec2f(y.slope.x-.09*y.slope.y,turn*y.slope.x+y.slope.y);
    var s=cs_surface(n,base,d.x+y.height,g+g2,.78-.14*wick,y.variance,vec2f(-turn,1));
    s.ior=1.46;
    s.thickness_mm=mix(.33,.56,wick);
    s.sss_weight=.19;
    s.sss_color=vec3f(.76,.66,.49);
    s.sss_radius_mm=.62;
    return s;
}

struct CsBorder { h: f32, gold: f32, t: vec2f }
// Bend two laid cords around each other. The shorter, dark couching stitches
// cross the cord at intervals and pinch both its relief and its metal coverage.
fn cs_border(q: vec2f,pitch: f32) -> CsBorder {
    let u=q.x+.18*q.y;
    let y=q.y-.22*q.x-5.*sin(u/44.)-1.5*cs_noise(q/68.);
    let phase=OP_TAU*u/29.;
    let bend=5.7*sin(phase);
    let rail=abs(abs(y)-9.6);
    let arc=abs(abs(y-bend)-.84);
    let leaf=abs(abs(y)-2.8-3.8*(.5+.5*cos(phase)));
    let motif=min(rail,min(arc,leaf+1.25*smoothstep(-.45,.6,sin(phase))));
    let rad=.405;
    let w=max(.10,.56*pitch);
    // The integrated thread width is retained for coarse footprints.
    let gold=(1.-smoothstep(max(0.,rad-w),rad+w,motif))*min(1.,2.*rad/(rad+w));
    let coil=.5+.5*cos(OP_TAU*(u/.74+.35*y))*bandlimit_weight(1.,pitch/.74);
    let tie=gold*(1.-smoothstep(.10,max(.31,.55*pitch),abs(fract(u/4.7)-.5)*4.7));
    let body=gold*(.88+.12*coil)-.31*tie;
    let t=select(vec2f(1.,.22+1.23*cos(phase)),vec2f(1.,.22),rail<arc);
    return CsBorder(.23*body,body,t);
}
fn cs_silk(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let q=cs_mm(p); let pitch=fp*1000.; let e=.23;
    let d=cs_drape(.86*q+vec2f(24.,38.));
    let border=cs_border(q,pitch);
    let gx=cs_drape(.86*(q+vec2f(e,0))+vec2f(24.,38.)).x-d.x;
    let gy=cs_drape(.86*(q+vec2f(0,e))+vec2f(24.,38.)).x-d.x;
    let g=(.78*vec2f(gx,gy)+vec2f(cs_border(q+vec2f(e,0),pitch).h,cs_border(q+vec2f(0,e),pitch).h)-border.h)/e;
    let twill=normalize(vec2f(1.,.49+.13*sin(q.y/49.)));
    let uv=(q+.19*vec2f(cs_noise(q/4.9),cs_noise(q/7.1+3.)))/vec2f(.38,.34);
    let cell=floor(uv+.5);
    let floats=cos((OP_TAU/3.)*(cell.x-cell.y));
    let cap=max(vec2f(0),1.-4.*(uv-cell)*(uv-cell));
    let facing=mix(cap.y,cap.x,smoothstep(-.54,.06,floats));
    let keep=bandlimit_weight(1.,pitch/.34);
    let twill_grain=(facing-.61)*keep;
    let tie=cs_noise(q/vec2f(2.2,.70)+2.)*bandlimit_weight(1.,pitch/.70);
    let dye=mix(vec3f(.010,.017,.051),vec3f(.085,.132,.223),d.y)
        *(1.+.085*twill_grain+.037*tie);
    let base=mix(dye,vec3f(.62,.353,.103),border.gold);
    let gl=select(vec2f(0,-8.*(uv.y-cell.y)/.34),vec2f(-8.*(uv.x-cell.x)/.38,0),floats>0.);
    var s=cs_surface(n,base,.78*d.x+border.h+.0025*twill_grain,g+gl*.0025*keep,
        mix(.425,.38,border.gold),.00013*(1.-keep*keep),mix(twill,border.t,border.gold));
    s.metallic=border.gold; s.anisotropy=mix(.76,.38,border.gold); s.ior=1.54;
    return s;
}

struct CsStrap { h: f32, edge: f32, stitch: f32, crease: f32, wear: f32, cover: f32 }
struct CsSeam { h: f32, edge: f32, stitch: f32, cover: f32 }
fn cs_seam(u: f32,v: f32,width: f32,pitch: f32) -> CsSeam {
    let side=abs(v)-width;
    let cover=1.-smoothstep(-1.3,1.1,side);
    let edge=exp(-abs(side+1.8)/2.1);
    let groove=side+4.8;
    let seam=exp(-groove*groove/1.4);
    let along=(fract((u+sign(v)*1.3)/5.4)-.5)*5.4;
    let crosswise=groove-.17*along-.14*cs_noise(vec2f(u/5.4,sign(v)));
    let capsule=length(vec2f(max(0.,abs(along)-1.52),crosswise));
    let w=max(.12,.46*pitch);
    let stitch=cover*(1.-smoothstep(max(0.,.42-w),.42+w,capsule))*min(1.,.84/(.42+w));
    let crown=cos(OP_PI*clamp(v/width,-1.,1.)*.5);
    return CsSeam(cover*(1.8+2.1*crown)+.24*edge-.29*seam+.28*stitch,edge,stitch,cover);
}
fn cs_strap(q: vec2f,pitch: f32) -> CsStrap {
    let x=dot(q,vec2f(.854,.52)); let y=dot(q,vec2f(-.52,.854));
    let upper=cs_seam(x,y+16.+8.*sin(x/104.)+3.*cs_noise(q/127.),30.,pitch);
    let lower=cs_seam(y,x+90.+13.*sin(y/76.),23.,pitch);
    let fold=gradnoise2(vec2f(x/107.,y/73.)+vec2f(3.6,1.2)).x;
    let ease=.52+.43*cs_noise(q/112.+1.8);
    let stress=(.55+.65*ease)*sin(y/20.8+.68*sin(x/74.)+2.55*fold+2.1*cs_noise(q/131.));
    let fatigue=.18+.82*smoothstep(-.23,.30,gradnoise2(q/78.+2.6).x);
    let crease=exp(-abs(stress+.39)*8.)*fatigue;
    let cover=max(upper.cover,lower.cover);
    let wear=.5+.40*stress+.17*fold;
    let h=5.5*fold+4.1*stress+upper.h+lower.h*(1.-.72*upper.cover)-.65*crease;
    return CsStrap(h,mix(lower.edge,upper.edge,upper.cover),
        mix(lower.stitch,upper.stitch,upper.cover),crease,wear,cover);
}
fn cs_hide(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let q=cs_mm(p); let pitch=fp*1000.; let a=cs_strap(q,pitch); let e=.23;
    let g=(vec2f(cs_strap(q+vec2f(e,0),pitch).h,cs_strap(q+vec2f(0,e),pitch).h)-a.h)/e;
    let grain=gradnoise2(q/vec2f(1.93,1.17)+.47*vec2f(cs_noise(q/4.),cs_noise(q/6.+8.)));
    let crack=abs(grain.x); let keep=bandlimit_weight(1.,pitch/1.17);
    let pebble=keep*(smoothstep(.015,.29,crack)-.54);
    let ggrain=keep*.062*sign(grain.x)*grain.yz/vec2f(1.93,1.17);
    let oil=.5+.5*cs_noise(q/vec2f(49.,35.)+4.);
    let chestnut=mix(vec3f(.056,.016,.007),vec3f(.197,.079,.034),.74*a.wear+.26*oil);
    let base=mix(chestnut*(1.+.10*pebble-.20*a.edge+.23*a.cover)+a.crease*vec3f(.026,.014,.008),
        vec3f(.37,.239,.105),a.stitch);
    var s=cs_surface(n,base,a.h+.036*pebble,g+ggrain,mix(.50-.13*a.edge+.12*a.crease,.56,a.stitch),.0011*(1.-keep*keep),vec2f(.854,.52));
    s.coat=(.12+.31*a.edge)*(1.-a.crease)*(1.-a.stitch); s.coat_rough=.27; s.ior=1.49;
    return s;
}

struct CsBlade { h: f32, inside: f32, bevel: f32, hone: f32, scale: f32, pit: f32 }
fn cs_blade(q: vec2f) -> CsBlade {
    let u=dot(q,vec2f(.42,.907));
    let v=dot(q,vec2f(.907,-.42));
    let d=v+19.-.00065*u*u+.025*u;
    let width=83.*max(0.,1.-(u+60.)*(u+60.)/(715.*715.));
    let nick=.63*smoothstep(.30,.63,cs_noise(vec2f(u/1.7,3.)))*smoothstep(.16,.57,cs_noise(vec2f(u/8.,7.)));
    let inside=smoothstep(-.32,.32,d-nick)*(1.-smoothstep(width-.6,width+.6,d))*smoothstep(.4,3.,width);
    let taper=clamp(width/58.,.045,1.);
    let land=23.*taper;
    let bevel=(1.-smoothstep(land-.34,land+.34,d))*inside;
    let hone=(1.-smoothstep(2.15*taper-.13,2.15*taper+.13,d))*inside;
    let drift=vec2f(cs_noise(q/112.+2.),cs_noise(q/137.-4.));
    let plate=1.36*gradnoise2(NOISE_ROT*q/vec2f(42.,63.)+.53*drift+1.8).x
        +.6*cs_noise(q/vec2f(51.,64.)+.74*drift+1.9);
    let peen=1.9*gradnoise2(q/vec2f(7.3,5.2)+.76*vec2f(plate,cs_noise(q/15.+3.))).x;
    let pit=smoothstep(.24,.78,peen)*(.65+.35*cs_noise(q/2.9));
    let body=1.95*plate-.20*pit+.075*peen;
    // Small changes of face angle move the broad reflector along the grind.
    // Give the narrow hone its own angle so it stays continuous through a pass.
    let angle=.025+.098*sin(u/18.7+1.2*sin(u/91.)+.35*plate);
    let slope=angle*clamp(d,0.,land)+(.309-angle)*clamp(d,0.,2.15*taper);
    let fuller=exp(-abs(d-.72*width)/4.3);
    let h=mix(-4.6+.52*plate-.028*pit,1.1+slope+smoothstep(land,land+4.,d)*(body-2.2*fuller),inside);
    return CsBlade(h,inside,bevel,hone,plate,pit);
}
// Finite overlapping hammer contacts. The gradient belongs to the blow that
// actually recessed this point; the untouched margins retain their dark scale.
fn cs_hammer(q: vec2f) -> vec3f {
    let uv=q/vec2f(6.3,5.1); let id=vec2i(floor(uv)); var hit=vec3f(0);
    for (var j=-1;j<=1;j++) { for (var i=-1;i<=1;i++) {
        let key=id+vec2i(i,j); let off=uv-mc_site(key,.94);
        let r=.39+.35*lattice(vec3i(key,24)); let skew=.67*(lattice(vec3i(key,83))-.5);
        let v=vec2f(off.x+skew*off.y,off.y*1.25)/r;
        let cap=max(0.,1.-dot(v,v));
        let depth=.061+.113*lattice(vec3i(key,43)); let h=-depth*cap*cap;
        if h<hit.x {
            let g=4.*depth*cap*vec2f(v.x,skew*v.x+1.25*v.y)/(r*vec2f(6.3,5.1));
            hit=vec3f(h,g);
        }
    }}
    return hit;
}
fn cs_steel(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let q=cs_mm(p); let a=cs_blade(q); let pitch=fp*1000.; let e=.18;
    let g=(vec2f(cs_blade(q+vec2f(e,0)).h,cs_blade(q+vec2f(0,e)).h)-a.h)/e;
    let axis=normalize(vec2f(.71,.70)); let crosswise=vec2f(-axis.y,axis.x);
    let b=noised2(vec2f(dot(q,axis)/8.6,dot(q,crosswise)/.32)+.14*cs_noise(q/6.8));
    let keep=bandlimit_weight(1.,pitch/.32);
    let scratch=(b.x-.5)*keep; let gain=.0041*a.bevel;
    let peen=cs_hammer(q); let raw=a.inside-a.bevel;
    let oxide=cs_noise(q/1.27+2.*a.pit)*bandlimit_weight(1.,pitch/1.27);
    let temper=.5+.5*a.scale;
    let iron=mix(vec3f(.040,.046,.062),vec3f(.104,.111,.125),temper)
        *(1.-.32*a.pit+.49*peen.x+.09*oxide);
    let wear=smoothstep(-.70,.72,a.scale);
    let anvil=mix(vec3f(.037,.043,.049),vec3f(.060,.067,.075),wear);
    let base=mix(mix(anvil,iron,a.inside),mix(vec3f(.42,.48,.54),vec3f(.84,.88,.91),a.hone)*(1.+.13*scratch),a.bevel);
    let r=mix(mix(.60,clamp(.52+.058*a.scale+.041*a.pit,.45,.62),a.inside),mix(.37+.03*a.scale,.154,a.hone)+mix(.095,.037,a.hone)*scratch,a.bevel);
    var s=cs_surface(n,base,a.h+raw*peen.x+gain*scratch,g+raw*peen.yz+gain*keep*b.z*crosswise/.32,
        r,.373*gain*gain/(.32*.32)*(1.-keep*keep),axis);
    s.metallic=mix(mix(.38,.80,a.inside),1.,a.bevel); s.anisotropy=mix(.08,.51-.28*a.hone,a.bevel);
    return s;
}

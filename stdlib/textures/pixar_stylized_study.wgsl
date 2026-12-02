// The chart is local XY in mm. Carry Z into the cut so the pattern continues
// through the sides of the specimen. The same projection serves both studios.
fn craft_chart(p: vec3f) -> vec2f { return 1000.*(p.xy+p.z*vec2f(.32,-.19)); }
fn craft_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }
fn craft_cut(p: vec2f,a: vec2f,b: vec2f) -> f32 {
    let ab=b-a;
    return length(p-a-ab*saturate(dot(p-a,ab)/dot(ab,ab)));
}
fn craft_surface(p: vec3f,n: vec3f,fp: f32,color: vec3f,h: f32,r: f32,
                 fibre_chart: vec2f,amplitude: f32,extra_variance: f32) -> MicroSurface {
    let point=1000.*p;
    let scale=1000.*fp/max(.00001,max(length(dpdx(point)),length(dpdy(point))));
    let jet=mc_microrelief(fibre_chart,point,amplitude,scale);
    let normal=mc_reconstruct_normal(point,n,vec2f(dpdx(h),dpdy(h)),jet.yz);
    var s=micro_surface_default(color,normal);
    s.height_m=.001*(h+jet.x);
    s.roughness=mc_fold_roughness(r,jet.w+extra_variance);
    return s;
}

// Jitter the sites in two dimensions. Varying the density before the cut
// produces occasional broad faces and tight clusters with no shared course.
fn carved_panel(mm: vec2f, pitch: f32) -> McCrystal {
    let warp=vec2f(craft_noise(mm/262.+5.4),craft_noise(NOISE_ROT*mm/224.-8.1));
    let chipped=vec2f(craft_noise(mm/51.+9.1),craft_noise(mm/47.-4.6));
    return mc_polycrystal(NOISE_ROT*mm+54.*warp+4.8*chipped+vec2f(47,31),pitch,.96);
}
// Circular arcs on the bowl meet chisel flats at the flame tip.
fn hearth_hook(p: vec2f) -> f32 {
    let arc=abs(length(p-vec2f(-1.,-2.))-12.);
    let bowl=select(100.,arc,p.y< -2.);
    var d=min(bowl,craft_cut(p,vec2f(-13,-2),vec2f(-9,6)));
    d=min(d,craft_cut(p,vec2f(-9,6),vec2f(0,17)));
    d=min(d,craft_cut(p,vec2f(0,17),vec2f(3,7)));
    d=min(d,craft_cut(p,vec2f(3,7),vec2f(7,3)));
    d=min(d,craft_cut(p,vec2f(11,-2),vec2f(11,4)));
    return d;
}
fn hand_sculpted_clay_stone(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=craft_chart(p);
    let cut=mat2x2f(.68199836,-.73135370,.73135370,.68199836)*mm;
    let panel=carved_panel(cut,152.);
    let wash=craft_noise(mm/460.+vec2f(2.6,5.1));
    let drift=craft_noise(NOISE_ROT*mm/52.+3.6);
    let facet=craft_noise(mm/84.+2.3);
    let joint=smoothstep(-.56,.58,.66*facet+.38*wash+.26*drift);
    let face=smoothstep(-.8,16.+8.*joint,panel.edge_dist_mm);
    let worn=exp(-abs(panel.edge_dist_mm-9.)/6.);
    let tilt=panel.offset_mm*vec2f(.071+.049*panel.cell_id_hash,.072-.17*panel.cell_id_hash);
    let plane=clamp(min(2.+tilt.x+tilt.y,4.-.093*panel.offset_mm.x+.044*panel.offset_mm.y),-7.,6.);
    let tool=mm+vec2f(8.*drift,4.*facet);
    let thumb=(tool-vec2f(14,-13))*vec2f(.67,1.);
    let heel=length(thumb+vec2f(.013*thumb.y*thumb.y,1.6*sin(thumb.x/13.)));
    let press=exp(-heel*heel/170.);
    let rings=sin(4.1*heel+.6*craft_noise(mm/5.))*press*smoothstep(-8.,10.,thumb.x)*bandlimit_weight(1.,1000.*fp/1.53);
    let pull=mm.y+.36*mm.x+11.*drift+.0016*mm.x*mm.x/(1.+abs(mm.x)/120.);
    let rake=craft_noise(vec2f(mm.x/23.,pull/2.3));
    let strokes=smoothstep(-.46,.63,facet+.3*drift);
    let rune=1.-smoothstep(.65,3.9,hearth_hook(mm+vec2f(16,0)));
    let cut_axis=vec2f(.82*mm.x+.57*mm.y,-.57*mm.x+.82*mm.y);
    let adze=craft_noise(vec2f((cut_axis.x+11.*drift)/47.,(cut_axis.y+13.*facet)/26.));
    let scoop=smoothstep(-.30,.49,adze)*(.27+.73*joint);
    let h=3.4-(1.-face)*(2.9+10.7*joint)+face*plane+3.8*drift+2.3*facet
        -2.6*scoop-3.5*rune-2.5*press+.13*rings+.34*rake*strokes;
    // Iron-rich slip changes hue over the whole stone. Value follows the
    // shorter cut planes so the broad wash does not flatten their relief.
    let slip=mix(vec3f(.401,.306,.236),vec3f(.333,.365,.337),.50+.47*wash);
    let color=slip*(.86+.14*face+.14*drift+.095*(panel.cell_id_hash-.5)-.18*rune)
        +vec3f(.047,.039,.028)*worn+.024*facet-.013*scoop;
    return craft_surface(p,n,fp,color,h,.72-.055*worn+.029*drift,mm/.78,.012,0.);
}

fn gouache_glazed_ceramic_wood(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=craft_chart(p);
    let panel=carved_panel(mm+vec2f(46,-31),151.);
    let age=craft_noise(NOISE_ROT*mm/507.+vec2f(1.6,3.7));
    let turn=craft_noise(mm/196.+vec2f(2.3,-.6));
    let flow=NOISE_ROT*mm;
    // Bend the brush in world space. Pigment and bristle ridges continue
    // across neighbouring panels. Chips reveal the underlying fired body.
    let along=flow.x+37.*craft_noise(flow/107.+8.2);
    let across=flow.y+108.*turn+21.*craft_noise(flow/81.+3.3);
    let load=craft_noise(vec2f(along/152.72,across/44.16)+vec2f(5.18,3.62));
    let wash=craft_noise(NOISE_ROT*mm/57.+8.);
    let ground=craft_noise(mm/285.+vec2f(9.2,-4.7));
    let paint=smoothstep(-.28,.28,load+.22*wash+.19*age+.47*ground);
    // A lifted filbert leaves a widening arc, then a ragged dry end.
    let u=mm.x+15.;
    let v=mm.y-7.-.29*u+.0063*u*u;
    let ends=smoothstep(-78.,-31.,u)*(1.-smoothstep(27.,84.,u));
    let stroke=(1.-smoothstep(2.6,11.,abs(v+.8*wash)/max(.08,ends)))*ends;
    let loaded=stroke*(.68+.28*craft_noise(vec2f(u/18.,v/1.9)));
    let bristle=craft_noise(vec2f(along/17.,across/2.6)+vec2f(3.,.38*wash));
    let lip=smoothstep(-.9,21.,panel.edge_dist_mm);
    let nick=craft_noise(mm/9.4+3.1);
    let chip=(1.-smoothstep(.5,4.4,panel.edge_dist_mm-3.8*nick))*smoothstep(-.58,.25,wash+.38*nick);
    let shoulder=exp(-abs(load+.12+.14*wash)/.14);
    let ochre=smoothstep(-.2,.57,wash-.38*age)*shoulder;
    let red=mix(vec3f(.32,.103,.055),vec3f(.60,.261,.105),.51+.32*wash+.15*age);
    let teal=mix(vec3f(.019,.073,.078),vec3f(.069,.203,.175),.47+.30*load+.23*age);
    var pigment=mix(red,teal,paint);
    pigment=mix(pigment,vec3f(.65,.364,.135),.63*ochre)*(.98+.055*wash+.033*bristle);
    pigment=mix(pigment,vec3f(.55,.326,.127),.66*loaded);
    let color=mix(pigment,vec3f(.47,.216,.109)*(.92+.09*nick),chip);
    let plane=clamp(dot(panel.offset_mm,vec2f(.047,.062-.13*panel.cell_id_hash)),-5.,5.);
    let h=-5.1+lip*(5.9+plane)+2.4*wash+1.25*paint+.93*shoulder+
        (.12+.14*shoulder)*bristle+1.15*loaded-.78*chip;
    let grain=vec2f(along/3.1,across/.78);
    var s=craft_surface(p,n,fp,color,h,.60-.13*(1.-chip),grain,.010,0.);
    s.coat=.55*(1.-chip); s.coat_rough=.32; s.ior=1.49;
    return s;
}

// A bent staple rises out of the nap and tucks into it at both ends.
fn wool_staple(chart: vec2f,fp_mm: f32) -> f32 {
    let tile=floor(chart/vec2f(5.3,3.2));
    let id=vec3i(vec2i(tile),48);
    let q=(fract(chart/vec2f(5.3,3.2))-.5)*vec2f(5.3,3.2);
    let seed=lattice(id);
    let t=(q.x-.42*(lattice(id+9)-.5))/(1.03+.87*seed);
    let arc=q.y-1.12*(lattice(id+19)-.5)-(.15+.54*seed)*(1.-t*t)-(.98*lattice(id+26)-.49)*t;
    return (1.-smoothstep(.65,1.,abs(t)))*(1.-smoothstep(.03,.23,abs(arc)))
        *(.27+.73*seed)*bandlimit_weight(1.,fp_mm/.69);
}
fn stylized_plush_felt_moss(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=craft_chart(p);
    let zone=craft_noise(NOISE_ROT*mm/390.+vec2f(1.6,7.3));
    let swell=craft_noise(mm/535.+vec2f(6.4,-2.8));
    let gather=vec2f(craft_noise(mm/128.+3.4),craft_noise(NOISE_ROT*mm/109.-7.2));
    let bed=NOISE_ROT*mm+33.*gather;
    let large=craft_noise(bed/63.+vec2f(5.4,3.7));
    let fold=craft_noise(transpose(NOISE_ROT)*bed/39.+vec2f(-2.1,5.3));
    let mass=(.60+.13*zone)*large+.44*fold+.105*zone+.065*swell;
    let cushion=smoothstep(-.59,.59,mass);
    let seam=1.-smoothstep(-.48,-.07,mass);
    let dye=.52*zone+.29*swell+.19*large;
    let tow=NOISE_ROT*mm+vec2f(3.*fold,4.*craft_noise(mm/17.+8.4));
    let lock=.63*craft_noise(tow/10.+.8*vec2f(dye,0))+.37*craft_noise(transpose(NOISE_ROT)*tow/6.8+9.);

    let comb=mat2x2f(.84,.54,-.54,.84)*mm;
    let fibre=vec2f(comb.x/3.1,(comb.y+.57*lock+1.6*sin(comb.x/21.+mm.y/94.))/.68);
    let nap=craft_noise(vec2f(comb.x/6.4,(comb.y+.91*lock)/1.6))*bandlimit_weight(1.,1000.*fp/1.6);
    let tuft_chart=comb+vec2f(2.1*lock,1.4*sin(comb.x/9.)+.85*lock);
    let lint=craft_noise(vec2f(tuft_chart.x/1.7,tuft_chart.y/.57)+1.3*lock)
        *bandlimit_weight(1.,1000.*fp/.57);
    let staple=wool_staple(tuft_chart,1000.*fp);
    let under=wool_staple(NOISE_ROT*tuft_chart+7.,1000.*fp);
    let pocket=smoothstep(-.17,.65,-lock)*(.30+.70*seam);
    let h=-7.+15.4*cushion-2.8*seam+1.18*lock-1.32*pocket+.24*nap+.095*staple+.069*under;
    let mint=saturate(.22+.45*cushion+.22*dye+.09*lock);
    let dyed=mix(vec3f(.105,.146,.039),vec3f(.215,.390,.208),mint);
    let color=dyed*(.80+.20*cushion-.18*seam)+
        vec3f(.018,.024,.016)*(staple+.67*under)+vec3f(.012,.018,.009)*lint;
    // A tapered staple loses two smoothstep flanks on minification.
    // Per-axis slope power is (1/2)(2*1.2/.20)*2.7/(5.3*3.2)*E[gain²].
    let kept=bandlimit_weight(1.,1000.*fp/.69);
    let staple_var=.40*(.095*.095+.069*.069)*(1.-kept*kept);
    var s=craft_surface(p,n,fp,color,h,.89+.027*min(1.,seam),fibre,.036,staple_var);
    s.sheen=vec3f(.63,.81,.51)*(.70+.23*cushion); s.sheen_rough=.57;
    return s;
}

fn warm_wax_rune_gem(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=craft_chart(p);
    // Wax growth bends through the pour. Warping the growth coordinates
    // breaks the aligned specular flashes of straight interpolation axes.
    let bend=vec2f(craft_noise(mm/138.+vec2f(1.7,-4.2)),craft_noise(NOISE_ROT*mm/157.+vec2f(2.1,3.3)));
    let q=mat2x2f(.45399050,-.89100652,.89100652,.45399050)*mm+35.*bend;
    let field=.60*craft_noise(q/64.+3.)+.40*craft_noise(NOISE_ROT*q/46.+7.);
    let vein=q.x+.30*q.y+18.*field+14.*sin(q.y/63.);
    let growth=craft_noise(vec2f(vein/59.,q.y/84.)+.54*vec2f(field,-field));
    let bed=smoothstep(-.67,.74,growth);
    let bevel=.62+.39*field+.48*growth;
    let side=.86-.57*craft_noise(transpose(NOISE_ROT)*q/68.+14.);
    let facet=.5*(bevel+side-sqrt(.032+(bevel-side)*(bevel-side)));
    // Successive growth layers are offset in depth. Diffusion colours the
    // wax body, while the polished outside still carries a compact highlight.
    let near=craft_noise(vec2f(q.x/16.,q.y/6.)+field);
    let deep=craft_noise((q+vec2f(15,-8))/31.+8.);
    let cloud=.60*deep+.40*near;
    let skin=.64*craft_noise(vec2f(vein/52.,q.y/73.)+vec2f(.4,-.8))
        +.36*craft_noise(NOISE_ROT*q/49.+vec2f(7.4,2.1));
    let amber=smoothstep(-.60,.16,skin+.19*bed+.12*cloud);
    let hook=hearth_hook((mm+vec2f(17.,-1.))*.96);
    let recess=1.-smoothstep(.72,4.25,hook);
    let heart=exp(-hook/5.6);
    let bevel_wear=exp(-abs(bevel-side)/.043)*smoothstep(-.02,.57,near+.36*deep);
    let edge=max(bevel_wear,.72*exp(-abs(hook-4.8)/1.7));
    let scratch=edge*smoothstep(.34,.86,craft_noise(vec2f(q.x/.84,q.y/4.1)))
        *bandlimit_weight(1.,1000.*fp/.84);
    let h=-4.+6.3*facet+1.45*field+.53*deep-4.65*recess+.068*scratch;
    let body=mix(vec3f(.242,.083,.029),vec3f(.57,.263,.057),amber);
    var s=craft_surface(p,n,fp,body*(.93+.09*cloud)+.065*scratch,h,
        .226-.042*heart+.024*scratch+.013*(1.-amber),q/.79,.0024,0.);
    s.sss_weight=.87;
    s.sss_color=mix(vec3f(.285,.115,.029),vec3f(.604,.247,.055),amber)*(.83+.10*cloud+.12*bed);
    let layer=craft_noise(vec2f((q.x+.17*q.y)/18.,q.y/4.8)+vec2f(deep,.6*near));
    s.sss_color*=1.+.071*layer;
    s.sss_color=mix(s.sss_color,vec3f(.96,.686,.298),.86*heart);
    // Cloudy and clear pockets run through the body independently of the polished facets.
    let clarity=smoothstep(-.55,.55,craft_noise(mm/74.+vec2f(3.2,6.3)));
    s.sss_radius_mm=4.6+6.8*clarity;
    s.ior=1.45;
    return s;
}

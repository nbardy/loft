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

struct SlabBlock { uv: vec2f, edge: f32, id: vec2i, seed: f32 }
fn slab_block(mm: vec2f,size: vec2f) -> SlabBlock {
    let bent=mm+vec2f(8.*craft_noise(mm/129.+6.),5.*craft_noise(mm/110.+17.));
    let row=i32(floor(bent.y/size.y+.5));
    let course=lattice(vec3i(row,13,6));
    let width=size.x*(.83+.38*course);
    let pair=bent.x/(2.*width)+.25+select(.21+.17*course,.0,row==0);
    let cell=i32(floor(pair));
    let split=.32+.35*lattice(vec3i(cell,row,37));
    let second=fract(pair)>split;
    let id=vec2i(cell*2+select(0,1,second),row);
    let length_x=2.*width*select(split,1.-split,second);
    let u=2.*width*(fract(pair)-select(0.,split,second))-.5*length_x;
    let uv=vec2f(u,(fract(bent.y/size.y+.5)-.5)*size.y);
    let corner=13.;
    let q=abs(uv)-.5*vec2f(length_x,size.y)+corner;
    let edge=corner-length(max(q,vec2f(0)))-min(max(q.x,q.y),0.);
    return SlabBlock(uv,edge,id,lattice(vec3i(id,91)));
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
    let block=slab_block(mm+vec2f(14,3),vec2f(195,118));
    let face=smoothstep(-1.5,19.,block.edge);
    let wear=exp(-abs(block.edge-7.)/6.);
    let drift=craft_noise(mm/69.+3.);
    let thumb=(block.uv-vec2f(9.,-6.))*vec2f(.72,1.);
    let heel=length(thumb+vec2f(.022*thumb.y*thumb.y,2.*sin(thumb.x/12.)));
    let press=exp(-heel*heel/150.);
    let rings=sin(5.5*heel+.75*craft_noise(mm/4.))*press*smoothstep(-7.,10.,thumb.x+.4*thumb.y)*bandlimit_weight(1.,1000.*fp/1.14);
    let rake_axis=mm.y+.30*mm.x+6.*sin(mm.x/32.);
    let rake=craft_noise(vec2f(mm.x/24.,rake_axis/1.7))*smoothstep(-.1,.8,drift);
    let stamp=select(0.,1.,all(block.id==vec2i(0)) || block.seed>.92);
    let rune=stamp*(1.-smoothstep(.35,3.3,hearth_hook(block.uv-vec2f(13,4))));
    let plane=min((.050+.050*block.seed)*block.uv.x-.039*block.uv.y+2.,
                  -.064*block.uv.x+.034*block.uv.y+3.)+1.3*craft_noise(mm/27.);
    let drag=craft_noise(vec2f(mm.x/17.,rake_axis/2.7)+.7*drift);
    let h=-6.4+face*(10.+plane+2.9*drift)-1.8*rune-.86*press+.096*rings+.21*rake+.15*drag;
    let stone=mix(vec3f(.270,.241,.208),vec3f(.426,.392,.348),.28+.53*block.seed+.16*drift);
    let color=stone*(.76+.24*face-.16*rune)+vec3f(.078,.068,.051)*wear+.030*drift+.0035*drag;
    return craft_surface(p,n,fp,color,h,.73-.065*wear+.025*drift,mm/.75,.010,0.);
}

fn gouache_glazed_ceramic_wood(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=craft_chart(p);
    let block=slab_block(mm+vec2f(14,14),vec2f(202,119));
    let q=block.uv;
    let wash=craft_noise(mm/31.+8.);
    // A loaded flat brush travels in an arch. Its second, narrower stroke
    // comes alongside the first and runs out before the panel edge.
    let hand=select(-1.,1.,block.seed>.47);
    let travel=q.y+hand*(.40*q.x+.0025*q.x*q.x)+24.*(block.seed-.5)-6.;
    let paint=smoothstep(-8.,8.,travel+1.8*wash);
    let stripe=1.-smoothstep(2.,7.,abs(travel+10.+6.*sin(q.x/42.)));
    let ends=smoothstep(-68.,-26.,q.x)*(1.-smoothstep(31.,68.,q.x));
    let bristle=craft_noise(vec2f(q.x/14.,travel/1.8)+1.4*wash);
    let lip=smoothstep(-1.,20.,block.edge);
    let chip=1.-smoothstep(.4,3.0,block.edge-3.4*craft_noise(mm/8.4));
    let red=vec3f(.51,.190,.083);
    let blue=vec3f(.032,.107,.108);
    let painted=smoothstep(.14,.46,block.seed);
    var pigment=mix(red,mix(red,blue,paint),.23+.77*painted);
    pigment=mix(pigment,vec3f(.66,.382,.119),stripe*ends*(.22+.43*painted));
    pigment*=.95+.08*wash+.026*bristle;
    let color=mix(pigment,vec3f(.45,.253,.129)*(.92+.08*lip),chip);
    let h=-2.+4.4*lip+1.1*wash+.27*paint+.060*bristle+.017*q.y*lip;
    // Fired-clay grain crosses the paint boundary. Differentiating the brush's
    // tile-local chart at its wrap would fold a whole panel width into roughness.
    let grain=vec2f(mm.x/2.7,(mm.y+.23*mm.x+4.*sin(mm.x/25.)+wash)/.64);
    var s=craft_surface(p,n,fp,color,h,.60-.13*(1.-chip),grain,.010,0.);
    s.coat=.58*(1.-chip); s.coat_rough=.34; s.ior=1.49;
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
    let dye=craft_noise(mm/62.+5.);
    let curl=craft_noise(mm/78.+11.);
    let x=mm.x+.29*mm.y+30.*curl+17.*dye;
    let y=mm.y-.27*mm.x+28.*sin(x/61.)+17.*craft_noise(mm/58.);
    let puff=.5+.5*cos(OP_TAU*(y+23.)/126.+1.18*sin(x/48.));
    let saddle=.5+.5*cos(OP_TAU*(x+26.)/142.+1.9*curl);
    let valley=.695*(puff+saddle)-.5*sqrt(.05+.3721*(puff-saddle)*(puff-saddle));
    let cushion=smoothstep(.06,.97,valley);
    let seam=exp(-8.*valley);
    let lock=craft_noise(mm/9.+.8*vec2f(dye,0));
    let comb=mat2x2f(.84,.54,-.54,.84)*mm;
    let fibre=vec2f(comb.x/3.1,(comb.y+.57*lock+1.6*sin(comb.x/21.+mm.y/94.))/.68);
    let nap=craft_noise(vec2f(comb.x/6.4,(comb.y+.91*lock)/1.6))*bandlimit_weight(1.,1000.*fp/1.6);
    let tuft_chart=comb+vec2f(2.1*lock,1.4*sin(comb.x/9.)+.85*lock);
    let lint=craft_noise(vec2f(tuft_chart.x/1.7,tuft_chart.y/.57)+1.3*lock)
        *bandlimit_weight(1.,1000.*fp/.57);
    let staple=wool_staple(tuft_chart,1000.*fp);
    let under=wool_staple(NOISE_ROT*tuft_chart+7.,1000.*fp);
    let h=-4.8+12.7*cushion-2.0*seam+.62*lock+.17*nap+.075*staple+.055*under;
    let mint=saturate(.12+.56*cushion+.20*dye+.10*lock);
    let dyed=mix(vec3f(.112,.153,.044),vec3f(.182,.369,.217),mint);
    let color=dyed*(.80+.20*cushion-.18*seam)+
        vec3f(.018,.024,.016)*(staple+.67*under)+vec3f(.012,.018,.009)*lint;
    // A tapered staple loses two smoothstep flanks on minification.
    // Per-axis slope power is (1/2)(2*1.2/.20)*2.7/(5.3*3.2)*E[gain²].
    let kept=bandlimit_weight(1.,1000.*fp/.69);
    let staple_var=.40*(.075*.075+.055*.055)*(1.-kept*kept);
    var s=craft_surface(p,n,fp,color,h,.89+.027*min(1.,seam),fibre,.036,staple_var);
    s.sheen=vec3f(.63,.81,.51)*(.70+.23*cushion); s.sheen_rough=.57;
    return s;
}

fn warm_wax_rune_gem(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=craft_chart(p);
    let q=mat2x2f(.94,.342,-.342,.94)*mm;
    let field=craft_noise(q/58.+3.);
    let vein=q.x+.30*q.y+18.*field+14.*sin(q.y/63.);
    let growth=craft_noise(vec2f(vein/59.,q.y/84.)+.54*vec2f(field,-field));
    let bed=smoothstep(-.67,.74,growth);
    let bevel=.62+.39*field+.48*growth;
    let side=.86-.62*craft_noise(q/63.+14.);
    let facet=.5*(bevel+side-sqrt(.032+(bevel-side)*(bevel-side)));
    // Successive growth layers are offset in depth. Diffusion colours the
    // wax body, while the polished outside still carries a compact highlight.
    let near=craft_noise(vec2f(q.x/16.,q.y/6.)+field);
    let deep=craft_noise((q+vec2f(15,-8))/31.+8.);
    let cloud=.60*deep+.40*near;
    let skin=craft_noise(vec2f(vein/52.,q.y/73.)+vec2f(.4,-.8));
    let amber=smoothstep(-.60,.16,skin+.19*bed+.12*cloud);
    let hook=hearth_hook((mm+vec2f(17.,-1.))*.96);
    let recess=1.-smoothstep(.45,4.1,hook);
    let heart=exp(-hook/5.6);
    let bevel_wear=exp(-abs(bevel-side)/.043)*smoothstep(-.02,.57,near+.36*deep);
    let edge=max(bevel_wear,.72*exp(-abs(hook-4.8)/1.7));
    let scratch=edge*smoothstep(.34,.86,craft_noise(vec2f(q.x/.84,q.y/4.1)))
        *bandlimit_weight(1.,1000.*fp/.84);
    let h=-4.+6.3*facet+1.45*field+.53*deep-2.1*recess+.068*scratch;
    let body=mix(vec3f(.042,.259,.215),vec3f(.57,.263,.057),amber);
    var s=craft_surface(p,n,fp,body*(.93+.09*cloud)+.065*scratch,h,
        .187+.034*scratch+.013*(1.-amber),q/.79,.0024,0.);
    s.sss_weight=.87;
    s.sss_color=mix(vec3f(.11,.270,.16),vec3f(.604,.247,.055),amber)*(.83+.10*cloud+.12*bed);
    let layer=craft_noise(vec2f((q.x+.17*q.y)/18.,q.y/4.8)+vec2f(deep,.6*near));
    s.sss_color*=1.+.071*layer;
    s.sss_color=mix(s.sss_color,vec3f(.96,.686,.298),.86*heart);
    s.sss_radius_mm=8.5+4.*amber;
    s.ior=1.45;
    return s;
}

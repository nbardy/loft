// XY is the slab chart. All histories and relief samples below use millimetres.
fn w2_scale(p: vec3f, fp: f32) -> f32 {
    return max(.001,fp/max(1e-9,max(length(dpdx(p)),length(dpdy(p)))));
}
fn w2_surface(p: vec3f, n: vec3f, rgb: vec3f, rough: f32, h: f32,
              slope: vec2f, residual: vec4f) -> MicroSurface {
    let dh=vec2f(dot(slope,dpdx(p.xy)),dot(slope,dpdy(p.xy)));
    var s=micro_surface_default(rgb,mc_reconstruct_normal(p,n,dh,residual.yz));
    s.height_m=.001*(h+residual.x);
    s.roughness=mc_fold_roughness(rough,residual.w);
    return s;
}

// A bounded sanding stroke occupies one longitudinal interval. Shuffle the
// intervals per lane so adjacent tips never end along the same transverse line.
fn w2_scratch(track: vec2f, sc: f32) -> f32 {
    let lane=i32(floor(track.y));
    let along=track.x+lattice(vec3i(lane,17,63));
    let id=vec3i(i32(floor(along)),lane,11);
    let u=fract(along)-.5;
    let v=fract(track.y)-.23-.54*lattice(id)-.26*u*(2.*lattice(id+9)-1.);
    let half_width=.045+.04*lattice(id+4);
    let soft=max(.018,min(.13,.5*sc*fwidth(track.y)));
    return (1.-smoothstep(.21,.48,abs(u)))*
        (1.-smoothstep(half_width-soft,half_width+soft,abs(v)))*lattice(id+15);
}

struct CalciteFace { h: f32, sugar: f32, vug: f32, weld: f32 }
fn w2_calcite(mm: vec2f, honing: f32, sc: f32) -> CalciteFace {
    let fabric=mc_grain(mm/8.5+8.,sc);
    let kink=vec2f(mc_noise(mm/1.7,sc),mc_noise(mm/2.2+3.,sc));
    let c=mc_polycrystal(NOISE_ROT*mm*vec2f(.94,1.06)+.19*kink,.79,1.);
    let face=smoothstep(0.,.12,c.edge_dist_mm);
    let tilt=c.grain_cleavage_normal.xy/c.grain_cleavage_normal.z;
    let plane=-dot(c.offset_mm,tilt)*face;
    let fine=mc_grain(mm/.72+6.,sc);
    // Dissolution picks only connected, impurity-rich parts of grain boundaries.
    let vug=(1.-smoothstep(.014,.105,c.edge_dist_mm))*smoothstep(.22,.63,fine+.23*fabric)*smoothstep(.62,.88,c.cell_id_hash);
    let trace=mm.y-.63*mm.x+12.+4.7*mc_grain(mm/15.-5.,sc)+.40*fine;
    let weld=exp(-abs(trace)/.15)*smoothstep(-.35,.38,fabric+.25);
    let h=.11*fabric+.25*mc_noise(mm/32.,sc)+(.15-.105*honing)*plane+
          (.016-.009*honing)*c.grain_phase*face-.050*vug+.018*weld;
    return CalciteFace(h,c.grain_phase,vug,weld);
}
fn honed_carrara_marble(p: vec3f,n: vec3f,honing: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=w2_scale(p,fp);
    let finish=saturate(honing); let g=w2_calcite(mm,finish,sc);
    let e=max(.042,500.*fp); let x=vec2f(e,0); let y=x.yx;
    let slope=vec2f(w2_calcite(mm+x,finish,sc).h-w2_calcite(mm-x,finish,sc).h,
                    w2_calcite(mm+y,finish,sc).h-w2_calcite(mm-y,finish,sc).h)/(2.*e);
    // A folded impurity bed splits around a calcite lens, then pinches out.
    // The surface trace has a sharp seam; the atom integrates its underlying
    // fibrils at z = 0, -1.5 and -4 mm with depth-dependent spread/extinction.
    let broad=mc_grain(mm/24.+3.,sc);
    let grit=mc_grain(mm/2.1-3.,sc);
    let bend=mm.y+.46*mm.x-5.+.0032*mm.x*mm.x+9.*broad+1.9*mc_grain(mm/6.8,sc);
    let lens=12.4*exp(-.00088*(mm.x-6.)*(mm.x-6.));
    let seam=min(abs(bend),abs(bend+lens+1.3*grit)+.30);
    let fibres=mc_fibrous_veins(vec3f(mm.x*.73,bend*1.55,p.z*1000.),vec2f(1,.09),5.6);
    let fleck=dot(fibres,vec3f(.25,.55,.20));
    let ribbon=exp(-abs(bend+.49*lens+2.8*grit)/3.7);
    let dust=exp(-seam/6.9)*(.13+.82*fleck)+ribbon*(.15+.54*fleck)+.26*fleck;
    let line=exp(-seam/(.23+.64*saturate(.48+broad+grit)))*(.38+.60*saturate(.5+grit));
    let chalk=vec3f(.79,.744,.665)*(.91+.095*g.sugar+.07*broad);
    let taupe=smoothstep(-.29,.52,broad+.42*grit);
    let inclusion=mix(vec3f(.105,.137,.177),vec3f(.255,.183,.139),taupe);
    // Optical density approaches the inclusion colour continuously even where
    // the two sheets overlap; a clamped sum plates out the darkest fold.
    let mineral=mix(chalk,inclusion,1.-exp(-1.67*(dust+line)));
    let base=mix(mineral,vec3f(.91,.85,.73),.58*g.weld)*(1.-.27*g.vug);
    let jet=mc_microrelief(mm/.61,point,.0065,sc);
    var s=w2_surface(point,n,base,.305-.061*finish+.018*g.sugar+.05*g.vug,g.h,slope,jet);
    s.sss_color=base; s.sss_weight=.76-.15*line; s.sss_radius_mm=8.4-1.8*line;
    s.ior=1.55; s.micro_ao=1.-.29*g.vug;
    return s;
}

struct EtchedBillet { h: f32, nickel: f32, pit: f32, scratch: f32, tangent: vec2f }
fn w2_billet(mm: vec2f, etch: f32, sc: f32) -> EtchedBillet {
    let u=.955*mm.x+.296*mm.y; let v=-.296*mm.x+.955*mm.y;
    let q=vec2f(u,v); let forge=mc_grain(q/19.+4.9,sc);
    let theta=.56*sin(.058*u+.8)+.18*forge;
    // Section a twisted 44-layer billet through three unequal hammer hollows.
    // The displaced cut can cross the same layer twice around a hollow.
    let d=(q-vec2f(8.,2.))/vec2f(16.,12.);
    let a=(q-vec2f(-34.,-21.))/vec2f(11.,15.);
    let b=(q-vec2f(32.,38.))/vec2f(13.,10.);
    let cut=26.*exp(-dot(d,d))+15.*exp(-dot(a,a))+13.*exp(-dot(b,b));
    let bed=v*cos(theta)+(12.+.10*v)*sin(theta)+cut+3.8*forge;
    let phase=bed/4.35+.13*mc_noise(q/5.3+1.2,sc)+.24*mc_noise(vec2f(bed/8.,.61),sc);
    let edge=abs(fract(phase+.5)-.5)-(.233+.052*mc_noise(vec2f(bed/4.3,1.2),sc));
    // Keep etch shoulders resolved at native pitch. The etched oxide and
    // nickel use precisely the same phase boundary as the topographic step.
    // Recover cycles/mm on the cut plane. A fixed phase width balloons
    // across the stationary point at the centre of a forged eye.
    let dx=dpdx(mm); let dy=dpdy(mm);
    let phase_grad=dpdx(phase)*vec2f(dy.y,-dy.x)+dpdy(phase)*vec2f(-dx.y,dx.x);
    let cycles_mm=length(phase_grad)/max(1e-8,abs(dx.x*dy.y-dx.y*dy.x));
    let weld=clamp(.48*cycles_mm,.018,.15);
    let nickel=1.-mc_edge(edge,weld,sc);
    let oxide=1.-nickel;
    let metal_grit=mc_grain(q/.52+2.,sc);
    let pit=smoothstep(.17,.61,metal_grit)*oxide*etch;
    let crosscut=mm.y-.17*mm.x+.0011*mm.x*mm.x+.42*mc_noise(mm/11.,sc);
    let scratch=w2_scratch(vec2f(mm.x/6.8,crosscut/.63),sc);
    let draw=mc_noise(q/vec2f(22.,7.3)+5.1,sc);
    let camber=1.7-.078*u-.00060*(v+6.)*(v+6.)+.23*forge+.17*draw;
    let h=camber-etch*oxide*(.063+.016*forge)-.006*pit-.006*scratch*nickel;
    return EtchedBillet(h,nickel,pit,scratch,normalize(vec2f(1,.17-.0022*mm.x)));
}
fn folded_damascus_steel(p: vec3f,n: vec3f,etch: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=w2_scale(p,fp);
    let acid=saturate(etch); let g=w2_billet(mm,acid,sc);
    let e=max(.042,500.*fp); let x=vec2f(e,0); let y=x.yx;
    let slope=vec2f(w2_billet(mm+x,acid,sc).h-w2_billet(mm-x,acid,sc).h,
                    w2_billet(mm+y,acid,sc).h-w2_billet(mm-y,acid,sc).h)/(2.*e);
    let patina=mc_grain(mm/3.7-7.,sc);
    let silver=vec3f(.69,.725,.75)*(.87+.11*patina+.16*g.scratch);
    let charcoal=vec3f(.076,.092,.113)*(.94+.19*patina-.42*g.pit);
    let oxide=acid*(1.-g.nickel);
    let base=mix(silver,charcoal,(1.-g.nickel)*smoothstep(.0,.81,acid));
    let jet=mc_microrelief(vec2f(mm.x/1.16,(mm.y-.17*mm.x)/.49),point,.003+.008*oxide,sc);
    var s=w2_surface(point,n,base,mix(.181+.025*g.scratch,.406+.035*g.pit,oxide),g.h,slope,jet);
    s.metallic=1.-.29*oxide; s.anisotropy=mix(.66,.15,oxide); s.tangent=vec3f(g.tangent,0);
    s.micro_ao=1.-.16*g.pit;
    return s;
}

struct SplitBed { h: f32, wall: f32, pool: f32, quartz: f32, grit: f32 }
fn w2_split(mm: vec2f, wetness: f32, sc: f32) -> SplitBed {
    let u=mm.x-.18*mm.y; let v=mm.y+.32*mm.x;
    let q=vec2f(u,v); let bedding=mc_grain(q/vec2f(17.,5.8)+4.1,sc);
    let chip=mc_grain(q/vec2f(3.9,1.3)-7.8,sc);
    let grit=mc_grain(q/vec2f(1.32,.72)+11.,sc);
    let split=v+5.5*bedding+1.3*chip+.22*grit;
    // Intersect oblique joint planes with cleavage. Each retained plate has
    // a full planar top and terminates independently at its cross-joint.
    let back=split-13.+min(.31*(u+12.),-.67*(u-37.));
    let lip=split+3.+min(.67*(u+21.),-.22*(u-19.));
    let flake=min(split+21.-.21*u,min(-.62*u+8.-v*.27,u+31.))+2.*bedding;
    let lower=split+32.+.18*u+4.*mc_noise(q/21.+11.,sc);
    let d=vec4f(back,lip,flake,lower);
    let steps=smoothstep(vec4f(-.13,-.17,-.09,-.14),vec4f(.19,.22,.15,.19),d);
    let spall_width=2.6*smoothstep(-.24,.44,bedding+.47*chip);
    let splinter=mc_edge(lip+spall_width,.16,sc)-steps.y;
    let level=dot(steps,vec4f(2.43,3.12,1.06,1.85))+.77*splinter;
    let broken=exp(-abs(d)/vec4f(.57,.84,.47,.61));
    let fresh=exp(-abs(lip-.55)/.69)*smoothstep(-.38,.34,chip+.55*grit);
    let wall=max(max(max(broken.x,broken.y),max(broken.z,broken.w)),fresh);
    let seam=mm.x+.68*mm.y-20.+2.*mc_grain(mm/14.-9.,sc)+.46*chip;
    let quartz=exp(-abs(seam)/(.20+.21*saturate(.4+bedding+chip)))*(.73+.20*grit);
    let lamina=mc_grain(q/vec2f(8.6,.93)+8.,sc);
    let facet=.040*v+.053*u+.00105*(u+7.)*(u+7.)+.24*bedding+.080*lamina+.23*wall*chip;
    let stone=level-4.3+facet+.088*quartz;
    // Gravity carries a broken rivulet downslope. Low benches also retain
    // water behind the next step; exposed upper lips remain dry.
    let channel=exp(-abs(u-4.-.21*v-5.1*bedding)/7.);
    let supply=wetness*(4.9+2.9*channel+1.65*mc_grain(q/20.+2.4,sc));
    let depth=supply-level-.030*v-1.9;
    let pool=smoothstep(.03,.44,depth)*(1.-wall)*smoothstep(0.,.16,wetness);
    let h=stone+pool*(.065-.066*lamina-.16*bedding);
    return SplitBed(h,wall,pool,quartz,grit);
}
fn wet_split_slate(p: vec3f,n: vec3f,wetness: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=w2_scale(p,fp);
    let rain=saturate(wetness); let g=w2_split(mm,rain,sc);
    let e=max(.045,500.*fp); let x=vec2f(e,0); let y=x.yx;
    let slope=vec2f(w2_split(mm+x,rain,sc).h-w2_split(mm-x,rain,sc).h,
                    w2_split(mm+y,rain,sc).h-w2_split(mm-y,rain,sc).h)/(2.*e);
    let bed=vec2f(mm.x-.18*mm.y,mm.y+.32*mm.x);
    let silt=mc_grain(bed/vec2f(7.9,1.42),sc);
    let mica=smoothstep(.12,.64,g.grit+.53*silt);
    let shale=vec3f(.065,.087,.109)*(.95+.32*silt+.19*g.grit+.16*mica);
    let cleavage=saturate(g.wall*(.68+.73*smoothstep(-.3,.33,g.grit+silt)));
    let edge=mix(shale,vec3f(.36,.375,.36)*(.84+.47*g.grit),cleavage);
    let quartz=mix(vec3f(.36,.40,.40),vec3f(.71,.69,.61),.5+.5*g.grit);
    let base=mix(edge,quartz,g.quartz)*mix(1.,.39,g.pool);
    let jet=mc_microrelief(bed/vec2f(1.1,.71),point,mix(.016,.0025,g.pool),sc);
    var s=w2_surface(point,n,base,.46-.09*mica+.19*g.wall,g.h,slope,jet);
    s.ior=mix(1.53,1.333,g.pool); s.coat=g.pool; s.coat_rough=.066; s.anisotropy=.31*(1.-g.pool);
    s.tangent=normalize(vec3f(1,-.32,0)); s.micro_ao=1.-.18*g.wall;
    return s;
}

struct HideGrain { h: f32, crown: f32, pore: f32, opening: f32, rub: f32, scuff: f32 }
fn w2_hide(mm: vec2f, wear: f32, sc: f32) -> HideGrain {
    let broad=mc_grain(mm/17.+7.,sc);
    let wrinkles=mc_grain(mm/4.1+3.,sc); let grain=mc_grain(mm/.91+2.8,sc);
    let v=mm.y+.32*mm.x+.0029*mm.x*mm.x+3.9*broad+.9*wrinkles;
    let fold1=v+2.4+1.8*sin(.074*mm.x);
    let fold2=v-8.4-.22*mm.x-2.6*sin(.051*mm.x+1.9);
    let fold3=v+17.+.26*mm.x+1.8*sin(.103*mm.x);
    let distance=min(abs(fold1),min(abs(fold2)+.040*max(mm.x-17.,0.),
                                     abs(fold3)+.068*max(-mm.x-9.,0.)));
    let fold=exp(-distance/1.38);
    // Collagen bundles deflect and stretch beside the bend. Coarse and finer
    // lobes interlock only where bundles split; the thin grooves fade on worn tops.
    let warp=vec2f(mc_grain(mm/3.8,sc),mc_grain(mm/3.2-6.,sc));
    let chart=vec2f(mm.x*.79,1.08*(v-.50*wrinkles))+.64*warp+.11*vec2f(grain,wrinkles);
    let c=mc_polycrystal(chart,1.53,1.);
    let twig=mc_grain(chart/vec2f(1.6,.76)-4.,sc);
    let rib=min(c.edge_dist_mm,abs(twig+.2)*.82+.43*smoothstep(-.12,.49,wrinkles+c.grain_phase*.58));
    let crown=1.-exp(-rib/(.15+.12*c.grain_phase));
    // Follicles sit off-centre on individual grain shoulders. Only a subset
    // of follicles survive tanning and compression as open, slanted pinholes.
    let delta=c.offset_mm-vec2f(.17,-.12)*(c.grain_phase+.4);
    let r=length(vec2f(delta.x+.53*delta.y,1.75*delta.y));
    let pore=(1.-smoothstep(.027,.116,r))*smoothstep(.30,.68,c.cell_id_hash)*(1.-fold);
    let stress=wear*(.69+.65*broad+.54*wrinkles+.21*grain);
    let gape=max(0.,stress-.34)*1.17;
    let opening=(1.-smoothstep(.0,.18,max(0.,distance-gape)))*smoothstep(.02,.19,gape);
    let contact=wear*(1.-fold)*smoothstep(-.29,.43,broad+.54*wrinkles+.13);
    let rub=contact*crown;
    let scuff=w2_scratch(vec2f(mm.x/5.8,(mm.y-.47*mm.x+.42*wrinkles)/.68),sc)*rub;
    let ridge=exp(-abs(distance-1.97)/1.02);
    // Repeated contact planes off a crown before it reaches the groove.
    // This leaves flatter, continuous polished patches between surviving pores.
    let worn_top=.033*(1.-exp(-3.27*crown));
    let pebble=mix(.108*crown,worn_top,contact);
    let h=.59*broad+.17*wrinkles+pebble-.078*pore
         -.70*fold+.42*ridge-.43*opening-.009*scuff+.011*grain*(1.-.65*contact);
    return HideGrain(h,crown,pore,opening,rub,scuff);
}
fn aged_fullgrain_leather(p: vec3f,n: vec3f,wear: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=w2_scale(p,fp);
    let abrasion=saturate(wear); let g=w2_hide(mm,abrasion,sc);
    let e=max(.044,500.*fp); let x=vec2f(e,0); let y=x.yx;
    let slope=vec2f(w2_hide(mm+x,abrasion,sc).h-w2_hide(mm-x,abrasion,sc).h,
                    w2_hide(mm+y,abrasion,sc).h-w2_hide(mm-y,abrasion,sc).h)/(2.*e);
    let oil=mc_grain(mm/13.2-1.,sc)+.42*mc_grain(mm/4.3,sc);
    let dye=mix(vec3f(.056,.019,.010),vec3f(.252,.079,.029),saturate(.45+.76*oil+.40*g.rub));
    let grain_side=dye*(.81+.17*g.crown-.40*g.pore+.28*g.scuff);
    let nap=mc_grain(mm/.81,sc);
    let strand=vec2f((mm.x+.38*mm.y)/.78,(mm.y+.32*mm.x+.24*nap)/.27);
    let fibre=.61*mc_packet(strand,sc).x+.39*mc_packet(NOISE_ROT*mm/vec2f(.70,.24)+3.9,sc).x;
    let corium=vec3f(.39,.225,.124)*(.89+.49*fibre+.24*nap);
    let base=mix(grain_side,corium,g.opening);
    let jet=mc_microrelief(mm/.63,point,.009+.020*g.opening,sc);
    let finish=max(.245,.48-.23*g.rub-.07*g.crown);
    var s=w2_surface(point,n,base,mix(finish,.845,g.opening),g.h,slope,jet);
    s.coat=.18*g.rub*(1.-g.opening); s.coat_rough=.205;
    s.micro_ao=1.-.43*g.pore-.14*(1.-g.crown)*(1.-g.opening);
    return s;
}

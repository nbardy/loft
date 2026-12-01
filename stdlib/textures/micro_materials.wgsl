// The slab chart is object-local XY, +Z out. Public positions and pixel pitches
// are metres. Histories use millimetres. Half-pixel samples hold LOD fixed.
fn mc_footprint(p: vec3f, fp: f32) -> f32 {
    // Quadrature taps still span a full screen quad in WGSL. The caller
    // supplies the width of the stratum represented by this sample.
    return max(.001,fp/max(1e-9,max(length(dpdx(p)),length(dpdy(p)))));
}

struct GraniteBreak {
    crystal: McCrystal, mica: f32, quartz: f32, twin: f32,
    pore: f32, crack: f32, stain: f32, h: f32, grit: f32
}
fn mc_granite_break(mm: vec2f, sc: f32) -> GraniteBreak {
    // Early feldspar laths displace the residual quartz/mica groundmass.
    let bed=NOISE_ROT*mm;
    let grain=mc_grain(bed/1.42+3.7,sc);
    let fold=mc_grain(bed/13.5,sc);
    let warp=vec2f(mc_grain(bed/3.8+2.7,sc),mc_grain(bed/4.3-4.1,sc));
    let chart=bed+.68*warp+vec2f(1.3,-2.1)*fold+.136*grain;
    let host=mc_polycrystal(chart*vec2f(.93,1.06),2.44,1.);
    // Residual melt crystallizes as small intergrowths in patches. Eroding a
    // ring around every earlier grain would outline all crystals alike.
    let retained=host.grain_phase+.31*fold+.13*grain;
    let primary=smoothstep(.23,.51,retained);
    var c=host;
    if retained<.36 {
        c=mc_polycrystal(mat2x2f(.93,-.367,.367,.93)*chart*vec2f(.88,1.17)+11.4,1.02,1.);
    }
    let grade=c.cell_id_hash+.11*fold;
    let mica=(1.-smoothstep(.20,.24,grade))*(1.-.12*primary);
    let quartz=smoothstep(.56,.62,grade);
    let tilt=c.grain_cleavage_normal.xy/c.grain_cleavage_normal.z;
    let twin_coord=dot(bed,normalize(tilt+vec2f(.001,0)))/(.32+.39*c.grain_phase);
    let twin=smoothstep(-.35,.35,sin(6.28318*twin_coord))*bandlimit_weight(1.,sc*mc_pitch(bed)/(.32+.39*c.grain_phase));
    let pore=(1.-smoothstep(.02,.23,c.edge_dist_mm))*smoothstep(-.29,.48,grain+.3*fold);
    // A late tensile fissure bends at crystal boundaries. Branches taper out.
    let stress=mm.y+.39*mm.x+7.9+5.1*mc_noise(mm/23.+2.,sc)+1.46*mc_noise(mm/5.2,sc)+.50*grain;
    let main=abs(stress+.47*min(c.edge_dist_mm,1.));
    let branch=abs(stress-.31*(mm.x+5.)-2.1*fold)+.08*max(0.,abs(mm.x-4.)-18.);
    let slit=min(main,branch);
    let crack=exp(-slit/(.11+.10*saturate(fold+.45)));
    let halo=exp(-slit/.72);
    let stain=mc_crevice_deposit(-.78*halo,.33*halo,0.,.58+.48*grain+.24*fold);
    let interior=smoothstep(.0,.29,c.edge_dist_mm);
    let plane=-dot(c.offset_mm,tilt)*(.25+.53*mica)*interior;
    let shoulder=2.09*mc_noise(mm/22.2-9.,sc)+1.28*fold;
    let h=shoulder+plane+.10*(c.grain_phase-.5)-.12*mica+.014*twin*(1.-quartz)
          -.11*pore-.65*crack-.21*halo+.18*grain*(1.-.86*mica);
    return GraniteBreak(c,mica,quartz,twin,pore,crack,stain,h,grain);
}
fn coarse_biotite_granite(p: vec3f,n: vec3f,moisture: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=mc_footprint(p,fp);
    let g=mc_granite_break(mm,sc);
    let x=.5*sc*dpdx(mm); let y=.5*sc*dpdy(mm);
    let dh=vec2f(mc_granite_break(mm+x,sc).h-mc_granite_break(mm-x,sc).h,
                 mc_granite_break(mm+y,sc).h-mc_granite_break(mm-y,sc).h);
    // Cleavage and its roughness are piecewise constant domains. A quad
    // crossing into mica must not differentiate the jump in residual gain.
    let gain=mix(.063,.011,g.mica);
    let residual=mc_microrelief(mm/.71,point,1.,sc);
    let jet=vec4f(residual.xyz*gain,residual.w*gain*gain);
    let inclusions=mc_grain(mm/.67+12.,sc);
    let fracture=mc_grain((mm+.31*vec2f(g.grit,inclusions))/.91,sc);
    let cloudy=smoothstep(-.34,.38,.81*fracture+.44*g.grit);
    let intergrowth=smoothstep(.27,.69,fracture+.28*inclusions);
    // Fine replacement follows the margins of the older coarse crystal.
    let margin=exp(-g.crystal.edge_dist_mm/.28);
    let flecks=smoothstep(.13,.56,inclusions+.20*g.grit)*margin;
    let feld=mix(vec3f(.69,.56,.40),vec3f(.57,.275,.185),g.crystal.grain_phase)
             *(.77+.055*g.twin+.20*g.grit+.23*cloudy-.52*flecks-.35*intergrowth);
    let quartz=mix(vec3f(.13,.143,.15),vec3f(.43,.41,.38),g.crystal.grain_phase)*(.57+.37*g.grit+.16*inclusions+.48*cloudy-.31*flecks);
    let fleck=vec3f(.012,.010,.008)*(.57+.79*g.crystal.grain_phase+.23*g.twin);
    var base=mix(mix(feld,quartz,g.quartz),fleck,g.mica);
    base=mix(base,vec3f(.24,.078,.025)*(.88+.32*g.grit),.57*g.stain)*(1.-.72*g.crack);
    var s=micro_surface_default(base,mc_reconstruct_normal(point,n,dh/sc,jet.yz));
    s.height_m=.001*(g.h+jet.x);
    s.roughness=mc_fold_roughness(mix(mix(.47,.24,g.quartz),.15,g.mica)+.23*g.pore,jet.w);
    s.coat=moisture*(.15+.45*g.quartz)*(1.-g.pore); s.coat_rough=.14;
    s.sss_weight=.28*g.quartz; s.sss_color=quartz; s.sss_radius_mm=.75;
    s.micro_ao=1.-.51*g.pore-.29*g.crack;
    return s;
}

struct JadeBreak { chip: McChip, h: f32, edge: f32, splinter: f32 }
fn mc_jade_break(mm: vec2f, sc: f32) -> JadeBreak {
    // The grinder leaves a shallow crown. A later blow opens the lower corner.
    let bed=mm.y-.41*mm.x+22.+.0028*mm.x*mm.x;
    let weather=mc_grain(mm/7.6+5.1,sc);
    let edge=bed+3.8*mc_noise(mm/17.3-4.,sc)+1.48*weather+.27*mc_grain(mm/.97,sc);
    let c=mc_conchoidal_chip(mm,edge,10.2);
    let fracture=mc_grain(NOISE_ROT*mm/1.52,sc);
    let splinter=c.fracture*smoothstep(-.32,.53,weather+fracture);
    let crown=4.1-.00112*dot(mm-vec2f(-6,8),mm-vec2f(-6,8))+.49*mc_noise(mm/19.,sc);
    let saw=mc_noise(vec2f(mm.x/3.6,(mm.y+.21*mm.x+.002*mm.x*mm.x)/.34),sc);
    let polish_mark=smoothstep(.53,.83,saw)*smoothstep(.08,.45,weather)*(1.-c.fracture);
    let h=crown+c.height_mm+.53*c.fracture*weather+.25*splinter*fracture-.007*polish_mark;
    return JadeBreak(c,h,edge,splinter);
}
fn nephrite_imperial_jade(p: vec3f,n: vec3f,polish: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=mc_footprint(p,fp);
    let g=mc_jade_break(mm,sc);
    let x=.5*sc*dpdx(mm); let y=.5*sc*dpdy(mm);
    let dh=vec2f(mc_jade_break(mm+x,sc).h-mc_jade_break(mm-x,sc).h,
                 mc_jade_break(mm+y,sc).h-mc_jade_break(mm-y,sc).h);
    let jet=mc_microrelief(mm/1.07,point,.004+.061*g.chip.fracture,sc);
    let broad=mc_grain(mm/30.2+8.9,sc);
    // A direction applied to absolute coordinates would comb the entire
    // slab around the origin. Deform the material by a bounded displacement.
    let drift=vec2f(mc_noise(mm/21.+3.9,sc),mc_noise(mm/17.-4.7,sc));
    let tuft=mc_grain((mm+2.3*drift)/vec2f(10.4,6.2)+4.7,sc);
    let fibre=mc_fibrous_veins(vec3f(mm+3.6*drift,g.h+point.z),vec2f(.91,.41),4.7);
    let depth=clamp(5.85+4.3*broad+2.1*tuft+.13*g.h,1.4,10.);
    let host=exp(-vec3f(.69,.32,.48)*depth)*vec3f(.38,.54,.42);
    let bedding=mm.y-.27*mm.x-8.+4.7*drift.y+3.1*broad;
    let bank=exp(-abs(bedding)/5.7);
    let suspended=.27+.46*smoothstep(-.41,.42,tuft+.48*broad)+.43*bank;
    let cloud=clamp(1.19*fibre*suspended,vec3f(0),vec3f(1));
    let grains=mc_grain((mm+.48*drift)/.93-11.4,sc);
    let inclusion=smoothstep(.25,.64,.60*grains+.39*tuft)*smoothstep(-.21,.54,broad+tuft);
    let chlorite=smoothstep(-.18,.68,tuft+.32*broad);
    let matrix=host*mix(vec3f(.97,1.,1.10),vec3f(1.21,.84,.58),chlorite);
    let mineral=mix(matrix,vec3f(.32,.55,.40),cloud)*(1.-.68*inclusion);
    let dust=g.chip.fracture*saturate(.29+.58*g.splinter+.34*g.chip.terrace);
    let powder=mix(vec3f(.17,.31,.19),vec3f(.58,.67,.52),g.splinter);
    var s=micro_surface_default(mix(mineral*.66,powder,dust),mc_reconstruct_normal(point,n,dh/sc,jet.yz));
    s.height_m=.001*(g.h+jet.x);
    s.roughness=mc_fold_roughness(mix(.22-.12*saturate(polish),.71+.12*g.splinter,g.chip.fracture),jet.w);
    s.ior=1.61; s.coat=.22*polish*(1.-g.chip.fracture); s.coat_rough=.15;
    s.sss_weight=.91*(1.-.76*g.chip.fracture);
    s.sss_color=mix(mineral,powder,dust); s.sss_radius_mm=2.7+1.4*(.5+.5*broad);
    s.micro_ao=1.-.18*g.splinter;
    return s;
}

struct BronzeWork {
    peen: McPeen, direction: vec2f, cut: f32, scratch: f32, crust: f32,
    oxide: f32, grit: f32, h: f32, lost: f32
}
fn mc_bronze_work(mm: vec2f, patina: f32, sc: f32) -> BronzeWork {
    let bed=NOISE_ROT*mm;
    let flow=mc_noise(bed/22.1,sc); let bend=mc_grain(bed/13.+21.8,sc);
    let forged=bed+vec2f(2.4*flow,2.7*bend);
    let peen=mc_hammer_peen(forged,6.74,1.07);
    // Tangent follows a curved burnishing stroke. Metal removed by each gouge
    // is also a sheltered site for the oxide. Raised rims erase that shelter.
    let angle=-.36+.008*mm.x+.38*flow;
    let direction=vec2f(cos(angle),sin(angle));
    let transverse=mm.y+.37*mm.x-.004*mm.x*mm.x+1.6*bend;
    let packet=mc_packet(vec2f(mm.x/7.2,transverse/.39),sc);
    let grit=mc_grain(mm/.85-6.2,sc);
    // A finite burnish mark tapers at both ends. Stagger and tip the
    // segments independently to avoid combs continuing from pit to pit.
    let track=vec2f(mm.x/8.2,transverse/.86);
    let lane=i32(floor(track.y));
    let travel=track.x+lattice(vec3i(lane,7,92));
    let id=vec3i(i32(floor(travel)),lane,28);
    let along=fract(travel)-.5;
    let line=fract(track.y)-.22-.56*lattice(id)-.31*along*(2.*lattice(id+9)-1.);
    let end=1.-smoothstep(.18+.18*lattice(id+31),.48,abs(along));
    let scratch=end*(1.-smoothstep(.035,.15,abs(line)))*smoothstep(-.34,.42,bend+flow);
    let gouge=abs(transverse+12.5+2.3*mc_noise(mm/16.,sc)+.22*grit);
    let cut=exp(-gouge/.38)*smoothstep(-.2,.44,flow+.41);
    let host=peen.height_mm-.020*scratch-.67*cut;
    let corrosion=mc_grain(mm/3.1+9.8,sc);
    let runoff=mc_grain(mm/18.2+14.,sc)+.32*mc_noise(bed/vec2f(9.,26.)-3.2,sc);
    let sheltered=.84*peen.cavity+.80*cut+.10*scratch;
    let wear=max(peen.rim,smoothstep(.50,.92,1.-sheltered));
    let oxide=mc_crevice_deposit(host,peen.curvature+.51*cut+.09*scratch,wear,
                    patina*(.29+1.03*sheltered+.43*runoff+.25*corrosion));
    // The old cuprite skin must form first. Only long-wet patches carry the
    // thicker carbonate crust. Dry depressions still show the original metal.
    let spore=mc_grain((mm+.37*vec2f(corrosion,grit))/.46+37.6,sc);
    let carbonate=1.18*runoff+.65*corrosion+.39*grit+.28*spore+.64*cut+.41*peen.cavity;
    let crust=oxide*smoothstep(.47,.78,carbonate);
    let camber=2.4-.00255*(mm.x+.29*mm.y+8.)*(mm.x+.29*mm.y+8.)+.97*flow;
    let h=camber+host+.21*crust*(.60+.31*grit+.23*spore)+.0025*packet.x;
    return BronzeWork(peen,direction,cut,scratch,crust,oxide,grit,h,packet.y);
}
fn hammered_patinated_bronze(p: vec3f,n: vec3f,patina: f32,fp: f32) -> MicroSurface {
    let point=p*1000.; let mm=point.xy; let sc=mc_footprint(p,fp);
    let g=mc_bronze_work(mm,patina,sc);
    let x=.5*sc*dpdx(mm); let y=.5*sc*dpdy(mm);
    let dh=vec2f(mc_bronze_work(mm+x,patina,sc).h-mc_bronze_work(mm-x,patina,sc).h,
                 mc_bronze_work(mm+y,patina,sc).h-mc_bronze_work(mm-y,patina,sc).h);
    let jet=mc_microrelief(mm/.86,point,.009+.041*g.crust,sc);
    let polished=saturate(.24+.75*g.peen.rim+.12*g.scratch-.19*g.peen.cavity);
    let metal=mix(vec3f(.25,.103,.052),vec3f(.70,.39,.17),polished);
    let cuprite=vec3f(.086,.035,.020)*(.86+.46*g.grit);
    let aggregate=mc_grain(mm/.45+8.1,sc);
    let malachite=mix(vec3f(.011,.063,.041),vec3f(.17,.416,.33),
                       saturate(.38+.51*g.grit+.38*aggregate+.17*g.crust));
    let weathered=.54+.43*mc_grain(mm/8.4+8.9,sc);
    let oxide=clamp(weathered,0.,1.)*g.oxide;
    let coverage=1.-(1.-oxide)*(1.-g.crust);
    var s=micro_surface_default(mix(mix(metal,cuprite,oxide),malachite,g.crust),mc_reconstruct_normal(point,n,dh/sc,jet.yz));
    s.height_m=.001*(g.h+jet.x);
    s.metallic=1.-coverage;
    s.roughness=mc_fold_roughness(mix(mix(.42-.17*polished,.59,oxide),.78+.13*saturate(.45+.61*g.grit),g.crust),
                                   jet.w+.00027*g.lost*(1.-coverage));
    s.anisotropy=.82*(1.-coverage); s.tangent=vec3f(g.direction,0);
    s.micro_ao=1.-.26*g.peen.cavity-.23*g.cut;
    return s;
}

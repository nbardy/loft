// Object-local XY slab, millimetres inside. The four relief histories all see
// the same light through the studio's ray hit and four-direction horizon.
fn stone_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }
fn stone_weather(q: vec2f) -> f32 {
    return .57*stone_noise(q)+.28*stone_noise(2.09*NOISE_ROT*q+7.1)
        +.15*stone_noise(4.37*transpose(NOISE_ROT)*q-3.8);
}

struct StoneFabric {
    pigment: vec3f, relief: f32, mica: f32, quartz: f32, grain_var: f32, inset: f32
}
fn stone_fabric_with_mafics(mm: vec2f, size: f32, fp: f32, exposed: bool) -> StoneFabric {
    let twist=vec2f(stone_weather(mm/(1.3*size)+3.1),stone_weather(mm/(1.7*size)-8.3));
    let bed=NOISE_ROT*mm+size*.32*twist;
    let fine_keep=bandlimit_weight(1.,fp/(.32*size));
    let fines=stone_weather(bed/size*2.6+9.)*fine_keep;
    let q=bed*vec2f(.83,1.22)+.12*size*vec2f(fines,-fines);
    let host=mc_polycrystal(q,size,.99);
    // Later minerals fill pockets between early feldspars. Switching at a
    // host boundary keeps each lath intact while varying the grain population.
    var c=host; var pitch=size;
    if host.grain_phase+.18*stone_noise(mm/(6.*size))<.41 {
        pitch=.37*size;
        c=mc_polycrystal(NOISE_ROT*q+8.3,pitch,1.);
    }
    let zoning=stone_weather(mm/(9.3*size)+5.);
    let grade=c.cell_id_hash+.21*zoning;
    let mica=1.-smoothstep(.115,.18,grade);
    let quartz=smoothstep(.51,.65,grade);
    let tilt=c.grain_cleavage_normal.xy/c.grain_cleavage_normal.z;
    // A late intergrowth also ends at the older host boundary. Taper
    // displaced minerals on both contacts before differentiating height.
    let interior=smoothstep(0.,.19*pitch+.40*fp,min(c.edge_dist_mm,host.edge_dist_mm));
    let margin=1.-interior;
    let clouds=stone_weather(mm/(.32*size)+2.7*twist)*fine_keep;
    let shell=smoothstep(-.22,.46,clouds+.50*fines+.24*zoning);
    let contact=margin*smoothstep(-.18,.42,fines+.48*clouds);
    let feld=mix(vec3f(.285,.268,.244),vec3f(.437,.405,.360),.53*shell+.47*c.grain_phase);
    let smoky=mix(vec3f(.154,.180,.209),vec3f(.360,.354,.336),.65*shell+.35*c.grain_phase);
    var mafic_color=vec3f(.106,.103,.100)+.042*(c.grain_phase-.5);
    let lamella=.32+.39*c.grain_phase;
    let cleavage=smoothstep(.53,.88,sin(6.28318*dot(mm,normalize(tilt+vec2f(.012,.019)))/lamella))
        *bandlimit_weight(1.,fp/lamella)*smoothstep(-.10,.45,fines+.26*clouds);
    let dust_q=mm/.56+.63*twist;
    let dust=stone_noise(dust_q)*bandlimit_weight(1.,fp/.56);
    let grit=stone_noise(2.17*NOISE_ROT*dust_q+6.8)*bandlimit_weight(1.,2.17*fp/.56);
    let inclusion=smoothstep(.23,.76,.63*dust+.37*grit+.26*clouds);
    var dark=mica;
    var flake=mica;
    var ledge=0.;
    if exposed {
        let axis=normalize(tilt+vec2f(.012,.019));
        let across=dot(c.offset_mm,vec2f(-axis.y,axis.x));
        let along=dot(c.offset_mm,axis);
        // Amphibole grows as a narrow blade within the older crystal pocket.
        // The remaining dark books are biotite and own the dielectric flake.
        let amphibole=f32(c.grain_phase<.42);
        let blade=1.-smoothstep(.12,.25,abs(across)/max(.001,pitch));
        dark=mica*mix(1.,blade,amphibole);
        flake=mica*(1.-amphibole)*interior;
        mafic_color=mix(vec3f(.045,.035,.028),vec3f(.036,.048,.053),amphibole)
            +.018*(c.grain_phase-.5);
        // Feldspar cleaves in short steps. Quartz keeps the irregular chip
        // from the original grain instead of acquiring the parallel planes.
        let layer=fract(along/(1.38*lamella)+.37);
        let terrace=smoothstep(.25,.40,layer)-smoothstep(.64,.97,layer);
        let fresh=smoothstep(-.24,.36,fines+.54*clouds);
        ledge=interior*bandlimit_weight(1.,fp/(1.38*lamella))
            *(.036*terrace*fresh*(1.-quartz)*(1.-dark)+.048*shell*quartz);
    }
    let col=mix(mix(feld,smoky,quartz),mafic_color,dark)
        +.038*fines+.031*clouds+.029*dust+.014*grit-.062*inclusion*(1.-mica)-.031*contact+.012*cleavage*mica;
    let lift=pitch*(.034*(c.grain_phase-.5)*interior-.024*contact-.016*quartz*interior);
    let cut=-mix(.18,.49,mica)*dot(c.offset_mm,tilt)*interior+.071*shell+.006*cleavage*mica;
    // Identities are compact patches; their edge harmonics disappear first.
    let keep=1.-smoothstep(.06,.42,fp/pitch);
    return StoneFabric(mix(vec3f(.29,.281,.266),col,keep),keep*(cut+lift+ledge),
        mix(select(.16,.07,exposed),flake,keep),mix(.39,quartz,keep),.017*(1.-keep*keep),keep*interior);
}
fn stone_fabric(mm: vec2f, size: f32, fp: f32) -> StoneFabric {
    return stone_fabric_with_mafics(mm,size,fp,false);
}

// Three rock elevations define each face. Distort the sample lattice at
// fracture scale before triangulation so ridges meet at irregular vertices.
fn stone_planes(mm: vec2f, spacing: f32, seed: f32) -> f32 {
    let coarse=NOISE_ROT*mm/spacing+vec2f(seed,.73*seed);
    let warp=vec2f(stone_noise(coarse*.76+7.2),stone_noise(coarse*.81-4.3));
    let q=coarse*vec2f(.86,1.14)+.35*warp;
    let cell=vec2i(floor(q)); let f=fract(q);
    let a=lattice(vec3i(cell,34)); let b=lattice(vec3i(cell+vec2i(1,0),34));
    let c=lattice(vec3i(cell+vec2i(0,1),34)); let d=lattice(vec3i(cell+vec2i(1,1),34));
    // Pick the diagonal per quadrilateral. Adjacent edges interpolate the
    // same two elevations regardless of how their faces were triangulated.
    let diag=lattice(vec3i(cell,51));
    let rise=select(a+f.x*(b-a)+f.y*(c-a),
                    d+(1.-f.x)*(c-d)+(1.-f.y)*(b-d),f.x+f.y>1.);
    let fall=select(a+f.x*(d-c)+f.y*(c-a),a+f.x*(b-a)+f.y*(d-b),f.x>f.y);
    let t=f*f*(3.-2.*f);
    let rounded=mix(mix(a,b,t.x),mix(c,d,t.x),t.y);
    // Abrasion rounds some ridges. The exposed ones retain their measured
    // slope change without extending every triangle edge through the stone.
    let exposed=.32+.49*smoothstep(-.38,.47,warp.x+.36*warp.y);
    return 2.*mix(rounded,select(rise,fall,diag>.5),exposed)-1.;
}

// A sheet front advances along an irregular isocontour of the stress field.
// Where the sheet feathers into sound rock both its ledge and shadow end.
fn stone_sheet(mm: vec2f) -> f32 {
    let q=vec2f(mm.x+.25*mm.y,mm.y-.19*mm.x);
    let stress=.62*stone_planes(q,143.,2.6)+.38*stone_noise(q/160.+4.3);
    let scallop=stone_weather(q/21.-2.3)+.3*stone_weather(q/6.7);
    let d=stress+.027*scallop;
    let intact=smoothstep(-.23,.36,stone_weather(mm/105.+7.2));
    return intact*(smoothstep(-.010,.022,d)*5.8+3.9*clamp(d*2.,-.6,1.));
}

// Local modal zoning: neighbouring crystal-rich and mafic concentrations
// balance at longer wavelengths, while a displaced contact stays continuous.
fn stone_zoning(mm: vec2f) -> f32 {
    let q=NOISE_ROT*mm/71.+.28*vec2f(stone_noise(mm/81.),stone_noise(mm/64.+4.));
    return .5*(stone_noise(q)-stone_noise(q+vec2f(1.08,.41)));
}

// Elevation of a worn ledge cut by two planes. Widths control the slopes
// and the intact top independently. The near edge is the sharper break.
fn stone_ledge(d: f32, rise: f32, top: f32, fall: f32) -> f32 {
    let t=saturate(min(1.+d/rise,1.-(d-top)/fall));
    return mix(t,t*t*(3.-2.*t),.22);
}

struct StoneState {
    color: vec3f, height: f32, rough: f32, micro_mm: f32, grain_gain: f32, coat: f32
}
fn granite_study_surface(p: vec3f,n: vec3f,fp_m: f32,g: StoneFabric,f: StoneState) -> MicroSurface {
    let point=p*1000.;
    let scale=fp_m/max(1e-9,max(length(dpdx(p)),length(dpdy(p))));
    let residual=mc_microrelief(point.xy/.69,point,1.,scale);
    // Gain changes at material contacts. Multiplying the jet after filtering
    // avoids differentiating a jump in the amplitude of the residual bands.
    let micro=vec4f(residual.xyz*f.micro_mm,residual.w*f.micro_mm*f.micro_mm);
    let h=f.height+f.grain_gain*g.relief;
    let norm=mc_reconstruct_normal(point,n,vec2f(dpdx(h),dpdy(h)),micro.yz);
    var s=micro_surface_default(f.color,norm);
    s.height_m=.001*(h+micro.x);
    s.roughness=mc_fold_roughness(f.rough,micro.w+g.grain_var*f.grain_gain*f.grain_gain);
    s.coat=f.coat; s.coat_rough=.29; s.ior=1.53;
    return s;
}

// Both the original studio and the Continuum donor read this same evaluated
// face. Only the adapter from physical elevation to a normal differs.
struct GraniteStudyFace { fabric: StoneFabric, finish: StoneState }

// Catchment and exposed beds share a broken joint trace. The second, oblique
// joint peters out before reaching the main seam.
fn coastal_joint_mm(mm: vec2f,crag: f32,fleck: f32) -> f32 {
    return mm.y+.34*mm.x+13.+29.*stone_planes(mm,198.,1.7)
        +6.4*stone_weather(mm/42.+6.)+2.1*crag+1.2*fleck+.43*stone_noise(mm/2.8);
}
fn weathered_coastal_granite_face(p: vec3f,fp: f32) -> GraniteStudyFace {
    let mm=p.xy*1000.; let g=stone_fabric(mm,3.2,1000.*fp);
    let bed=stone_weather(mm/135.+3.7);
    let crag=stone_weather(mm/34.-2.1);
    let fleck=stone_weather(mm/5.1+1.4);
    let seam=coastal_joint_mm(mm,crag,fleck);
    let branch=mm.x-.48*mm.y-241.+25.*stone_noise(mm/180.-8.);
    let distance=min(abs(seam),abs(branch)+max(0.,20.+mm.y)*.23);
    let open=.24+.89*smoothstep(-.27,.46,crag+.43*fleck);
    let joint=exp(-distance/max(.40*1000.*fp,.75*open));
    let bank=exp(-distance/11.);
    let plane=stone_planes(mm,82.,6.3);
    let sheet=stone_sheet(mm);
    let crest=min(.082*mm.x+.032*mm.y+6.,min(-.048*mm.x+.105*mm.y+20.,.033*mm.x-.094*mm.y+28.))-6.;
    // A sheet can spall only where the crack reaches the outer face. Leave
    // long intact panels between the active joint and the older break.
    let along=vec2f(mm.x+.43*mm.y,mm.y-.29*mm.x);
    let older=along.y-334.+71.*stone_noise(along/424.+3.)+8.*crag;
    let near_break=max(exp(-abs(seam)/103.),.82*exp(-abs(older)/67.));
    let outcrop=.22+.78*near_break;
    let bench=smoothstep(-5.6,3.1,older)*(11.+4.5*bed);
    let peel=stone_ledge(seam-5.-5.*crag,22.+7.*bed,5.,66.+19.*bed);
    let old_lip=stone_ledge(older+7.+4.*crag,31.,9.,82.);
    let exposed=.42+.58*smoothstep(-.54,.48,stone_weather(along/171.+5.));
    let face=(6.+9.3*near_break)*plane+outcrop*sheet+1.45*crest+bench+2.1*bed
        -1.9*abs(stone_noise(NOISE_ROT*mm/66.+8.))+16.*(peel-.42)*exposed+17.*old_lip;
    // One bank lifted along the joint. The lower weathered lip rejoins
    // sound rock at either end, leaving a finite second shelf on this face.
    let opening=smoothstep(-.52,.54,stone_weather(mm/163.+2.7));
    let wall=2.3+4.4*opening;
    let offset=(smoothstep(-wall,.41*wall,seam)-.5)*(4.1+8.8*opening);
    let tongue=smoothstep(-180.,-27.,mm.x)*(1.-smoothstep(164.,407.,mm.x));
    let rear=seam-tongue*(32.+17.*bed+8.*crag);
    let lip=tongue*3.6*(smoothstep(-1.6,1.9,rear)-smoothstep(-wall,.41*wall,seam));
    let h=face+offset+lip-2.2*joint-1.8*bank+.43*crag;
    let water=stone_weather(vec2f(mm.x+.13*mm.y+9.*crag,mm.y)/vec2f(62,228)+7.2);
    let damp=smoothstep(.02,.63,water+.30*bank+.18*bed)*(.31+.69*near_break);
    let growth=stone_weather(mm/47.+3.8)+.30*crag+.13*fleck-.28*damp;
    let granules=stone_weather(mm/2.7+1.8*vec2f(crag,fleck))*bandlimit_weight(1.,1000.*fp/2.7);
    let colony=smoothstep(.30,.47,growth+.25*fleck+.18*granules);
    let broken=smoothstep(-.48,.31,.35+granules+.26*fleck-.29*g.mica*g.inset);
    let ledge_exposure=smoothstep(-.44,.54,stone_noise(along/285.-11.));
    let lichen=colony*broken*(.22+.78*ledge_exposure);
    let enclave=1.-smoothstep(.72,1.02,length((mm-vec2f(124.,-76.)+7.*vec2f(crag,bed))/vec2f(39.,18.))+.11*fleck);
    // The original igneous concentrations cross later joints. Differential
    // weathering exposes a shallow relief over the same mineral population.
    let zone=stone_zoning(mm*1.40);
    let rind=vec3f(.213,.224,.226)+bed*.040+crag*.024+plane*.030-.060*enclave
        +vec3f(.113,.108,.097)*zone+.023*peel*exposed-.021*old_lip;
    var base=rind+.163*(g.pigment-vec3f(.29,.281,.266));
    base=mix(base,vec3f(.286,.298,.242)+fleck*.041+.030*granules,.63*lichen);
    base*=1.-.39*damp-.15*bank;
    let iron=bank*smoothstep(-.36,.42,crag+.37*fleck);
    base=mix(base,vec3f(.235,.150,.088),.50*iron);
    let moss=bank*smoothstep(.13,.66,water+crag);
    base=mix(base,vec3f(.131,.158,.092),.65*moss)*(1.-.30*joint);
    let bare=1.-.72*lichen;
    let friable=smoothstep(-.14,.46,stone_weather(mm/8.4+.59*vec2f(fleck,crag)));
    // Etching follows a connected weathering pocket. A step in susceptibility
    // at every mineral ID would put a dark contour around each mica grain.
    let pit=.54*friable*(1.-.65*colony)*(.39+.41*damp+.12*g.inset*g.mica);
    return GraniteStudyFace(g,StoneState(base,h+1.7*zone+.32*lichen-pit,.65-.15*damp-.20*bare*g.mica,
        .030-.013*g.mica,.33*bare,.16*damp));
}
fn weathered_coastal_granite(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let face=weathered_coastal_granite_face(p,fp);
    return granite_study_surface(p,n,fp,face.fabric,face.finish);
}

fn aji_granite_face(p: vec3f,fp: f32,landmark: bool) -> GraniteStudyFace {
    return aji_granite_cut(p,fp,landmark,stone_fabric(1000.*p.xy,2.,1000.*fp),1.);
}
fn aji_granite_cut(p: vec3f,fp: f32,landmark: bool,g: StoneFabric,marks: f32) -> GraniteStudyFace {
    let mm=1000.*p.xy;
    let bed=stone_weather(mm/125.+3.4); let wear=stone_weather(mm/47.+6.5);
    let grit=stone_weather(mm/2.5-9.);
    let course=vec2f(.926*mm.x+.378*mm.y,-.378*mm.x+.926*mm.y);
    let gang=stone_weather(mm/74.+3.3);
    let edge=course.y+10.*stone_noise(mm/71.+4.)+3.2*wear+2.2*gang;
    let row=floor(edge/12.8); let mid=vec3i(i32(row),12,19);
    let travel=course.x/17.8+lattice(mid)*9.;
    let mark=vec3i(i32(floor(travel)),i32(row),73);
    let u=(fract(travel)-(.47+.22*(lattice(mark)-.5)))/(.26+.20*lattice(mark+8));
    let v=(fract(edge/12.8)-.5+.15*(lattice(mark+2)-.5))/(.19+.08*lattice(mark+9))+.37*u;
    // A point pushes forwards through the grain. The deep end breaks out
    // abruptly, while the shallow end fades into the next blow in its row.
    let path=v+.20*u*u+.24*grit;
    let width=.94-.22*clamp(u,-1.,1.);
    let trench=1.-smoothstep(.0,width,abs(path));
    // The footprint closes inside its own interval even for off-centre
    // strikes; a surviving endpoint would cut a straight slit at every wrap.
    let travel_window=smoothstep(.01,.17,fract(travel))*(1.-smoothstep(.82,.99,fract(travel)));
    let entry=smoothstep(-1.14,-.55,u)*(1.-smoothstep(.10,1.34,u))*travel_window;
    let envelope=smoothstep(-.27,.62,.22+.62*gang+.50*wear+.50*(lattice(mark+11)-.5));
    let hollow=envelope*entry*trench;
    let shoulder=envelope*entry*exp(-abs(path-width*.77)/.26)*smoothstep(-1.03,-.32,u);
    let fall=stone_weather(vec2f(mm.x+.12*mm.y+11.*wear,mm.y)/vec2f(57,156)+8.3);
    let patina=smoothstep(-.15,.53,fall+.28*bed);
    // The mason changes attack along shallow hewn courses. Dry high faces
    // retain their body tone, while the sheltered margins hold more patina.
    let shoulder_y=course.y+91.+3.2*wear;
    let margin=exp(-abs(shoulder_y)/68.);
    let zone=stone_zoning(1.40*mm+38.);
    let base=vec3f(.213,.225,.230)+vec3f(.125,.119,.106)*zone+.157*(g.pigment-vec3f(.29,.281,.266))
        +.044*bed+.023*wear+shoulder*(.033+.019*g.quartz)-.027*hollow;
    let impact=(.39*shoulder+.74*hollow)*(.36+.64*g.inset*g.quartz);
    let peen=mc_hammer_peen(mm,1.42,.32);
    let peen_keep=bandlimit_weight(1.,1000.*fp/1.42);
    let bruised=impact*peen.cavity*peen_keep;
    // The recurring point strikes and peening belong to the dressed bed.
    // The single battered shoulder below belongs only to the study outcrop.
    if !landmark {
        let dressed=vec3f(.167,.183,.190)+.41*(g.pigment-vec3f(.29,.281,.266))
            +marks*(shoulder*(.033+.019*g.quartz)-.047*hollow+.064*bruised);
        let relief=marks*(-1.28*hollow+.26*shoulder+.20*grit*envelope+impact*peen.height_mm*peen_keep);
        return GraniteStudyFace(g,StoneState(dressed,relief,.64-.18*g.mica,.029,.29,0.));
    }
    let runnel=mm.x+.14*mm.y+49.+17.*stone_weather(mm/131.+1.6)+3.8*wear;
    let trickle=exp(-abs(runnel)/(13.+4.*wear))*(.58+.32*wear+.10*hollow);
    let age=mix(base+bruised*.064,vec3f(.105,.129,.109)+.024*bed,(.25+.35*margin)*patina)*(1.-.29*trickle);
    let bedding=stone_planes(mm,103.,8.1);
    let toolfield=stone_planes(vec2f(course.x*.61,course.y),54.,9.3);
    // Below the upper face the point chisel follows a battered shoulder.
    // Two changes of pitch turn its normal towards and then away from light.
    let dressed=stone_ledge(shoulder_y,28.,12.,79.);
    let lower=stone_ledge(shoulder_y+132.+2.*wear,18.,8.,57.);
    let shoulder_plane=.23*min(0.,shoulder_y)-.16*min(0.,shoulder_y+78.)+15.*dressed+9.*lower;
    let h=shoulder_plane+4.3*bedding+2.9*toolfield+2.4*bed+1.2*wear+.8*zone-1.28*hollow+.26*shoulder+.20*grit*envelope;
    return GraniteStudyFace(g,StoneState(age+.020*toolfield+.018*dressed-.013*lower,h+impact*peen.height_mm*peen_keep,.64-.18*g.mica,.029,.29,.055*patina));
}
fn chiselled_aji_granite_face(p: vec3f,fp: f32) -> GraniteStudyFace {
    return aji_granite_face(p,fp,true);
}
fn chiselled_aji_granite(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let face=chiselled_aji_granite_face(p,fp);
    return granite_study_surface(p,n,fp,face.fabric,face.finish);
}

fn split_sierra_granite(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=1000.*p.xy; var g=stone_fabric(mm,4.1,1000.*fp);
    let bed=stone_weather(mm/99.-7.6); let hackle=stone_weather(mm/17.+4.);
    let seam=mm.y-.43*mm.x-13.+14.*stone_weather(mm/142.+5.)
        +2.8*stone_weather(mm/28.-4.)+.56*hackle;
    let width=3.3+2.6*bed+.59*hackle;
    let vein=1.-smoothstep(width-.9,width+1.3,abs(seam));
    if vein>0. {
        let fine=stone_fabric(mm,1.02,1000.*fp);
        g=StoneFabric(mix(g.pigment,fine.pigment,vein),mix(g.relief,fine.relief,vein),
            mix(g.mica,.24*fine.mica,vein),mix(g.quartz,fine.quartz,vein),mix(g.grain_var,fine.grain_var,vein),
            mix(g.inset,fine.inset,vein));
    }
    let plane=stone_planes(mm,75.,2.6);
    let stepbed=stone_noise(NOISE_ROT*mm/83.+2.6)+.22*bed+.055*hackle;
    let shelf=smoothstep(-.035,.041,stepbed)*smoothstep(-.40,.34,bed+.42*hackle);
    let chip=stone_planes(mm,12.7,7.8)*smoothstep(-.30,.44,hackle+.23*bed);
    let front=mm.y+.51*mm.x+25.+11.*bed+1.7*hackle;
    let shell=mc_conchoidal_chip(mm,front,16.);
    let h=13.4*plane+4.2*bed+3.3*shelf-2.7*abs(stepbed)+.91*hackle+.94*chip
        +.63*shell.height_mm+2.3;
    let dry=vec3f(.256,.247,.230)+.49*(g.pigment-vec3f(.29,.281,.266));
    let aplite=vec3f(.354,.337,.298)+.27*(g.pigment-vec3f(.29,.281,.266));
    let schlieren=stone_zoning(vec2f((mm.x+.48*mm.y)*.44,mm.y-.16*mm.x)+52.);
    let dark_lens=smoothstep(.19,.53,schlieren+.17*hackle)*smoothstep(-.25,.53,bed+.36);
    let base=mix(dry,aplite,.74*vein)+.054*bed+.031*hackle+.045*plane
        +.074*schlieren-.065*dark_lens*(1.-vein);
    var s=granite_study_surface(p,n,fp,g,StoneState(max(base,vec3f(.034)),h,.56-.29*g.mica-.13*g.quartz+.035*vein,
        .044-.027*g.mica,mix(.73,.37,vein),0.));
    s.sss_weight=.085*g.quartz;
    s.sss_color=clamp(g.pigment*1.09,vec3f(.07),vec3f(.55));
    s.sss_radius_mm=.57;
    return s;
}

fn flamed_honed_granite(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=1000.*p.xy; let g=stone_fabric(mm,3.55,1000.*fp);
    let cut=mm.x+.21*mm.y-4.;
    let hot=1.-smoothstep(-1.45,1.45,cut);
    let bevel=saturate((cut+1.45)/2.90);
    let bed=stone_weather(mm/82.+3.6); let fleck=stone_weather(mm/2.3+8.4);
    let spall=smoothstep(-.19,.39,fleck+.61*g.inset*(g.quartz-.39));
    let relief=-.037*mm.x+.048*mm.y+hot*(.22*g.inset*(g.mica-.16)-.28*spall+.19*fleck)+1.6*bevel;
    let mineral=vec3f(.203,.209,.214)+.53*(g.pigment-vec3f(.29,.281,.266));
    let zone=stone_zoning(vec2f(mm.x*.67,mm.y-.24*mm.x)+65.);
    let base=mineral*(.75+.19*bed+.31*zone)+hot*(.102+.023*spall);
    return granite_study_surface(p,n,fp,g,StoneState(base,relief,
        mix(.29-.033*g.mica,.73-.095*g.mica,hot),mix(.002,.042,hot),
        mix(.018,.91,hot),.0));
}

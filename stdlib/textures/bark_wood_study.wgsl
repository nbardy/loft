//@import "../noise/value3.wgsl"
//@import "../noise/grad_deriv.wgsl"
//@import "../noise/ridged_spectra.wgsl"
//@import "micro_filter.wgsl"
//@import "micro_atoms.wgsl"
//@import "../materials/dfg_lut.wgsl"
//@import "../materials/openpbr.wgsl"
//@import "../materials/micro_surface.wgsl"

// Axial wood chart in mm. A slant through the depth carries longitudinal
// fibres over the studio's bevel without changing the front face's pitch.
fn wood_mm(p: vec3f) -> vec2f { return 1000.*vec2f(p.x+.58*p.z,p.y-.16*p.z); }
fn wood_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }
fn wood_wave(t: f32) -> f32 { return sin(6.2831853*t); }
// Supply the actual footprint in the transformed band, in cycles per tap.
fn wood_band(q: vec2f, pitch: f32) -> f32 {
    return wood_noise(q)*bandlimit_weight(1.,pitch);
}

// A finite opening in one drying plane. The segment closes before its cell
// changes identity. Coarse wandering and the two lips share one distance.
struct WoodCheck { opening: f32, bank: f32, step: f32 }
fn wood_check(q: vec2f, pitch: vec2f, width: f32, seed: f32) -> WoodCheck {
    let x=q.x/pitch.x+.47;
    let col=i32(floor(x));
    let y=q.y/pitch.y+lattice(vec3i(col,13,i32(seed)));
    let id=vec3i(col,i32(floor(y)),i32(seed));
    let along=2.*(fract(y)-.5);
    let end=1.-smoothstep(.18,.99,abs(along));
    let dx=(fract(x)-.5-.38*(lattice(id+3)-.5))*pitch.x;
    let line=dx+.085*pitch.x*along*along+.9*wood_noise(q/vec2f(12,24)+seed);
    let aperture=width*end*(.42+.86*lattice(id+1));
    let crack=end*exp(-abs(line)/max(.06,aperture));
    let lip=end*exp(-abs(line-2.8*aperture)/(.08*pitch.x));
    return WoodCheck(crack,lip,end*smoothstep(-2.,1.3,line)*exp(-abs(line)/(.14*pitch.x)));
}

alias WoodPitches = array<f32,7>;
struct WoodFace {
    color: vec3f, height: f32, rough: f32, fibre: vec2f, micro_mm: f32, oil: f32,
    fabric_chart: vec2f, detail_charts: array<vec2f,4>,
}

// In the grain chart, spring growth and exposed fibres have different
// lengths. Both carry a longitudinal taper and filtered pigment breakup.
fn wood_fabric(q: vec2f,sc: WoodPitches) -> f32 {
    return .46*wood_band(q/vec2f(1.68,13.)+2.6,sc[0])
        +.32*wood_band(q/vec2f(.67,3.8)-5.4,sc[1])
        +.22*wood_band(q/vec2f(.27,1.7)+4.1,sc[2]);
}

// One ragged lamination ends in several teeth. Keep its crown inside
// its cell on all sides so neither height nor colour jumps on a bin edge.
fn wood_slip(q: vec2f, pitch: vec2f, seed: i32) -> vec2f {
    let x=q.x/pitch.x+.37;
    let col=i32(floor(x));
    let y=q.y/pitch.y+lattice(vec3i(col,seed,21));
    let id=vec3i(col,i32(floor(y)),seed);
    let xy=fract(vec2f(x,y))-.5;
    let edge=xy.x+.09*(lattice(id+4)-.5)+.14*xy.y;
    let teeth=wood_noise(vec2f(q.x/1.7,q.y/38.)+f32(seed));
    let tip=xy.y+.11*teeth+.13*(lattice(id+9)-.5);
    let end=smoothstep(-.48,-.14,xy.y)*(1.-smoothstep(.12,.34,tip));
    let w=.07+.30*lattice(id+7);
    let side=1.-smoothstep(w*.35,w,abs(edge)+.12*max(0.,tip));
    let whole=end*side;
    return vec2f(whole,whole*(.55+1.3*edge+.46*tip));
}

fn old_growth_cedar_bark_face(mm: vec2f,sc: WoodPitches,fp: f32) -> WoodFace {
    return wood_cedar_bark(mm,sc,true);
}

// The nature page adds live moss later. Omit it from both pigment and
// relief here, including the two offset probes that supply the slope.
fn old_growth_cedar_bark_clean(mm: vec2f,sc: WoodPitches,fp: f32) -> WoodFace {
    return wood_cedar_bark(mm,sc,false);
}

fn wood_cedar_bark(mm: vec2f,sc: WoodPitches,crevice_moss: bool) -> WoodFace {
    let lean=mm.x+.055*mm.y+25.*wood_noise(mm/vec2f(135,271)+2.2)
        +10.*wood_noise(mm/vec2f(56,119)-4.)+2.1*wood_noise(mm/vec2f(13,38)+1.7);
    let q=vec2f(lean,mm.y);
    // Secondary fissures die into the primary bast channel as their crest
    // loses thickness. The same exposure decides colour, relief and moss.
    let stem=wood_wave(lean/87.+.25*wood_noise(q/vec2f(85,164)+3.7));
    let flank=wood_noise(q/vec2f(26,103)-1.6);
    let split=.56*wood_wave(lean/49.+.41*wood_noise(q/vec2f(65,83)-7.1));
    let weather=wood_noise(vec2f(lean/38.,mm.y/97.)+8.4);
    let layer=.54*stem+.53*flank+.66*split+.46*weather;
    let crown=smoothstep(-.64,.73,layer);
    let trough=1.-smoothstep(-.87,-.22,layer);
    let ribbon=lean+3.7*wood_noise(q/vec2f(15,58))+.8*wood_noise(q/vec2f(5,17));

    let slip=wood_slip(vec2f(ribbon,mm.y),vec2f(13.,83.),34);
    let torn=wood_slip(vec2f(ribbon+.10*mm.y,mm.y),vec2f(5.3,34.),23);
    let fabric_q=vec2f(ribbon+.56*wood_noise(mm/vec2f(4.,9.)),mm.y);
    let tissue=wood_fabric(fabric_q,sc);
    let strand=wood_noise(vec2f(ribbon/2.9,mm.y/26.)+7.3);
    let packet_q=vec2f(mm.y/13.,ribbon/1.28);
    let packet=mc_packet_at_pitch(packet_q,sc[3]).x;
    let split_tip=smoothstep(-.55,.32,strand+.46*flank);
    // Abrasion crosses the longitudinal ribbons. Successive shallow chips
    // truncate the silver skin and leave a fibre wall at one broken edge.
    let chip_q=vec2f(ribbon+.31*mm.y,mm.y-.17*ribbon)
        +1.9*vec2f(wood_noise(mm/5.4+8.),wood_noise(mm/4.8-3.));
    let shell=.54*wood_band(chip_q/vec2f(2.5,4.1)+1.7,sc[4])
        +.30*wood_band(NOISE_ROT*chip_q/1.24-4.2,sc[5])+.16*wood_band(chip_q/.51+5.,sc[6]);
    let local=wood_noise(vec2f(ribbon/7.,mm.y/16.)+1.3);
    let worn=smoothstep(-.57,.39,local+.40*flank);
    let chip=worn*smoothstep(-.12,.19,shell+.11*strand);
    let chip_wall=worn*(1.-smoothstep(.04,.34,abs(shell+.11*strand)));
    let raw_edge=wood_slip(vec2f(ribbon-.14*mm.y+1.7*flank,mm.y),vec2f(3.7,38.),91).x;
    let fray=raw_edge*smoothstep(-.55,.10,layer)*(1.-smoothstep(.34,.90,layer));
    let fibre=(.24*strand+.065*packet*split_tip)*(.36+.64*crown)+.025*tissue+.36*fray+.12*chip-.036*chip_wall;
    let rip=wood_check(vec2f(ribbon+.06*mm.y,mm.y),vec2f(47,171),1.44,82.);
    let peel=smoothstep(-.25,.42,layer+.33*flank);
    let h=8.6*(crown-.45)+2.7*layer+1.4*flank+fibre
        +1.3*slip.y+.67*torn.y+2.1*peel-3.5*rip.opening;
    let bast=mix(vec3f(.065,.020,.009),vec3f(.232,.080,.029),1.-trough);
    let rind=mix(vec3f(.215,.146,.094),vec3f(.378,.350,.307),.61+.29*flank+.10*strand);
    let peeled=clamp(.62*crown+.21*peel+.26*slip.x+.16*torn.x-.32*rip.opening,0.,1.);
    var col=mix(bast,rind,peeled)*(.93+.21*tissue+.10*strand)+.018*packet*split_tip+.038*fray;
    col=mix(col,vec3f(.135,.066,.033)+.022*strand,chip*(.035+.15*crown));
    col+=vec3f(.029,.026,.021)*chip_wall*(.4+.6*crown);
    var moss=0.;
    if crevice_moss {
        moss=trough*smoothstep(.17,.71,wood_noise(q/vec2f(24,44)+9.8)+.27*strand);
    }
    col*=.90+.18*crown;
    col=mix(col,vec3f(.077,.092,.040)+.013*strand,.46*moss*(.5+.5*smoothstep(-.45,.34,tissue)));
    return WoodFace(col,h+.46*moss,.76-.12*trough,
        vec2f(ribbon/.68,mm.y/2.4),.021,0.,fabric_q,
        array(packet_q,chip_q/vec2f(2.5,4.1)+1.7,NOISE_ROT*chip_q/1.24-4.2,chip_q/.51+5.));
}

fn knotted_burl_heartwood_face(mm: vec2f,sc: WoodPitches,fp: f32) -> WoodFace {
    let bend=mm.x+.18*mm.y+38.*wood_noise(mm/vec2f(103,138)+7.)
        +6.*wood_noise(mm/vec2f(38,70)-2.);
    let q=vec2f(bend,mm.y);
    let sites=q+vec2f(17.*wood_noise(q/110.+5.),26.*wood_noise(q/104.-1.));
    let box=sites/vec2f(168,206)+vec2f(.48,.54);
    let id=vec3i(vec2i(floor(box)),62);
    let center=.5+.27*(vec2f(lattice(id),lattice(id+9))-.5);
    let d=(fract(box)-center)*vec2f(168,206);
    let skew=vec2f(d.x+.17*d.y,d.y*.63);
    let r=length(skew);
    let radius=45.+12.*lattice(id+3);
    let vigor=.82+.18*smoothstep(.15,.64,lattice(id+1));
    let bud=vigor*(1.-smoothstep(0.,radius,r));
    // A buried branch pushes new growth around itself. The scalar stays
    // continuous at the envelope boundary; annual rings are its level sets.
    let grain=bend+(45.+24.*lattice(id+7))*bud+2.2*wood_noise(q/vec2f(12,28)+3.);
    let gc=vec2f(grain,mm.y);
    let tissue=wood_fabric(gc,sc);
    let radial=wood_noise(gc/vec2f(14,44)+9.);
    let twist=wood_noise(q/vec2f(49,75)-3.3);
    let field=.50*wood_wave(grain/79.+.23*twist)+.59*wood_noise(gc/vec2f(39,105)+3.5)+.35*twist;
    let ringphase=grain/3.9+.55*radial+.18*wood_noise(gc/vec2f(4.6,23.)-6.);
    let keep=bandlimit_weight(1.,sc[3]);
    let late=(.5+.5*wood_wave(ringphase));
    let annual=(late*late*late-.3125)*keep;
    let core=length(skew+vec2f(-5.4,1.8))+.65*radial+.26*tissue;
    let eye=1.-smoothstep(1.2,6.3,core);
    let weather=smoothstep(-.13,.79,-field+.39*wood_noise(q/vec2f(44,71)+5.));
    let check=wood_check(vec2f(bend+.12*grain+2.4*radial,mm.y),vec2f(91,208),1.32,33.);
    let socket=weather*smoothstep(-.21,.56,twist+.33*radial+.12*tissue);
    let scraped=smoothstep(-.63,.58,field+.28*bud-.32*weather);
    var col=mix(vec3f(.100,.042,.016),vec3f(.382,.187,.063),.32+.68*scraped);
    col=mix(col,vec3f(.051,.023,.012),.23*weather+.74*socket);
    col=mix(col,vec3f(.045,.017,.006),.91*eye);
    let swirl=wood_noise(gc/vec2f(7.3,16.)+6.);
    let pore_q=vec2f(grain+.82*swirl,mm.y)/vec2f(.59,2.1)+8.1;
    let parenchyma=wood_band(pore_q,sc[4]);
    let pore=smoothstep(.20,.68,parenchyma)*(.21+.79*late*late)*keep;
    col*=1.-.13*pore-.09*socket*tissue-(.18+.13*radial)*annual-.58*eye-.57*check.opening+.13*tissue+.085*radial;
    let h=6.2*field+4.3*bud-1.7*weather-2.1*eye-3.9*check.opening
        +1.2*check.bank+.17*annual+.045*tissue-1.8*socket;
    return WoodFace(col,h,.51+.18*weather,
        vec2f(grain/.68,mm.y/3.1),.010,0.,gc,
        array(vec2f(ringphase,0),pore_q,vec2f(0),vec2f(0)));
}

fn burnished_ash_staff_face(mm: vec2f,sc: WoodPitches,fp: f32) -> WoodFace {
    let drift=wood_noise(mm/vec2f(103,277)+3.5);
    let u=mm.x+.055*mm.y+12.*drift+3.2*wood_noise(mm/vec2f(48,168)-3.1);
    // A tangential cut exposes a crown of successive rings on either side of
    // the pith. Axial vessel streaks break where the tool leaves earlywood.
    let arch=sqrt(u*u+640.+(.11*mm.y+16.)*(.11*mm.y+16.));
    let ring=arch/3.6+.31*wood_noise(vec2f(u/19.,mm.y/69.)+1.7);
    let keep=bandlimit_weight(1.,sc[3]);
    let early=.5+.5*wood_wave(ring);
    let pores=wood_noise(vec2f((u+.31*wood_noise(mm/vec2f(3.5,8.7)))/.51,mm.y/3.1)+vec2f(.23*drift,5.));
    let vessel=smoothstep(.23,.75,pores)*early*early*keep
        *bandlimit_weight(1.,1000.*fp/.59);
    let seasonal=.66*wood_wave((u+10.*drift)/79.+.32*wood_noise(mm/vec2f(117,211)))
        +.52*wood_noise(vec2f(u/33.,mm.y/106.)-1.4);
    let fabric_q=vec2f(u+.30*wood_noise(mm/9.),mm.y);
    let tissue=wood_fabric(fabric_q,sc);
    let grip=exp(-dot(mm/vec2f(37,95),mm/vec2f(37,95)));
    let oil=smoothstep(-.42,.86,.62*wood_noise(mm/vec2f(56,78)-4.)-.68*seasonal+.26*grip);
    let ding=wood_check(vec2f(mm.y+.42*mm.x,mm.x),vec2f(82,34),.26,71.).opening;
    let col=mix(vec3f(.358,.215,.100),vec3f(.209,.115,.049),.68*oil)
        *(.98+.15*seasonal-.13*(early-.5)*keep-.30*vessel-.13*ding+.076*tissue);
    let h=.68*seasonal-.018*vessel-.10*ding+.024*(early-.5)*keep+.009*tissue;
    return WoodFace(col,h,.342-.074*oil,vec2f(u/.68,mm.y/4.6),.0028,oil,fabric_q,
        array(vec2f(ring,0),vec2f(0),vec2f(0),vec2f(0)));
}

fn weathered_split_timber_face(mm: vec2f,sc: WoodPitches,fp: f32) -> WoodFace {
    let grain=mm.x-.038*mm.y+9.*wood_noise(mm/vec2f(83,196)-7.3)
        +2.7*wood_noise(mm/vec2f(28,84)+3.1);
    let q=vec2f(grain,mm.y);
    let plane=wood_noise(q/vec2f(32,154)+2.3);
    let shifted=grain+16.*wood_noise(q/vec2f(70,190)-4.);
    let bank=.66*wood_wave(shifted/82.+.21*wood_noise(q/vec2f(84,143)+5.))+.59*plane;
    let fibre=grain+.78*wood_noise(q/vec2f(8,30)+1.2);
    let fabric_q=vec2f(fibre,mm.y);
    let tissue=wood_fabric(fabric_q,sc);
    let ribbon=wood_slip(vec2f(fibre,mm.y),vec2f(9.,63.),77);
    let ring=fibre/4.5+.67*wood_noise(q/vec2f(21,69)-3.);
    let keep=bandlimit_weight(1.,sc[3]);
    let late=.5+.5*wood_wave(ring);
    let rib=(late*late-.375)*keep;
    let check=wood_check(vec2f(grain+5.,mm.y+43.),vec2f(82,231),2.05,59.);
    // Different fibres fail at different axial heights. Restrict the ragged
    // end face to the lifted bank so intact wood continues on both sides.
    let strip=floor((grain+38.)/81.);
    let end_y=mm.y+17.+138.*(lattice(vec3i(i32(strip),31,8))-.5);
    let crosscut=end_y+15.*wood_noise(vec2f(grain/10.,end_y/67.))
        +4.*wood_noise(vec2f(fibre/2.8,mm.y/24.));
    let tongue=smoothstep(.0,.14,fract((grain+38.)/81.))*(1.-smoothstep(.83,1.,fract((grain+38.)/81.)));
    let tear=exp(-abs(crosscut)/8.)*smoothstep(-.4,.8,bank)*tongue;
    let split_face=smoothstep(-.65,.38,bank+.23*plane);
    let bleached=clamp(.18+.67*split_face+.18*plane,0.,1.);
    let h=3.9*bank+2.8*split_face+.52*ribbon.y+.055*tissue+2.2*check.step-5.5*check.opening+.42*check.bank
        +.23*rib+1.8*tear;
    let weather=wood_band(vec2f(fibre/6.3,mm.y/13.)+5.4,sc[4])
        +.40*wood_band(NOISE_ROT*mm/2.1-4.,sc[5]);
    let cut=tear*smoothstep(-.22,.34,weather+.46*rib);
    let patina=bleached+.07*wood_noise(q/vec2f(27,76)+3.1);
    var col=mix(vec3f(.122,.108,.083),vec3f(.354,.355,.335),patina);
    col=mix(col,vec3f(.237,.161,.089),.42*tear+.46*cut);
    col*=1.+.11*rib-.67*check.opening-.08*check.bank+.10*tissue+.058*ribbon.x+.052*weather;
    return WoodFace(col,h,.69-.052*bank,
        vec2f(fibre/.76,mm.y/3.3),.012,0.,fabric_q,
        array(vec2f(ring,0),vec2f(fibre/6.3,mm.y/13.)+5.4,NOISE_ROT*mm/2.1-4.,vec2f(0)));
}

fn wood_face(id: u32,mm: vec2f,sc: WoodPitches,fp: f32) -> WoodFace {
    switch id {
        case 0u: { return old_growth_cedar_bark_face(mm,sc,fp); }
        case 1u: { return knotted_burl_heartwood_face(mm,sc,fp); }
        case 2u: { return burnished_ash_staff_face(mm,sc,fp); }
        case 4u: { return old_growth_cedar_bark_clean(mm,sc,fp); }
        default: { return weathered_split_timber_face(mm,sc,fp); }
    }
}

// Probe only the coordinate fields; none depends on filtered pigment.
// Raster can use the original screen footprint exactly. Compute and ray
// adapters difference these same coordinates along physical chart axes.
fn wood_charts(id: u32,mm: vec2f,fp: f32) -> array<vec2f,7> {
    let f=wood_face(id,mm,WoodPitches(),fp);
    let q=f.fabric_chart;
    return array(q/vec2f(1.68,13.)+2.6,q/vec2f(.67,3.8)-5.4,q/vec2f(.27,1.7)+4.1,
        f.detail_charts[0],f.detail_charts[1],f.detail_charts[2],f.detail_charts[3]);
}

// Physical observation shared by the wood study and multi-material pages.
// Keep this independent of the study's bank layout and native callbacks.
struct WoodObs {
    color: vec3f, slope: vec2f, height_m: f32, r4: f32, phase: vec2f,
}

fn wood_observe(uv_m: vec2f, fp_m: f32, finish: u32) -> WoodObs {
    let mm = uv_m*1000.;
    let pitch = max(fp_m*1000.,.001);
    let step = max(.065,.18*pitch);
    // The three physical probes give the same seven transformed filter
    // pitches used by the legacy screen adapter, including ribbon bends,
    // knot-compressed annual rings and the rotated chip bands.
    let charts = wood_charts(finish,mm,fp_m);
    let x_charts = wood_charts(finish,mm+vec2f(step,0),fp_m);
    let y_charts = wood_charts(finish,mm+vec2f(0,step),fp_m);
    var bands: WoodPitches;
    for (var i=0u; i<7u; i++) {
        bands[i] = max(length(x_charts[i]-charts[i]),length(y_charts[i]-charts[i]))*pitch/step;
    }
    let f = wood_face(finish,mm,bands,fp_m);
    let x = wood_face(finish,mm+vec2f(step,0),bands,fp_m);
    let y = wood_face(finish,mm+vec2f(0,step),bands,fp_m);
    let jet = mc_microrelief_differentials(f.fibre,f.micro_mm,pitch/step,
        x.fibre-f.fibre,y.fibre-f.fibre,vec3f(step,0,0),vec3f(0,step,0),vec2f(0));
    let slope = (vec2f(x.height,y.height)-f.height+jet.yz)/step;
    return WoodObs(max(vec3f(.003),f.color),slope,.001*(f.height+jet.x),
        pow(f.rough,4.)+jet.w,vec2f(0));
}

fn wood_raster_face(id: u32,mm: vec2f,scale: f32,fp: f32) -> WoodFace {
    let charts=wood_charts(id,mm,fp);
    var pitches: WoodPitches;
    for (var i=0u;i<7u;i++) { pitches[i]=mc_pitch(charts[i])*scale; }
    return wood_face(id,mm,pitches,fp);
}

fn wood_finish(id: u32,p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let mm=wood_mm(p);
    let sc=fp/max(1e-9,max(length(dpdx(p)),length(dpdy(p))));
    let f=wood_raster_face(id,mm,sc,fp);
    // A screen quad can straddle both lips of a check at distance. Sample
    // the physical relief gradient inside the footprint; the residual jet
    // accounts for the slopes too fine to retain in the normal.
    let e=max(.065,180.*fp);
    let hx=wood_raster_face(id,mm+vec2f(e,0),sc,fp).height;
    let hy=wood_raster_face(id,mm+vec2f(0,e),sc,fp).height;
    let slope=(vec2f(hx,hy)-f.height)/e;
    let dh=vec2f(dot(slope,dpdx(mm)),dot(slope,dpdy(mm)));
    let point=1000.*p;
    let residual=mc_microrelief(f.fibre,point,f.micro_mm,sc);
    let normal=mc_reconstruct_normal(point,n,dh,residual.yz);
    var s=micro_surface_default(max(f.color,vec3f(.003)),normal);
    s.height_m=.001*(f.height+residual.x);
    s.roughness=mc_fold_roughness(f.rough,residual.w);
    if id==2u {
        let axial=normalize(vec3f(-.055,1,0));
        s.tangent=normalize(axial-normal*dot(axial,normal)+vec3f(1e-6,0,0));
        s.anisotropy=.57; s.coat=.055+.12*f.oil; s.coat_rough=.32-.036*f.oil;
    }
    return s;
}

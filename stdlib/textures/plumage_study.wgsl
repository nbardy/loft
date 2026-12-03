// Millimetre chart. The leading edge, rachis, barbs and damage all travel
// with the same follicle. The chart bends whole feather tracts together.
fn plum_noise(q: vec2f) -> f32 { return 2.*noised2(q).x-1.; }

// Curved feather tracts and the tarsal tendon turn the surface through light.
fn plum_tract(q: vec2f) -> f32 {
    let turn = plum_noise(q/vec2f(88,121)+6.5);
    let bend = plum_noise(q/vec2f(70,92)-2.8);
    return .62*cos(.067*q.x+.019*q.y+2.9*turn)
        +.38*cos(.040*q.x-.035*q.y+2.2*bend+1.7);
}

struct Vane {
    x: f32, tail: f32, edge: f32, barb: f32, split: f32, seed: f32
}

fn plum_vane(q: vec2f, stride: vec2f, drop: f32, asym: f32, fp: f32) -> Vane {
    let row = floor(q.y/stride.y);
    var exposed: Vane;
    // Paint from the distal bed back towards the shoulder. Each upstream
    // tip can cover the next follicle, including any slit in its vane.
    for (var j=3; j>=-1; j--) {
        let r = row+f32(j);
        let stagger = .5*f32(i32(r)&1) + .28*lattice(vec3i(i32(r),7,28));
        let lane = q.x/stride.x+stagger;
        let id = vec3i(i32(floor(lane+.5)),i32(r),79);
        let seed = lattice(id);
        let tail = (r+.25+.37*(seed-.5))*stride.y-q.y;
        let bend = clamp(tail/stride.y,-.7,2.5);
        let x = (fract(lane+.5)-.5+.10*(seed-.5)+(.055+.12*(lattice(id+9)-.5))*bend)*stride.x;
        let ax = sqrt(x*x+.15);
        let u = ax/(stride.x*select(.57-asym,.57+asym,x>0.));
        // A barb runs outwards and tipwards. Its signed shaft intercept
        // stays fixed along that path, so a missing group opens at its edge.
        let barb = tail+(.63+.27*seed)*ax+.011*ax*ax;
        let group = barb/(11.+7.*seed)+4.3*seed;
        let nick = abs(fract(group+.5)-.5);
        let torn = smoothstep(.48,.84,lattice(vec3i(id.xy,i32(floor(group+.5))+21)));
        let split = torn*(1.-smoothstep(.008,.046,nick))*smoothstep(.24,.73,u);
        let tip = drop*(.22*u+u*u*(.40+.38*u*u));
        let barb_end = plum_noise(vec2f(x/4.2,barb/1.27)+seed*9.);
        let frayed = smoothstep(-.15,.62,plum_noise(vec2f(x/13.,barb/18.)+seed*11.));
        let edge = tail-tip-9.*split+(.10+.67*frayed)*barb_end*bandlimit_weight(1.,fp/1.27);
        if edge>=0. || j==3 {
            exposed=Vane(x,tail,edge,barb,split,seed);
        }
    }
    return exposed;
}

struct FeatherFinish {
    stride: vec2f, drop: f32, asym: f32, direction: vec2f,
    dark: vec3f, light: vec3f, shaft: vec3f, shaft_radius: f32,
    rough: f32, aniso: f32, oil: f32, fabric_contrast: f32, barb_floor: f32
}
// One uniform-phase atom per bin. Radial integration of the bounded
// Gaussian gives 0.40617 for the envelope gradient and 0.09545 for the
// carrier. Both coefficients include the mean over the two slope axes.
fn plum_packet_variance(amp: f32, jx: f32, jy2: f32, rejected: f32) -> f32 {
    return amp*amp*rejected*(.40617*(jx*jx+jy2)+.09545*8.79646*8.79646*jy2);
}

fn plum_feather(p: vec3f, n: vec3f, fp_m: f32, f: FeatherFinish) -> MicroSurface {
    let point = p*1000.;
    let fp = fp_m*1000.;
    let axis = f.direction;
    let across = vec2f(axis.y,-axis.x);
    let raw = vec2f(dot(point.xy,across),dot(point.xy,axis));
    let flow = plum_noise(raw/vec2f(102,139)+3.4);
    let turn = plum_noise(raw/vec2f(83,96)-1.3);
    let q = raw+vec2f(30.*flow+13.*sin(raw.y*.018+.9*turn)+.055*raw.y,17.*turn+.17*raw.x)+vec2f(5,8);
    let v = plum_vane(q,f.stride,f.drop,f.asym,fp);
    let lateral = abs(v.x)/f.stride.x;
    let end = saturate(v.tail/(f.stride.y+f.drop));
    let feather_axis = sign(v.x)*(.63+.27*v.seed+.022*abs(v.x));
    // Lift the constant-barb-intercept direction onto the actual 3D surface.
    let across_barbs = vec2f(feather_axis,-1.);
    let t = dpdy(point)*dot(dpdx(q),across_barbs)-dpdx(point)*dot(dpdy(q),across_barbs);
    let along = select(vec3f(across+feather_axis*axis,0),t/max(1e-12,length(t)),dot(t,t)>1e-15);
    let broad = plum_noise(vec2f(v.x/22.,v.barb/3.6)+30.*v.seed);
    // Preened sections zip shut. The exposed packets terminate within the
    // vane, including in areas where the underlying barb direction is constant.
    let exposure = mix(f.barb_floor,1.,smoothstep(-.20,.43,plum_noise(q/vec2f(4.7,8.2)+v.seed*41.)));
    let root = v.barb+.52*broad;
    // The exposed ends of barb clusters lift off the zipped vane at different
    // lateral positions. Each short highlight has two ends within one vane.
    let fork = floor(root/1.7+.5);
    let key = vec3i(i32(fork),i32(v.seed*8192.),39);
    let pin = lattice(key);
    let distance = abs(v.x)-f.stride.x*(.05+.41*lattice(key+5));
    let length_mm = 1.9+4.7*lattice(key+9);
    let t_fibre = distance/length_mm;
    let envelope = saturate(1.-t_fibre*t_fibre);
    let path = root-1.7*fork-.78*(pin-.5)-.21*tanh(t_fibre)*sin(pin*17.);
    let lifted = envelope*envelope*exp(-path*path/.063)*bandlimit_weight(1.,fp/.85);
    let woven = plum_noise(vec2f(v.x/4.2,root/1.45)+16.*v.seed)*bandlimit_weight(1.,fp/1.45);
    let bundle = woven*(.34+.66*smoothstep(-.36,.42,broad));
    let chart = vec2f(v.x/(2.9+2.6*v.seed),(root+.24*bundle)/(.58+.21*v.seed));
    let scale = fp/max(.0001,mc_pitch(point.xy));
    let packet = mc_packet(chart,scale);
    let inside = smoothstep(0.,1.4,v.edge);
    let shaft_w = f.shaft_radius*(.16+.84*smoothstep(1.,f.stride.y*1.12,v.tail));
    let shaft_h = (1.-smoothstep(.28*shaft_w,shaft_w,abs(v.x)))*inside;
    let shaft = (1.-smoothstep(.28*shaft_w,shaft_w+.36*fp,abs(v.x)))*inside
        *(1.28*shaft_w/(1.28*shaft_w+.36*fp));
    let margin = 1.-smoothstep(0.,2.8,v.edge);
    let roll = exp(-4.3*lateral*lateral);
    let tract = plum_tract(raw)*(.77+.23*smoothstep(-.34,.38,flow));
    let deposit = saturate(.17+.46*roll+.22*v.seed+.10*flow-.20*end+.035*broad*exposure+.47*tract);
    var col = mix(f.dark,f.light,deposit);
    // The exposed vane is pale on the outer wing and falls into indigo
    // where it turns under the adjacent tract.
    let blade = tanh(v.x/(.15*f.stride.x));
    col *= (.96+.28*tract+.13*blade)*(1.+exposure*(.025*broad+.067*bundle+.087*packet.x)+.25*lifted-.30*v.split);
    col = mix(col,f.shaft,shaft*(.38+.13*end));
    // Broad pigment survives a pullback. Dilute shaft pigment and separated
    // barb ends towards the local tract value, while keeping their relief.
    let tract_color = mix(f.dark,f.light,saturate(.50+.39*tract+.09*flow))*(.97+.22*tract);
    col = mix(tract_color,col,f.fabric_contrast);
    let relief = mix(.23,.61,inside)+1.45*roll+.48*v.seed+1.4*flow+6.8*tract
        -.012*v.tail+shaft_w*.48*shaft_h-.44*v.split+exposure*(.054*broad+.021*bundle)+.038*lifted;
    let micro = .007*exposure*packet.x;
    let h = relief+micro;
    var s = micro_surface_default(col,n);
    s.height_m = .001*h;
    // The carrier's rejected normal width is independent of the shaft bevel.
    let jac_y2 = (1.+feather_axis*feather_axis)/((.58+.21*v.seed)*(.58+.21*v.seed));
    let variance = plum_packet_variance(.007*exposure,1./(2.9+2.6*v.seed),jac_y2,packet.y);
    s.roughness = mc_fold_roughness(f.rough+.045*margin+.028*exposure*broad-.034*shaft,variance);
    s.tangent = along; s.anisotropy = -f.aniso;
    s.coat = f.oil*(.65+.35*inside); s.coat_rough = .32; s.ior = 1.56;
    s.thickness_mm = mix(.30,.56,inside)+.85*shaft;
    s.sss_weight = .22;
    s.sss_color = vec3f(.65,.72,.79);
    s.sss_radius_mm = .64;
    return s;
}

fn plum_contour_geometry(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    return plum_feather(p,n,fp,FeatherFinish(vec2f(42,32),49.,.035,vec2f(.529,-.849),
        vec3f(.055,.081,.113),vec3f(.28,.345,.40),vec3f(.64,.64,.56),.91,.44,.66,.21,.60,.07));
}
fn plum_down_geometry(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    let point = p*1000.;
    let axis = vec2f(.28,-.96);
    let across = vec2f(axis.y,-axis.x);
    let raw = vec2f(dot(point.xy,across),dot(point.xy,axis));
    let tract = plum_tract(raw);
    let q = raw+vec2f(21.*plum_noise(raw/83.)+9.*sin(raw.y*.039),
        11.*plum_noise(raw/104.-3.));
    let row = floor(q.y/54.);
    var mantle = 0.; var strands = 0.; var fringe = 0.; var tangent = 0.; var wisps = 0.;
    let fp_mm = fp*1000.;
    for(var j=-2; j<=0; j++) {
        let r = row+f32(j);
        let shift = 1.7*lattice(vec3i(i32(r),67,3));
        let lane = q.x/19.+shift;
        for(var i=-1; i<=1; i++) {
            let id = vec3i(i32(floor(lane+.5))+i,i32(r),36);
            let seed = lattice(id);
            let t = (q.y-54.*r-5.*seed)/(92.+30.*seed);
            let bend = (.32+.68*lattice(id+1))*(2.*seed-1.);
            let lean = bend*(11.*t+14.*t*t);
            let x = (lane-f32(id.x))*19.-lean;
            let width = 2.+(11.+4.*seed)*(1.-smoothstep(.14,1.,t));
            let u = x/width;
            let arc = x+1.75*sin(t*9.+seed*13.)+(.38+2.5*t)*u*u;
            let group = plum_noise(vec2f(arc*.65+seed*19.,t*1.85));
            let tuft = plum_noise(vec2f(arc*1.43+1.8*group+seed*11.,t*3.1));
            // Neighbouring barb clusters part at different lengths. The same
            // surviving fraction exposes the pale, transmitting fringe.
            let tip = 1.-smoothstep(.80+.14*group,1.03+.12*group,t);
            let clump = exp(-1.35*u*u)*smoothstep(0.,.20,t)*tip;
            let ends = smoothstep(.24,.78,t)*smoothstep(.24,1.07,abs(u));
            let air = 1.-ends*(.56-.31*group-.20*tuft);
            let cov = clump*air;
            let spacing = 1.32+.63*t;
            let ray = arc/spacing+.42*group+.20*sin(t*14.+2.6*tuft);
            let pin = lattice(vec3i(id.xy,107+i32(floor(ray+.5))));
            let off = (fract(ray+.5)-.5-.4*(pin-.5))*spacing;
            let hair = exp(-off*off/.067)*smoothstep(.14,.46,t)
                *(1.-smoothstep(.54+.41*pin,.69+.38*pin,t));
            wisps += (clump+.44*ends*exp(-.8*u*u)*tip)*hair*bandlimit_weight(1.,fp_mm/spacing);
            mantle += .76*cov;
            strands += (.64*group+.36*tuft)*cov;
            fringe += ends*cov;
            tangent += cov*bend*(11.+28.*t)/(92.+30.*seed);
        }
    }
    let nap = saturate(mantle);
    let grain_uv = vec2f(q.y/10.,q.x/.85+.46*sin(q.y*.065));
    let packet = mc_packet(grain_uv,fp_mm/max(.0001,mc_pitch(point.xy)));
    let h = 5.9*tract+1.6*mantle+.13*strands+.006*packet.x+.078*wisps;
    let light = saturate(.31+.34*nap+.37*tract+.12*strands);
    let ash = vec3f(.245,.266,.29); let ivory = vec3f(.81,.81,.765);
    let tuft_color = mix(ash,ivory,light)+.016*packet.x+.16*wisps;
    let col = mix(mix(ash,ivory,.52+.32*tract),tuft_color,.70);
    var s = micro_surface_default(col,n);
    s.height_m = h*.001; s.roughness = mc_fold_roughness(.54-.045*nap,plum_packet_variance(.006,.1,1./(.85*.85),packet.y));
    s.tangent = vec3f(normalize(axis+across*tangent),0); s.anisotropy = -.65;
    s.ior = 1.51; s.sss_weight = .11+.42*saturate(1.8*fringe);
    s.sss_color = vec3f(.89,.85,.77); s.sss_radius_mm = 2.8;
    return s;
}
fn plum_primary_geometry(p: vec3f,n: vec3f,fp: f32) -> MicroSurface {
    return plum_feather(p,n,fp,FeatherFinish(vec2f(56,99),124.,.13,vec2f(.806,-.592),
        vec3f(.019,.022,.039),vec3f(.112,.132,.172),vec3f(.45,.405,.33),1.52,.42,.80,.075,.81,.49));
}

// A row has one low bowed distal edge. Its neighbours meet that same
// curve even when the toe widths of successive courses differ.
fn plum_scute_toe(x: f32,row: f32,warp: f32) -> vec2f {
    let seed = lattice(vec3i(i32(row),93,5));
    let u = 2.*fract(x/(27.+11.*seed)+.50*f32(i32(row)&1)+.51*seed+.13*warp)-1.;
    return vec2f(u,1.+2.9*(1.-u*u)+.77*seed);
}

fn plum_keratin_geometry(p: vec3f,n: vec3f,fp_m: f32) -> MicroSurface {
    let mm = p.xy*1000.; let fp = 1000.*fp_m;
    let axis = vec2f(.883,.469); let across = vec2f(-axis.y,axis.x);
    let uv = vec2f(dot(mm,axis),dot(mm,across));
    let warp = plum_noise(uv/85.+4.2);
    let seam = mm.x-.22*mm.y+4.+6.*warp+2.1*sin(mm.y*.085);
    let horn = smoothstep(-.48-.35*fp,.48+.35*fp,seam);
    let wave = uv.y+16.8*warp+5.3*sin(uv.x*.021);
    let ridge = .51*cos(wave*.082)+.49*plum_tract(uv.yx);
    let grain = plum_noise(vec2f(uv.x/22.,wave/1.3)+4.8);
    let scale = fp/max(.0001,mc_pitch(mm));
    let fibre = mc_packet(vec2f(uv.x/12.,wave/.84),scale);
    let beak = mix(vec3f(.068,.025,.006),vec3f(.325,.163,.039),.46+.48*ridge+.10*grain)
        *(1.+.052*fibre.x);
    let ridge_h = 5.2*ridge+.13*grain+.008*fibre.x;
    let leg = vec2f(mm.x+.24*mm.y,mm.y-.24*mm.x);
    let roll = plum_tract(leg);
    let bed = leg.y+7.4*roll+3.8*plum_noise(leg/27.);
    var course = floor(bed/12.);
    var toe = plum_scute_toe(leg.x,course,warp);
    if bed<12.*course+toe.y {
        course -= 1.;
        toe = plum_scute_toe(leg.x,course,warp);
    }
    let next = plum_scute_toe(leg.x,course+1.,warp);
    let v = (bed-12.*course-toe.y)/(12.+next.y-toe.y);
    let cheek = .08+.67*smoothstep(.34,1.,v);
    let joint = min((1.-abs(toe.x))*14.+cheek,min(14.*v,10.*(1.-v)));
    let plate = smoothstep(.05,1.4,joint);
    let dust = plum_noise(leg/vec2f(2.4,1.65)+.25*warp)*bandlimit_weight(1.,fp/1.65);
    let face = plum_noise(leg/vec2f(13.,5.)+warp);
    let scute = mix(vec3f(.146,.133,.096),vec3f(.244,.237,.170)
        +.116*roll+.019*dust+.019*face,plate);
    let scales_h = 5.9*roll+plate*(.29+.38*v)+.039*dust+.13*face;
    let weld = exp(-abs(seam)/1.25);
    let h = mix(scales_h,ridge_h,horn)-.86*weld;
    let pigment = mix(scute,beak,horn)*(1.-.13*weld);
    let y = op_luma(pigment);
    let local_y = .195+.074*mix(roll,ridge,smoothstep(-10.,10.,seam));
    var s = micro_surface_default(pigment*(mix(local_y,y,.81)/max(y,.001)),n);
    let wet = .25+.75*smoothstep(1.,44.,seam);
    s.height_m = .001*h;
    s.roughness = mc_fold_roughness(mix(.70-.08*plate,.48-.13*wet,horn),horn*plum_packet_variance(.008,1./12.,1./(.84*.84),fibre.y));
    s.tangent = vec3f(axis,0); s.anisotropy = -.45*horn;
    s.coat = horn*(.07+.27*wet); s.coat_rough = .25; s.ior = 1.53;
    s.sss_weight = horn*(.055+.18*wet); s.sss_color = vec3f(.79,.32,.078);
    s.sss_radius_mm = 2.2+2.7*wet;
    return s;
}

fn plum_geometry(p: vec3f,n: vec3f,id: u32,fp: f32) -> MicroSurface {
    switch id {
        case 0u: { return plum_contour_geometry(p,n,fp); }
        case 1u: { return plum_down_geometry(p,n,fp); }
        case 2u: { return plum_primary_geometry(p,n,fp); }
        default: { return plum_keratin_geometry(p,n,fp); }
    }
}

fn plum_surface(p: vec3f,n: vec3f,id: u32,fp: f32) -> MicroSurface {
    var s = plum_geometry(p,n,id,fp);
    // A fourfold change of framebuffer pitch must not widen the rachis
    // bevel or measure a secant across several different vane surfaces.
    let d = .00012;
    var g = vec2f(0.);
    for(var i=0u;i<2u;i++) {
        let tap = select(vec3f(d,0,0),vec3f(0,d,0),i==1u);
        g[i] = (plum_geometry(p+tap,n,id,fp).height_m-s.height_m)/d;
    }
    let slope = vec3f(g,0);
    s.normal = normalize(n-(slope-n*dot(n,slope)));
    s.coat_normal=s.normal;
    s.bent_normal=s.normal;
    return s;
}

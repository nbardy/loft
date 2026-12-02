// The groom is combed towards increasing chart Y (down the pelt). A slow
// lateral offset bends every scale together, including the reflected ribbon.
struct FurGroom {
    q: vec2f, pile: f32, spacing: vec2f,
}
fn fur_groom(mm: vec2f, kind: u32) -> FurGroom {
    let sweep = array(.27,-.18,.13,-.58)[kind];
    let wave = array(16.,10.,7.,29.)[kind];
    let drift = noised2(mm/113.+vec2f(3.7,8.4));
    let parting = noised2(mm/vec2f(103.,78.)+vec2f(17.5,-6.1));
    let angle = mm.y/54.+3.3*parting.x+.32*sin(mm.x/103.);
    let q = vec2f(mm.x+sweep*mm.y+wave*sin(angle)+64.*(drift.x-.5),mm.y);
    let warp = noised2(q/vec2f(47.,82.)+5.3).x;
    let bed = noised2(q/vec2f(27.,66.)+vec2f(1.15*warp,0.)).x;
    let rise = noised2(q/vec2f(48.,113.)+3.2).x;
    let pile = .38*bed+.22*rise+.40*(.5+.5*cos(q.x/15.7+3.4*warp+1.1*sin(q.y/68.)));
    let spacing = array(vec2f(24,60),vec2f(17,26),vec2f(21,57),vec2f(25,68))[kind];
    return FurGroom(q,pile,spacing);
}

struct FurLock {
    body: f32, end: f32, fibre: f32, ridge: f32,
}
fn fur_locks(g: FurGroom) -> FurLock {
    let q = g.q/g.spacing+vec2f(.37,.81);
    let base = vec2i(floor(q));
    var body = 0.;
    var ends = 0.;
    var fibres = 0.;
    var ridges = 0.;
    for (var j=-1;j<=1;j++) {
        for (var i=-2;i<=2;i++) {
            let off = vec2i(i,j);
            let id = vec3i(base+off,37);
            let seed = lattice(id);
            let d = fract(q)-vec2f(off)-vec2f(.20+.60*seed,.15+.70*lattice(id+7));
            let length_mm = (.50+1.46*lattice(id+13))*g.spacing.y;
            let t = .5+d.y*g.spacing.y/length_mm;
            if t<=0. || t>=1. { continue; }
            let bow = (seed-.5)*.92;
            let axial = t*(1.-t);
            let x = d.x-4.*bow*axial-.32*(lattice(id+9)-.5)*(2.*t-1.);
            let width = (.49+.32*lattice(id+16))*(.25+.95*(1.-smoothstep(.27,1.,t)));
            let across = x/width;
            let shoulder = max(0.,1.-across*across);
            // As a lock narrows the two sides fan apart. The groove opens
            // only near its own tip, so no cut continues into the next lock.
            let seam = across-.60*(seed-.5)-.31*sin(4.*t+6.*seed);
            let cleft = exp(-24.*seam*seam)*smoothstep(.26,.78,t);
            let cover = (1.-.61*cleft)*shoulder*shoulder*smoothstep(0.,.32,t)*(1.-smoothstep(.72,1.,t));
            body += cover;
            ends += cover*smoothstep(.42,.81,t);
            fibres += cover*across;
            let phase = (7.+5.*seed)*across+4.*seed+1.3*sin(5.*t+seed);
            ridges += cover*(.58*cos(phase)+.42*cos(1.63*phase+4.2*t));
        }
    }
    return FurLock(1.-exp(-1.65*body),ends/(.16+body),fibres/(.16+body),ridges/(.45+body));
}

// Along one bundle, two finite tips diverge over the last third of their
// Gaussian wave packet. Both ends reach zero inside the support ellipse.
fn fur_guards(q: vec2f,fp_mm: f32) -> vec3f {
    let bins = q/vec2f(2.8,16.);
    let cell = vec2i(floor(bins));
    var sum = 0.;
    var variance = 0.;
    var glints = 0.;
    for (var j=-1;j<=1;j++) {
        for (var i=-1;i<=1;i++) {
            let off = vec2i(i,j);
            let id = vec3i(cell+off,123);
            let d = fract(bins)-vec2f(off)-vec2f(lattice(id),lattice(id+5));
            let support = dot(d,d);
            if support>=1. { continue; }
            let envelope = (1.-smoothstep(.50,1.,support))*exp(-3.8*support);
            let lean = 2.3*(lattice(id+1)-.5);
            let bend = 2.6*(lattice(id+3)-.5);
            let dx = d.x+lean*d.y+bend*d.y*d.y;
            let phase = 6.283185*(3.7*dx+lattice(id+2));
            let split = smoothstep(-.04,.72,d.y);
            let signal = .64*cos(phase)+.36*cos(phase+3.8*split);
            // One pale guard rides across its bundle. A smaller second end
            // separates distally, and the envelope extinguishes both.
            let w = .042+.042*lattice(id+11);
            let tip = .21*split;
            let shaft = exp(-dx*dx/(w*w));
            let fork = exp(-(dx-tip)*(dx-tip)/(w*w*.64));
            glints += envelope*smoothstep(.12,.72,lattice(id+8))*(shaft+.55*split*fork);
            sum += envelope*signal;
            variance += envelope*envelope*(.5392+.4608*cos(3.8*split));
        }
    }
    let k = 6.283185*3.7/2.8;
    let keep = bandlimit_weight(1.,fp_mm*(3.7/2.8));
    // Uniform phase: E[sin²]=1/2; the per-axis mean takes half the trace.
    return vec3f(keep*sum,.25*k*k*(1.-keep*keep)*variance,glints*bandlimit_weight(1.,fp_mm/.52));
}

struct FurForm { groom: FurGroom, lock: FurLock, height: f32, hair_x: f32 }
fn fur_form(mm: vec2f,kind: u32) -> FurForm {
    let g = fur_groom(mm,kind);
    let lock = fur_locks(g);
    let h = 6.*(g.pile-.5)+array(2.75,1.25,1.44,2.20)[kind]*(lock.body-.4)+.18*lock.ridge;
    let crimp = select(.51,.92,kind==1u);
    let x = g.q.x-4.1*lock.fibre+crimp*sin(g.q.y/select(12.3,4.4,kind==1u)+g.q.x/5.9)
        +2.4*(noised2(g.q/vec2f(19.,28.)).x-.5);
    return FurForm(g,lock,h,x);
}
fn fur_surface(p: vec3f,ng: vec3f,fp: f32,kind: u32) -> MicroSurface {
    let mm = vec2f(p.x+.23*p.z,-p.y+.11*p.z)*1000.;
    let f = fur_form(mm,kind);
    // A fixed 0.12 mm chord measures the physical slope in the undeformed
    // chart even when one coarse screen quad spans several locks or a rim.
    let fx = fur_form(mm+vec2f(.12,0.),kind);
    let fy = fur_form(mm+vec2f(0.,.12),kind);
    let d = vec2f(fx.hair_x-f.hair_x,fy.hair_x-f.hair_x)/.12;
    let grad = vec3f(d.x,-d.y,.23*d.x+.11*d.y);
    let dir = cross(grad,ng);
    let backup = cross(select(vec3f(1,0,0),vec3f(0,0,1),abs(ng.x)>.9),ng);
    let tangent = normalize(select(backup,dir,dot(dir,dir)>1e-9));
    let g = f.groom; let lock = f.lock; let hair_x = f.hair_x;
    let pitch = 1000.*fp*max(1.,length(grad-ng*dot(ng,grad)));
    let wool = kind==1u;
    let loose = noised2(g.q/vec2f(9.2,16.)+5.3).x;
    let curl_angle = g.q.y/2.8+3.7*loose+g.q.x/5.;
    let hair = vec2f(hair_x+select(.0,1.6*cos(curl_angle),wool),g.q.y);
    let shaft_length = select(15.,4.6,wool);
    let down_length = select(7.2,2.1,wool);
    let root = noised2(hair/vec2f(2.1,shaft_length)+13.).x-.5;
    let card = noised2(hair/vec2f(.64,down_length)+3.7).x-.5;
    let root_keep = bandlimit_weight(1.,pitch/2.1);
    let card_keep = bandlimit_weight(1.,pitch/.64);
    let fabric = root*root_keep+.62*card*card_keep;
    let guard_chart = vec2f(g.q.x+.28*g.q.y+1.8*sin(g.q.y/11.+5.*loose),hair.y);
    let wool_chart = vec2f(hair.x-.37*g.q.y+1.3*sin(g.q.y/2.5+4.7*loose),4.4*g.q.y);
    let guards = fur_guards(select(guard_chart,wool_chart,wool),pitch);
    let stray = guards.z*(.41+1.18*loose);
    let nap_chart = vec2f(hair.x/.41+.76*cos(hair.y/3.3+2.2*loose),hair.y/select(4.8,1.3,wool));
    let nap = noised2(nap_chart+8.3).x;
    let fleece = (nap-.5)*bandlimit_weight(1.,pitch/.41);
    let guard_mm = select(.010,.004,wool)*(.35+.65*lock.body);
    let mass = mix(g.pile,lock.body,select(.23,.15,kind==2u));
    let h = f.height+.033*fabric;
    let dh = vec2f(fx.height-f.height,fy.height-f.height)/.12;
    let slope = vec3f(dh.x,-dh.y,.23*dh.x+.11*dh.y);
    let small = .033*fabric+guard_mm*guards.x;
    let n = mc_reconstruct_normal(p*1000.,ng,vec2f(dpdx(small),dpdy(small)),vec2f(0));
    let crown = normalize(n-(slope-ng*dot(slope,ng)));
    let part = smoothstep(.23,.76,mass);
    let exposed = smoothstep(.16,.75,lock.end);
    // A group of similarly tilted fibres shares a coherent reflection for
    // several millimetres. Screen pitch must not recentre that population.
    let silk = smoothstep(.22,.78,noised2(hair/vec2f(6.8,32.)+2.9).x);
    let roots = array(vec3f(.031,.022,.019),
        vec3f(.039,.034,.035),
        vec3f(.016,.015,.016),
        vec3f(.096,.077,.057))[kind];
    let tips = array(vec3f(.206,.143,.102),
        vec3f(.196,.163,.137),
        vec3f(.162,.114,.079),
        vec3f(.51,.399,.261))[kind];
    let shaft_color = mix(roots,tips,part);
    var color: vec3f; var rough: f32; var aniso: f32;
    var coat = 0.; var coat_rough = .22; var scatter = 0.; var radius = 1.;
    var tint = vec3f(.67,.39,.22);
    switch kind {
        case 0u: {
            color = shaft_color;
            color *= 1.+.65*fabric+.46*fleece+.085*exposed+.24*lock.ridge;
            color += vec3f(.219,.196,.173)*stray;
            rough = .46+.08*silk; aniso = -.78;
        }
        case 1u: {
            color = shaft_color;
            color *= 1.+.38*fabric+.49*fleece+.13*guards.x+.12*lock.ridge;
            color += vec3f(.139,.121,.110)*stray;
            rough = .76; aniso = -.31; scatter = .061+.054*lock.body; radius = 2.3;
            tint = vec3f(.56,.34,.22);
        }
        case 2u: {
            let silt = noised2(g.q/vec2f(4.1,6.7)+1.2).x;
            // The dried lip follows the deposited tip. Fine silt breaks its
            // boundary and interrupts the reflection only on the covered side.
            let grit = (noised2(g.q/1.27+4.2).x-.5)*bandlimit_weight(1.,pitch/1.27);
            let boundary = lock.end+.22*(silt-.5)+.15*grit+.05*fabric;
            let mud = smoothstep(.15,.49,boundary);
            let lip = mud*(1.-smoothstep(.49,.63,boundary));
            let shaft = shaft_color*(1.+.42*fabric+.16*lock.ridge);
            let silt_color = mix(vec3f(.045,.037,.030),vec3f(.15,.111,.076),silt);
            color = mix(shaft+.052*stray,silt_color*(1.+.62*grit)+.023*lip,mud);
            rough = mix(.205+.042*silk,.73+.14*silt,mud);
            aniso = mix(-.84,-.09,mud); coat = (.18+.31*part)*(1.-mud); coat_rough = .21;
        }
        default: {
            color = shaft_color;
            color = mix(color,vec3f(.64,.57,.46),.23*exposed);
            color *= 1.+.34*fabric+.24*fleece+.13*guards.x+.12*lock.ridge;
            color += vec3f(.17,.155,.13)*stray;
            rough = .43+.07*silk; aniso = -.84;
            scatter = .073+.26*exposed; tint = vec3f(.91,.72,.43); radius = 3.4;
        }
    }
    // The darker bed seen through loose guards shares the broad pile
    // colour. This limits pigment excursions while retaining fibre relief.
    color = mix(mix(roots,tips,g.pile),color,array(0.575, 0.650, 1.000, 0.650)[kind]);
    // Narrow cuticle reflections and a broader population tilted the other
    // way share the fibre tangent. Mixing occurs over adjacent sub-bundles.
    let shift = array(.080,.018,.034,.092)[kind]*(2.*silk-1.);
    var s = micro_surface_default(color,normalize(crown+shift*tangent));
    let cross_metric = dot(grad-ng*dot(ng,grad),grad-ng*dot(ng,grad));
    let axial = vec3f(0.,-1.,.11);
    let axial_metric = 1.0121-dot(ng,axial)*dot(ng,axial);
    let root_metric = cross_metric/(2.1*2.1)+axial_metric/(shaft_length*shaft_length);
    let card_metric = cross_metric/(.64*.64)+axial_metric/(down_length*down_length);
    let rejected = root_metric*(1.-root_keep*root_keep)+.62*.62*card_metric*(1.-card_keep*card_keep);
    // noised2 is unsigned, so the signed-noise variance coefficient takes
    // a factor of one quarter. Fold rejected slopes once for the whole pile.
    let variance = guard_mm*guard_mm*guards.y+(.25*1810./4851.)*.033*.033*rejected;
    s.tangent = tangent; s.anisotropy = aniso;
    s.roughness = mc_fold_roughness(rough,variance);
    s.height_m = .001*(h+guard_mm*guards.x); s.micro_ao = .73+.27*part;
    s.ior = select(1.52,1.34,kind==2u); s.coat = coat; s.coat_rough = coat_rough;
    s.sss_weight = scatter; s.sss_color = tint; s.sss_radius_mm = radius;
    return s;
}

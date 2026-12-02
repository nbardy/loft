// Millimetre chart pulled back through a shoulder whorl and two shears.
// A rotation of compact support joins the neighbouring charts at identity.
struct FurGroom { q: vec2f, pile: f32, weather: f32, spacing: vec2f }
fn fur_groom(mm: vec2f, kind: u32) -> FurGroom {
    let shoulder = NOISE_ROT*mm/329.;
    let drift = vec2f(noised2(shoulder+3.4).x,noised2(shoulder-5.7).x)-.5;
    // The four body sites have different parts and directions of fall.
    let part_origin = array(vec2f(.717031,.725124), vec2f(.754982,.612071), vec2f(.76,.61), vec2f(.76,.61))[kind];
    let coord = (mm+88.*drift)/1040.+part_origin;
    let id = vec3i(vec2i(floor(coord)),83);
    let delta = fract(coord)-(.42+.16*vec2f(lattice(id),lattice(id+4)));
    let radius = length(delta);
    let twist = (.19+1.32*lattice(id+9))*select(-1.,1.,lattice(id+3)>.5)
        *(1.-smoothstep(.015,.36+.055*lattice(id+11),radius));
    let cs = cos(twist); let sn = sin(twist);
    var q = mm+1040.*(mat2x2f(cs,sn,-sn,cs)*delta-delta);
    let weather = noised2(NOISE_ROT*mm/455.+vec2f(3.18,-5.47)).x;
    q.x += array(.16,-.09,.22,-.38)[kind]*q.y
        +200.*(noised2(vec2f(q.y/304.,2.74)).x-.5);
    q.y += 94.*(noised2(vec2f(1.81,q.x/191.)).x-.5);
    q.x += 50.*(noised2(q/vec2f(113.,93.)+vec2f(2.48,7.9)).x-.5);
    let lay = array(-.78,-.44,.66,-.64)[kind];
    q = mat2x2f(cos(lay),sin(lay),-sin(lay),cos(lay))*q;
    // Independent slanted charts keep the root bed continuous through gaps
    // between overlapping ends. Weather is shared by density and bleaching.
    let warp = noised2(NOISE_ROT*q/51.+3.2).x-.5;
    let bank_width = array(1.14,.84,1.04,.99)[kind];
    let grain = q/(vec2f(37.,75.)*bank_width)+vec2f(.84*warp,.46*warp);
    let bed = noised2(NOISE_ROT*grain+vec2f(1.54,8.3)).x;
    let bank = noised2(transpose(NOISE_ROT)*(q/vec2f(55.,104.))+vec2f(7.8,-3.2)).x;
    var pile = .60*bed+.40*bank;
    if kind==1u {
        // Short down bunches around the roots, including in places where
        // the longer guard coat parts. Its loft has little preferred axis.
        let felt = noised2(NOISE_ROT*mm/47.+.66*drift+vec2f(1.37,8.8)).x;
        pile = .62*pile+.38*felt;
    }
    let spacing = array(vec2f(29,60),vec2f(19,30),vec2f(28,59),vec2f(32,69))[kind];
    return FurGroom(q,pile,weather,spacing);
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
            let group = vec3i(base+off,37);
            // The search cells only bound support. A bank of felt can lose
            // its guard lock or carry two, with their own centres and tips.
            let count_seed = lattice(group+32);
            let count = i32(count_seed>.30-.20*g.weather)+i32(count_seed>.94-.15*g.weather);
            for (var child=0;child<count;child++) {
                let id = group+vec3i(0,0,19*child);
                let seed = lattice(id);
                let d = fract(q)-vec2f(off)-vec2f(seed,lattice(id+7));
                let length_mm = (.63+1.27*lattice(id+13))*g.spacing.y;
                let t = .5+d.y*g.spacing.y/length_mm;
                if t<=0. || t>=1. { continue; }
                let bow = (seed-.5)*.92;
                let axial = t*(1.-t);
                let x = d.x-4.*bow*axial-.32*(lattice(id+9)-.5)*(2.*t-1.);
                let width = (.38+.57*lattice(id+16))*(.83+.32*g.weather)*(.25+.95*(1.-smoothstep(.27,1.,t)));
                let across = x/width;
                let shoulder = max(0.,1.-across*across);
                // As a lock narrows the two sides fan apart. The groove opens
                // only near its own tip, so no cut continues into the next lock.
                let seam = across-.60*(seed-.5)-.31*sin(4.*t+6.*seed);
                let cleft = exp(-24.*seam*seam)*smoothstep(.26,.78,t);
                let wisps = noised2(vec2f(5.7*across+1.9*t,19.*seed)).x;
                let hem = .89-.13*across*across+.16*(wisps-.5);
                let cover = (1.-.43*cleft)*shoulder*shoulder*smoothstep(0.,.36,t)
                    *(1.-smoothstep(hem-.085,hem,t));
                body += cover;
                ends += cover*smoothstep(.42,.81,t);
                fibres += cover*across;
                let phase = (7.+5.*seed)*across+4.*seed+1.3*sin(5.*t+seed);
                ridges += cover*(.58*cos(phase)+.42*cos(1.63*phase+4.2*t));
            }
        }
    }
    return FurLock(1.-exp(-1.65*body),ends/(.16+body),fibres/(.16+body),ridges/(.45+body));
}

// Along one bundle, two finite tips diverge over the last third of their
// Gaussian wave packet. Both ends reach zero inside the support ellipse.
struct FurGuards { height: f32, gradient: vec2f, variance: f32, glints: f32 }
fn fur_guards(q: vec2f,metric: mat2x2f,pitch_mm: f32) -> FurGuards {
    let bins = q/vec2f(2.8,16.);
    let cell = vec2i(floor(bins));
    var sum = 0.;
    var gradient = vec2f(0.);
    let envelope_metric = metric[0].x/(2.8*2.8)+metric[1].y/(16.*16.);
    let envelope_keep = bandlimit_weight(sqrt(envelope_metric),pitch_mm);
    var variance = 0.;
    var glints = 0.;
    for (var j=-1;j<=1;j++) {
        for (var i=-1;i<=1;i++) {
            let off = vec2i(i,j);
            let id = vec3i(cell+off,123);
            let d = fract(bins)-vec2f(off)-vec2f(lattice(id),lattice(id+5));
            let support = dot(d,d);
            if support>=1. { continue; }
            let t = saturate(2.*support-1.);
            let edge = 1.-t*t*(3.-2.*t);
            let gaussian = exp(-3.8*support);
            let envelope = edge*gaussian;
            let d_envelope = 2.*d/vec2f(2.8,16.)*gaussian*(-12.*t*(1.-t)-3.8*edge);
            let lean = 2.3*(lattice(id+1)-.5);
            let bend = 2.6*(lattice(id+3)-.5);
            let dx = d.x+lean*d.y+bend*d.y*d.y;
            let cycles = 2.5+1.9*lattice(id+17);
            let axis = vec2f(1./2.8,(lean+2.*bend*d.y)/16.);
            let slope2 = dot(axis,metric*axis);
            // Convolve the carrier and isolated shafts with a Gaussian of the
            // same second moment as the mapped pixel. Preserve shaft area.
            let sigma2 = pitch_mm*pitch_mm*slope2/12.;
            let k = 6.283185*cycles;
            let keep = envelope_keep*exp(-.5*k*k*sigma2)*bandlimit_weight(cycles,sqrt(12.*sigma2));
            let phase = k*dx+6.283185*lattice(id+2);
            let split = smoothstep(-.04,.72,d.y);
            let signal = .64*cos(phase)+.36*cos(phase+3.8*split);
            // One pale guard rides across its bundle. A smaller second end
            // separates distally, and the envelope extinguishes both.
            let w = .042+.042*lattice(id+11);
            let tip = .21*split;
            let widths = sqrt(vec2f(w*w,.64*w*w)+2.*sigma2);
            let shaft = w/widths.x*exp(-dx*dx/(widths.x*widths.x));
            let fork = .8*w/widths.y*exp(-(dx-tip)*(dx-tip)/(widths.y*widths.y));
            glints += envelope*smoothstep(.12,.72,lattice(id+8))*(shaft+.55*split*fork);
            let u = saturate((d.y+.04)/.76);
            let d_split = vec2f(0.,6.*u*(1.-u)/(.76*16.));
            let d_phase = k*axis;
            let d_signal = -.64*sin(phase)*d_phase-.36*sin(phase+3.8*split)*(d_phase+3.8*d_split);
            sum += keep*envelope*signal;
            gradient += keep*(signal*d_envelope+envelope*d_signal);
            variance += .25*k*k*slope2*(1.-keep*keep)*envelope*envelope*(.5392+.4608*cos(3.8*split));
        }
    }
    // The spatial integral of a packet's two positive shafts is .052 per
    // cell. Once a footprint spans packets, only that coverage survives.
    return FurGuards(sum,gradient,variance,mix(.052,glints,envelope_keep));
}

struct FurClay { cover: f32, clod: f32, crack: f32 }
fn fur_clay(mm: vec2f, end: f32) -> FurClay {
    // Clay fractures after it sticks. Form its platelets on the surface,
    // so combing the wet shafts cannot stretch a fracture into a contour.
    let warp = vec2f(noised2(NOISE_ROT*mm/4.7+3.4).x,noised2(mm/3.9-6.8).x)-.5;
    let q = NOISE_ROT*(mm/vec2f(3.4,4.2))+.64*warp;
    let roll = gradnoise2(.72*q+9.1).x+.31*gradnoise2(NOISE_ROT*q*2.1).x;
    let clod = smoothstep(-.36,.41,roll);
    let cover = smoothstep(.29,.49,end+.18*roll);
    let base = vec2i(floor(q));
    var nearest = vec2f(9.);
    for (var j=-1;j<=1;j++) {
        for (var i=-1;i<=1;i++) {
            let off = vec2i(i,j);
            let id = vec3i(base+off,413);
            let d = fract(q)-vec2f(off)-(.12+.76*vec2f(lattice(id),lattice(id+3)));
            let r = dot(d,d);
            nearest = vec2f(min(r,nearest.x),min(nearest.y,max(r,nearest.x)));
        }
    }
    let gap = sqrt(nearest.y)-sqrt(nearest.x);
    let crack = (1.-smoothstep(.012,.092,gap))*smoothstep(.26,.70,clod);
    return FurClay(cover,clod,crack);
}
struct FurForm {
    groom: FurGroom, lock: FurLock, clay: FurClay, height: f32, hair: vec2f, guard: vec2f,
}
fn fur_form(mm: vec2f,kind: u32) -> FurForm {
    let g = fur_groom(mm,kind);
    let lock = fur_locks(g);
    var clay = FurClay(0.,0.,0.);
    if kind==2u { clay = fur_clay(mm,lock.end); }
    let h = select(24.,27.,kind==1u)*(g.pile-.5)+array(4.2,1.85,3.1,3.6)[kind]*(.65+.65*g.weather)*(lock.body-.4)
        +.30*lock.ridge+clay.cover*(.38+.55*clay.clod-.18*clay.crack);
    let loose = noised2(g.q/vec2f(9.2,16.)+5.3).x;
    let wool = kind==1u;
    let ruffle = noised2(NOISE_ROT*(g.q/vec2f(8.8,12.7))+2.56).x-.5;
    let x = g.q.x-5.1*lock.fibre+4.8*(noised2(g.q/vec2f(17.,23.)).x-.5)
        +select(.95,1.65,wool)*ruffle
        +select(0.,1.26*cos(g.q.y/1.31+5.0*loose+g.q.x/4.1),wool);
    let guard = vec2f(x+.19*g.q.y+3.15*(loose-.5),select(1.,3.4,wool)*g.q.y);
    return FurForm(g,lock,clay,h,vec2f(x,g.q.y),guard);
}
fn fur_surface(p: vec3f,ng: vec3f,fp: f32,kind: u32) -> MicroSurface {
    let mm = vec2f(p.x+.23*p.z,-p.y+.11*p.z)*1000.;
    let f = fur_form(mm,kind);
    // A fixed 0.12 mm chord measures the physical slope in the undeformed
    // chart even when one coarse screen quad spans several locks or a rim.
    let fx = fur_form(mm+vec2f(.12,0.),kind);
    let fy = fur_form(mm+vec2f(0.,.12),kind);
    let hair_j = mat2x2f(fx.hair-f.hair,fy.hair-f.hair)*(1./.12);
    let guard_j = mat2x2f(fx.guard-f.guard,fy.guard-f.guard)*(1./.12);
    let mx = vec3f(1,0,.23);
    let my = vec3f(0,-1,.11);
    let px = mx-ng*dot(mx,ng);
    let py = my-ng*dot(my,ng);
    let chart_metric = mat2x2f(dot(px,px),dot(px,py),dot(px,py),dot(py,py));
    let metric = hair_j*chart_metric*transpose(hair_j);
    let grad = hair_j[0].x*px+hair_j[1].x*py;
    let dir = cross(grad,ng);
    let backup = cross(select(vec3f(1,0,0),vec3f(0,0,1),abs(ng.x)>.9),ng);
    let tangent = normalize(select(backup,dir,dot(dir,dir)>1e-9));
    let g = f.groom; let lock = f.lock; let hair = f.hair;
    let fp_mm = 1000.*fp;
    let pitch = fp_mm*max(1.,sqrt(metric[0].x));
    let wool = kind==1u;
    let loose = noised2(g.q/vec2f(9.2,16.)+5.3).x;
    let shaft_length = select(15.,4.6,wool);
    let down_length = select(7.2,2.1,wool);
    let root = noised2(hair/vec2f(2.1,shaft_length)+13.);
    let card = noised2(hair/vec2f(.64,down_length)+3.7);
    let root_metric = metric[0].x/(2.1*2.1)+metric[1].y/(shaft_length*shaft_length);
    let card_metric = metric[0].x/(.64*.64)+metric[1].y/(down_length*down_length);
    let root_keep = bandlimit_weight(sqrt(root_metric),fp_mm);
    let card_keep = bandlimit_weight(sqrt(card_metric),fp_mm);
    let fabric = (root.x-.5)*root_keep+.62*(card.x-.5)*card_keep;
    let d_fabric = transpose(hair_j)*(root_keep*root.yz/vec2f(2.1,shaft_length)
        +.62*card_keep*card.yz/vec2f(.64,down_length));
    let guards = fur_guards(f.guard,guard_j*chart_metric*transpose(guard_j),fp_mm);
    let stray = guards.glints*(.41+1.18*loose);
    let nap_chart = vec2f(hair.x/.41+.76*cos(hair.y/3.3+2.2*loose),hair.y/select(4.8,1.3,wool));
    let nap = noised2(nap_chart+8.3).x;
    let fleece = (nap-.5)*bandlimit_weight(1.,pitch/.41);
    let guard_mm = select(.010,.004,wool)*(.35+.65*lock.body);
    let mass = mix(g.pile,lock.body,select(.23,.15,kind==2u));
    var grit = 0.;
    var d_silt = vec2f(0.);
    var silt_variance = 0.;
    if kind==2u {
        let q = NOISE_ROT*mm/.58+1.7*f.clay.clod;
        let coarse = noised2(q);
        let fine = gradnoise2(NOISE_ROT*q*2.35+2.4);
        let d_clod = vec2f(fx.clay.clod-f.clay.clod,fy.clay.clod-f.clay.clod)/.12;
        let d_cover = vec2f(fx.clay.cover-f.clay.cover,fy.clay.cover-f.clay.cover)/.12;
        let grit_j = NOISE_ROT*(1./.58)+1.7*mat2x2f(vec2f(d_clod.x),vec2f(d_clod.y));
        let grit_metric = grit_j*chart_metric*transpose(grit_j);
        let trace = grit_metric[0].x+grit_metric[1].y;
        let grit_pitch = fp_mm*sqrt(.5*trace);
        let coarse_keep = bandlimit_weight(1.,grit_pitch);
        let fine_keep = bandlimit_weight(2.35,grit_pitch);
        grit = (coarse.x-.5)*coarse_keep+.55*fine.x*fine_keep;
        let d_grit = coarse_keep*coarse.yz+.55*2.35*fine_keep*transpose(NOISE_ROT)*fine.yz;
        let amplitude = .073*f.clay.cover;
        d_silt = .073*grit*d_cover+amplitude*transpose(grit_j)*d_grit;
        // Half the per-axis derivative second moment of quintic gradient
        // noise with uniformly directed unit corner gradients is .1950575.
        silt_variance = amplitude*amplitude*trace*((.25*1810./4851.)*(1.-coarse_keep*coarse_keep)
            +.1950575*.55*.55*2.35*2.35*(1.-fine_keep*fine_keep));
    }
    let silt_height = .073*f.clay.cover*grit;
    let h = f.height+.033*fabric+silt_height;
    let dh = vec2f(fx.height-f.height,fy.height-f.height)/.12;
    // A quad difference pairs adjacent strand slopes. On a wet shaft that
    // produces a diamond screen in the reflection even when the carrier is
    // below Nyquist. Differentiate each filtered packet at the actual hit.
    let d_body = vec2f(fx.lock.body-lock.body,fy.lock.body-lock.body)/.12;
    let d_guard = guard_mm*transpose(guard_j)*guards.gradient
        +guards.height*select(.010,.004,wool)*.65*d_body;
    let tilt = dh+.033*d_fabric+d_guard+d_silt;
    let crown = normalize(ng-tilt.x*px-tilt.y*py);
    let part = smoothstep(.26,.72,mass);
    let exposed = smoothstep(.12,.82,lock.end);
    let loose_tip = saturate(.82*exposed+.18*loose+.11*fabric);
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
    let shaft_color = mix(roots,tips,part)*mix(.84,1.16,g.weather);
    var color: vec3f; var rough: f32; var aniso: f32;
    var thickness = 0.; var coat = 0.; var coat_rough = .22; var scatter = 0.; var radius = 1.;
    var tint = vec3f(.67,.39,.22);
    switch kind {
        case 0u: {
            color = shaft_color;
            color *= 1.+.65*fabric+.46*fleece+.085*exposed+.22*lock.ridge+.23*guards.height;
            color += vec3f(.219,.196,.173)*stray;
            rough = .50+.08*silk; aniso = -.78;
        }
        case 1u: {
            color = shaft_color;
            color *= 1.+.38*fabric+.49*fleece+.22*guards.height+.12*lock.ridge;
            color += vec3f(.139,.121,.110)*stray;
            rough = .76; aniso = -.31; scatter = .095+.095*exposed; radius = 1.35;
            thickness = mix(2.15,.32,loose_tip);
            tint = vec3f(.82,.53,.32);
        }
        case 2u: {
            let mud = f.clay.cover;
            let shaft = shaft_color*(1.+.42*fabric+.16*lock.ridge);
            let silt_color = mix(vec3f(.061,.045,.032),vec3f(.143,.106,.077),f.clay.clod);
            color = mix(shaft+.052*stray,silt_color*(1.+.87*grit-.22*f.clay.crack),mud);
            rough = mix(.255+.045*silk,.75+.11*f.clay.clod,mud);
            aniso = mix(-.84,-.09,mud); coat = (.18+.31*part)*(1.-mud); coat_rough = .21;
        }
        default: {
            color = shaft_color;
            color = mix(color,vec3f(.64,.57,.46),.23*exposed);
            color *= 1.+.34*fabric+.24*fleece+.22*guards.height+.12*lock.ridge;
            color += vec3f(.17,.155,.13)*stray;
            rough = .49+.065*silk; aniso = -.84;
            scatter = .16+.19*exposed; tint = vec3f(.92,.63,.32); radius = 1.65;
            thickness = mix(3.0,.36,loose_tip);
        }
    }
    // The darker bed seen through loose guards shares the broad pile
    // colour. This limits pigment excursions while retaining fibre relief.
    color = mix(mix(roots,tips,g.pile),color,array(.55,.56,.94,.42)[kind]);
    // Narrow cuticle reflections and a broader population tilted the other
    // way share the fibre tangent. Mixing occurs over adjacent sub-bundles.
    let shift = array(.080,.018,.034,.092)[kind]*(2.*silk-1.);
    var s = micro_surface_default(color,normalize(crown+shift*tangent));
    let rejected = root_metric*(1.-root_keep*root_keep)+.62*.62*card_metric*(1.-card_keep*card_keep);
    // noised2 is unsigned, so the signed-noise variance coefficient takes
    // a factor of one quarter. Fold rejected slopes once for the whole pile.
    let variance = silt_variance+guard_mm*guard_mm*guards.variance+(.25*1810./4851.)*.033*.033*rejected;
    s.tangent = tangent; s.anisotropy = aniso;
    s.roughness = mc_fold_roughness(rough,variance);
    s.height_m = .001*(h+guard_mm*guards.height); s.micro_ao = .73+.27*part;
    s.ior = select(1.52,1.34,kind==2u); s.coat = coat; s.coat_rough = coat_rough;
    s.thickness_mm = thickness; s.sss_weight = scatter; s.sss_color = tint; s.sss_radius_mm = radius;
    return s;
}

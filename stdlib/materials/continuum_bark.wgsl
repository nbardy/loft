// The chart is in metres, with a unit circumferential and axial frame.
// A zero circumference selects an open bark sheet.
struct BarkChart { uv: vec2f, circumference_m: f32, frame_ws: mat3x3f, u_per_m: f32 }
struct BarkSurface { albedo: vec3f, normal: vec3f, roughness: f32, height_m: f32 }
struct BarkCut { height: f32, slope: vec2f, opening: f32, shoulder: f32, damp: f32 }

fn continuum_bark_cylinder(p: vec3f, radius_m: f32) -> BarkChart {
    // Select before normalizing. A cap pole has no azimuth, so anchor its
    // frame at angle zero (+Z radial, +X tangent), even on eager backends.
    let n = normalize(select(vec3f(0,0,1),vec3f(p.x,0,p.z),dot(p.xz,p.xz)>=1e-12));
    let angle = 6.28318530718*fract(atan2(n.x,n.z)/6.28318530718);
    return BarkChart(vec2f(angle*radius_m,p.y),6.28318530718*radius_m,
        mat3x3f(vec3f(n.z,0,-n.x),vec3f(0,1,0),n),1.);
}

fn bark_wrap(i: i32, count: i32) -> i32 {
    let n = max(1,count);
    let wrapped = ((i % n) + n) % n;
    return select(i,wrapped,count > 0);
}
fn bark_columns(period: f32, pitch: f32) -> i32 {
    return select(0,max(1,i32(round(period/pitch))),period > 0.);
}
fn bark_pitch(period: f32, count: i32, nominal: f32) -> f32 {
    // Select the numerator before division. The zero-period open chart
    // needs a positive metric even when Metal speculates either chart path.
    return (period + select(nominal,0.,count > 0))/f32(max(1,count));
}
fn bark_event(key: vec2i, count: i32, seed: u32) -> u32 {
    return continuum_hash(continuum_hash(bitcast<u32>(bark_wrap(key.x,count)) ^ seed) ^ bitcast<u32>(key.y));
}
fn bark_jet(x: f32, width: f32, speed: f32, a: f32, da: f32) -> vec3f {
    let t = x/width;
    let g = exp(-t*t);
    let du = -2.*t*g/width;
    return vec3f(a*g,a*du, da*g-a*du*speed);
}
fn bark_taper(x: f32, inner: f32, outer: f32) -> vec2f {
    let f = saturate((abs(x)-inner)/(outer-inner));
    return vec2f(1.-f*f*(3.-2.*f),-6.*f*(1.-f)*sign(x)/(outer-inner));
}
fn bark_furrows(uv: vec2f, period: f32, fp: f32, seed: u32, depth: f32, cedar: bool) -> BarkCut {
    return bark_furrow_grid(uv,vec2f(period,0),fp,seed,depth,cedar);
}

fn bark_furrows_periodic(uv_m: vec2f, span_m: vec2f, fp_m: f32, seed: u32, depth: f32) -> BarkCut {
    // Reduce to one turn so opposite endpoints also agree in f32.
    let uv = uv_m-floor(uv_m/span_m)*span_m;
    return bark_furrow_grid(uv,span_m,fp_m,seed,depth,true);
}

fn bark_furrow_grid(uv: vec2f, span: vec2f, fp: f32, seed: u32, depth: f32, cedar: bool) -> BarkCut {
    // An old cedar sheds several short, overlapping scales per growth lane.
    let spacing = select(.29,.108,cedar);
    let nominal = select(.73,.214,cedar);
    let count = bark_columns(span.x,spacing);
    let rows = bark_columns(span.y,nominal);
    let pitch = bark_pitch(span.x,count,spacing);
    let rise = bark_pitch(span.y,rows,nominal);
    // Match both drift and its derivative across the axial seam. Open
    // sheets and cylinders retain the original frequencies and speeds.
    var rate = vec2f(5.8,14.1);
    var speed = vec2f(.0928,.1269);
    if rows > 0 {
        let turn = 6.2831853 / select(1.,span.y,rows > 0);
        rate = turn*max(vec2f(1),round(rate/turn));
        speed = vec2f(.016,.009)*rate;
    }
    let col = i32(floor(uv.x/pitch+.5));
    var cut = BarkCut(0.,vec2f(0),0.,0.,0.);
    for (var x = -1; x <= 1; x++) {
        let lane = col+x;
        // The outer shoulder dies before this lane leaves the three-column
        // neighborhood, including on small wrapped billets.
        let skirt = select(vec2f(1,0),bark_taper(uv.x/pitch-f32(lane),1.,1.47),cedar);
        let bias = f32(bark_event(vec2i(lane,0),count,seed) & 65535u)/65536.;
        let sway = rate.x*uv.y+6.2831853*bias;
        let fray = rate.y*uv.y-3.1*bias;
        let drift = .016*sin(sway)+.009*sin(fray);
        let drift_v = speed.x*cos(sway)+speed.y*cos(fray);
        let z = uv.y/rise+bias;
        let row = i32(floor(z));
        for (var y = -1; y <= 1; y++) {
            // Wrap the identity alone. An event crossing an edge still
            // needs the nearby image of its centre for distances and jets.
            let key = vec2i(lane,bark_wrap(row+y,rows));
            let h = bark_event(key,count,seed ^ 0x9d087edeu);
            let r = unpack4x8unorm(h);
            let s = unpack4x8unorm(continuum_hash(h ^ 0x2afa70efu));
            let center = rise*(f32(row+y)-bias+.5+.46*(r.x-.5));
            // The first omitted row is at least (1.5 - .23) pitches away.
            let half_len = min(1.25*rise,select(mix(.10,.60,r.y),mix(.076,.186,r.y),cedar));
            let t = (uv.y-center)/half_len;
            if abs(t) >= 1. { continue; }
            let tip = bark_taper(t,select(.55,.33,cedar),1.);
            let c = (f32(lane)+.79*(r.z-.5))*pitch + drift + .015*(r.w-.5)*t
                + .026*(s.x-.5)*(t*t-.2) + .026*(s.y-.5)*t*t*t;
            let dc = drift_v + (.015*(r.w-.5)+.052*(s.x-.5)*t+.078*(s.y-.5)*t*t)/half_len;
            let w = select(.5*mix(.004,.018,s.z)*mix(.63,1.,tip.x),mix(.0025,.012,s.z),cedar);
            let width = max(w,.64*fp);
            let amp = skirt.x*tip.x*w/width;
            let derivative = skirt.x*tip.y/half_len*w/width;
            let dx = uv.x-c;
            let hand = select(1.,select(-1.,1.,s.x>.36),cedar);
            let f = bark_jet(dx,width,dc,amp,derivative);
            let lip = bark_jet(dx-hand*2.06*w,1.65*width,dc,amp,derivative);
            let flank_offset = select(2.5*w,mix(.018,.041,s.y),cedar);
            let flank = bark_jet(dx-hand*flank_offset,max(mix(.020,.041,r.y),4.8*width),dc,amp,derivative);
            let d = select(mix(.005,.024,s.w),mix(.007,.024,s.w),cedar)*depth;
            // One bank curls clear of the split. Its outer lamina is raised
            // and exposed while the opposite bank falls straight to bast.
            let rel = d*(-f+select(.42,.35,cedar)*lip+select(.29,1.04,cedar)*flank);
            cut.height += rel.x;
            cut.slope += rel.yz+vec2f(rel.x*skirt.y/max(skirt.x*pitch,1e-6),0);
            cut.opening = max(cut.opening,f.x);
            let shoulder = select(max(.68*lip.x,.92*flank.x),max(.64*lip.x,flank.x)*(1.-f.x),cedar);
            cut.shoulder = max(cut.shoulder,shoulder);
            cut.damp = max(cut.damp,f.x*mix(.26,.96,r.w));

            // A secondary cubic starts tangent to the primary. It leaves
            // at variable axial stations and dies before the parent tip.
            let fork = t - mix(-.56,.02,s.x);
            if s.y > .36 && fork > 0. && fork < .80 {
                let start = saturate(fork/.24);
                let stop = saturate((fork-.44)/.36);
                let rise_in = smoothstep(0.,.24,fork);
                let die_out = 1.-smoothstep(.44,.80,fork);
                let end = rise_in*die_out;
                let de = (6.*start*(1.-start)*die_out/.24 - 6.*stop*(1.-stop)*rise_in/.36)/half_len;
                let div = (s.w-.45)*.13*fork*fork*(1.+.45*fork);
                let div_v = (s.w-.45)*.13*(2.*fork+1.35*fork*fork)/half_len;
                let child = bark_jet(dx-div,width*.68,dc+div_v,end*amp,select(0.,de*amp+end*derivative,cedar));
                cut.height -= .55*d*child.x;
                cut.slope -= .55*d*(child.yz+vec2f(child.x*skirt.y/max(skirt.x*pitch,1e-6),0));
                cut.opening = max(cut.opening,.75*child.x);
                cut.damp = max(cut.damp,.44*child.x);
            }
        }
    }
    return cut;
}

fn bark_wound(uv: vec2f, period: f32, fp: f32, seed: u32, density: f32) -> BarkCut {
    let count = select(0,max(1,i32(floor(period/.84))),period>0.);
    let pitch = bark_pitch(period,count,.84);
    let z = uv/vec2f(pitch,.84);
    let cell = vec2i(floor(z+.5));
    let h = bark_event(cell,count,seed ^ 0x72daa79bu);
    let r = unpack4x8unorm(h);
    var cut = BarkCut(0.,vec2f(0),0.,0.,0.);
    if r.x >= density || (period > 0. && period < .34) { return cut; }
    // Cells have at least .84 m centre spacing on multi-site axes and
    // at most .12 m centre excursion, giving a .60 m hard core.
    let d = uv - vec2f(cell)*vec2f(pitch,.84) - .24*(r.yz-.5)*vec2f(min(1.,pitch/.84),1.);
    let angle = 1.63*(r.w-.5);
    let axis = vec2f(cos(angle),sin(angle));
    let j = mat2x2f(axis,vec2f(-axis.y,axis.x));
    let q = transpose(j)*d;
    let s = unpack4x8unorm(continuum_hash(h ^ 0xeaa0d72du));
    let len = mix(.046,.131,s.x);
    let v = q.y/len;
    let ends = bark_taper(v,.21,1.);
    let k = .029*(s.z-.5);
    let u = q.x-k*v*v+.010*s.y*v*v*v;
    let du = (2.*k*v-.030*s.y*v*v)/len;
    let w = mix(.008,.024,s.w);
    let width = max(w,.55*fp);
    let seam = bark_jet(u,width,du,ends.x*w/width,ends.y/len*w/width);
    let bank = bark_jet(u-1.5*w,1.8*width,du,ends.x*w/width,ends.y/len*w/width);
    // An oblique exposed seam carries one raised roll of callus.
    let rel = .011*(-seam+.85*bank);
    return BarkCut(rel.x,j*rel.yz,.51*seam.x,.66*bank.x,.28*seam.x);
}

// Tracked in the same wrapped chart as the plates. The smooth jet shifts a
// group of neighbouring scales together as the cambium changes direction.
fn bark_field(uv: vec2f, period: f32, spacing: vec2f, seed: u32) -> vec3f {
    return bark_field_periodic(uv,vec2f(period,0),spacing,seed);
}

// Value and two physical derivatives. Each zero span leaves that axis open.
fn bark_field_periodic(uv_m: vec2f, span_m: vec2f, spacing: vec2f, seed: u32) -> vec3f {
    let count = bark_columns(span_m.x,spacing.x);
    let rows = bark_columns(span_m.y,spacing.y);
    let pitch = vec2f(bark_pitch(span_m.x,count,spacing.x),bark_pitch(span_m.y,rows,spacing.y));
    // Reduce whole turns before division so the endpoints agree in f32.
    // The open trunk keeps its unwrapped coordinates on both axes.
    let tile = count > 0 && rows > 0;
    let turns = floor(uv_m/select(vec2f(1),span_m,tile));
    let q = select(uv_m,uv_m-turns*span_m,tile)/pitch;
    let cell = vec2i(floor(q));
    let f = fract(q);
    let w = f*f*(3.-2.*f);
    let dw = 6.*f*(1.-f)/pitch;
    let lo = vec2i(cell.x,bark_wrap(cell.y,rows));
    let hi = vec2i(cell.x,bark_wrap(cell.y+1,rows));
    let a = f32(bark_event(lo,count,seed) & 65535u)/65535.;
    let b = f32(bark_event(lo+vec2i(1,0),count,seed) & 65535u)/65535.;
    let c = f32(bark_event(hi,count,seed) & 65535u)/65535.;
    let d = f32(bark_event(hi+vec2i(1,0),count,seed) & 65535u)/65535.;
    return vec3f(mix(mix(a,b,w.x),mix(c,d,w.x),w.y),
        mix(b-a,d-c,w.y)*dw.x,mix(c-a,d-b,w.x)*dw.y);
}

// Linear RGB and exposed silver rind fraction. The donor modulates the
// cinnamon palette by intensity, avoiding a blue cast on sheltered bast.
fn bark_cedar_compose_calibrated(fiber: vec3f, f: BarkCut, weather: f32, flakes: vec3f,
                                growth_moss: f32) -> vec4f {
    let opening = saturate(f.opening);
    let shoulder = saturate(f.shoulder*(1.-.72*opening));
    let exposed = smoothstep(.10,.62,shoulder*(.55+.72*weather+.21*flakes.x));
    let recess = smoothstep(.10,.78,opening);
    let donor = max(vec3f(.01),fiber);
    let bast = mix(vec3f(.135,.052,.022),vec3f(.245,.098,.041),
        saturate(dot(donor,vec3f(2.4,1.4,.6))*mix(.75,1.15,weather)));
    let rind = mix(vec3f(.165,.162,.156),vec3f(.265,.262,.254),
        saturate(.42+.45*weather+.28*donor.r));
    let split = mix(vec3f(.018,.008,.005),vec3f(.044,.015,.009),weather);
    let fray = smoothstep(.35,.65,exposed)*(1.-smoothstep(.65,.90,exposed));
    let layers = mix(bast,rind,exposed)*(1.+.18*(flakes.x-.5))+vec3f(.045,.030,.016)*fray;
    let moss = saturate(growth_moss)*smoothstep(.16,.56,opening+.37*f.damp);
    return vec4f(mix(mix(layers,split,recess),vec3f(.051,.069,.035),moss),exposed);
}

fn bark_cut_surface(chart: BarkChart, fp: MaterialFootprint,
                    state: ContinuumState, growth: vec3f, billet: bool, hand_lens: bool) -> BarkSurface {
    let seed = state.seed;
    let period = chart.circumference_m;
    var uv = chart.uv;
    // Keep the open chart exactly in place without forming a zero
    // divisor in the cylindrical wrap calculation.
    let wrap_m = period + f32(period == 0.);
    // Round equivalent charts in the same positive turn before centering.
    // Near the back branch an extra turn aligns u and u+C before subtracting,
    // so rounding the input turn cannot perturb the narrow fibre gradients.
    let turns = floor(uv.x/wrap_m+.5);
    let centered = fma(-turns,period,uv.x);
    let anchor = select(1.,2.,centered < -.4375*period);
    uv.x = fma(anchor-turns,period,uv.x)-anchor*period;
    let timber = bitcast<f32>(state.p1);
    let cedar = timber < .5;
    let wound = bark_wound(uv,period,fp.width_m,seed,growth.z);
    let phase = 6.2831853*f32((seed-1u) & 255u)/256.;
    let a = 9.666439*uv.y+phase;
    let b = 16.981582*uv.y-.65*phase;
    // Sparse long-axis drift has determinant one. In the registered
    // central 480 mm chart the original wood face supplies its own lean.
    let axial_gain = smoothstep(.22,.59,abs(uv.y));
    let g = saturate((abs(uv.y)-.22)/.37);
    let dg = sign(uv.y)*6.*g*(1.-g)/.37;
    let drift = .012*sin(a)+.0048*sin(b);
    let shear = axial_gain*drift;
    // Only du/dv changes. Its derivative includes the axial envelope.
    let k = axial_gain*(.11599727*cos(a)+.08151159*cos(b))+dg*drift;
    let metric = mat2x2f(vec2f(chart.u_per_m,0),vec2f(0,1));
    var cambium = vec3f(shear,0,k);
    if cedar {
        // Bend groups of fibre bundles over several scales. Pull both slope
        // moments and the footprint through this exact chart derivative.
        let plate = bark_field(uv,period,vec2f(.210,.285),seed ^ 0xb2db499bu);
        let stem = bark_field(uv,period,vec2f(.410,.590),seed ^ 0x79bf73cdu);
        cambium = .046*(plate-vec3f(.5,0,0))+.024*(stem-vec3f(.5,0,0));
    }
    let j = mat2x2f(vec2f(1.+cambium.y,0),vec2f(cambium.z,1))*metric;
    let warped = uv+vec2f(cambium.x,0);
    let f = bark_furrows(select(uv,warped,cedar),period,fp.width_m,seed,growth.x,cedar);
    let to_chart = transpose(chart.frame_ws);
    let dx = j*(to_chart*fp.dx_m).xy;
    let dy = j*(to_chart*fp.dy_m).xy;
    let major = continuum_major_axis(dot(dx,dx),dot(dx,dy),dot(dy,dy));
    // Protected rind survives in coherent cambial strips. The physical
    // moisture field closes with the trunk; magnification never relocates a
    // sheltered fibre pocket or paints a second furrow on top of it.
    let retained = bark_field(uv,period,vec2f(.39,.93),seed ^ 0xad90177du).x;
    let closure = max(wound.opening,f.opening);
    let contrast = mix(.24,1.,smoothstep(.25,.61,retained+.22*closure));
    // Once a pixel integrates several bast fibres, the broad donor should
    // describe the rind's local average. The real, seeded trunk furrows
    // continue to supply their own relief, moisture and terminations.
    let merged = smoothstep(.00070,.0022,major);
    // A short billet fits one source section: its cinnamon/silver wood
    // layers survive even when individual bast fibres fold into a mip.
    let old_gain = select(mix(contrast,.10+.13*retained,merged),1.,billet);
    let cedar_gain = mix(.49+.20*retained,.32+.18*retained,merged);
    let rind_gain = select(old_gain,cedar_gain,cedar);
    // Keep the fine baked fibre residual in the same moment ledger as the
    // broad rind, including when a bounce integrates over both bands.
    let t = study_chart(warped,period,major,state,false,rind_gain,hand_lens);
    if cedar {
        // Oxidized bark carries the donor's fibre pigment even between
        // events. Grey fibres survive only along the raised, broken lips.
        let opening = max(f.opening,wound.opening);
        let weather = bark_field(warped,period,vec2f(.041,.092),seed ^ 0x63d83595u).x;
        let flakes = bark_field(warped,period,vec2f(.014,.047),seed ^ 0x395ba493u);
        let fabric_gain = 1.-smoothstep(.002,.008,major);
        let shoulder = saturate(max(f.shoulder,wound.shoulder)*(1.-.72*opening));
        let fiber = vec3f(.25)+t.pigment_phase.rgb;
        let bast = fiber*vec3f(.48,.34,.35)*mix(.70,1.13,weather);
        let rind = fiber*vec3f(.58,.63,.72)+vec3f(.025,.024,.026);
        let exposed = smoothstep(.10,.64,shoulder*(.51+.76*weather+.21*flakes.x));
        let recess = smoothstep(.08,.77,opening);
        let split = mix(vec3f(.022,.009,.009),vec3f(.058,.017,.014),weather);
        let pocket = bark_field(uv,period,vec2f(.057,.104),seed ^ 0x17ab8f1u).x;
        let moss = growth.y*smoothstep(.43,.78,pocket)*smoothstep(.16,.56,opening+.37*f.damp);
        let layers = mix(bast,rind,exposed)*(1.+.21*fabric_gain*(flakes.x-.5));
        let color = mix(mix(layers,split,recess),vec3f(.051,.069,.035),moss);
        let slope_j = .84*j;
        let m = continuum_reconstruct_moments(continuum_pullback(t,slope_j));
        let flake_depth = .0035*fabric_gain;
        let slope = m.mu+transpose(j)*(f.slope+flake_depth*flakes.yz)+transpose(metric)*wound.slope;
        let normal = chart.frame_ws*normalize(vec3f(-slope,1));
        // A smoothstep-interpolated uniform lattice has mean slope variance
        // 26/175 per normalized axis. Fold only the flake band lost to LOD.
        let flake_u = vec2f(j[0].x,j[1].x)/.014;
        let flake_v = vec2f(j[0].y,j[1].y)/.047;
        let flake_var = (13./175.)*.0035*.0035*(dot(flake_u,flake_u)+dot(flake_v,flake_v));
        let base_roughness = clamp(m.r_eff+.04+.05*exposed-.07*recess,.57,1.);
        let roughness = min(1.,sqrt(sqrt(pow(base_roughness,4.)+(1.-fabric_gain*fabric_gain)*flake_var)));
        return BarkSurface(saturate(color),normal,roughness,
            .84*t.slope_height_r4.z+f.height+wound.height+flake_depth*(flakes.x-.5));
    }
    let m = continuum_reconstruct_moments(continuum_pullback(t,j));
    // The study already owns the cinnamon/silver layer transition. Long
    // furrows and branch callus add shelter and moisture at trunk scale.
    let bark = select(.36,1.,timber<.5);
    let macro_weight = bark;
    let wet = max(f.damp,wound.damp);
    let opening = max(f.opening,wound.opening);
    let catchment = bark_field(uv,period,vec2f(.098,.20),seed ^ 0x17ab8f1u).x;
    let moss = macro_weight*growth.y*opening*smoothstep(.38,.70,catchment);
    let c = (vec3f(.25)+t.pigment_phase.rgb)*(1.-macro_weight*(.48*opening+.12*wet));
    let bast_tint = mix(vec3f(.82,.68,.55),vec3f(1),smoothstep(.14,.70,retained));
    let color = mix(c*mix(vec3f(1),bast_tint,bark),vec3f(.062,.079,.034),moss);
    let slope = m.mu+macro_weight*transpose(metric)*(f.slope+wound.slope);
    let normal = chart.frame_ws*normalize(vec3f(-slope,1));
    return BarkSurface(saturate(color),normal,clamp(m.r_eff-.04*macro_weight*wet,.18,1.),
        t.slope_height_r4.z+macro_weight*(f.height+wound.height));
}

fn continuum_bark_surface(chart: BarkChart, fp: MaterialFootprint,
                          state: ContinuumState, growth: vec3f) -> BarkSurface {
    return bark_cut_surface(chart,fp,state,growth,false,false);
}

// The chart is in metres, with a unit circumferential and axial frame.
// A zero circumference selects an open bark sheet.
struct BarkChart { uv: vec2f, circumference_m: f32, frame_ws: mat3x3f, u_per_m: f32 }
struct BarkSurface { albedo: vec3f, normal: vec3f, roughness: f32, height_m: f32 }
struct BarkCut { height: f32, slope: vec2f, opening: f32, shoulder: f32, damp: f32 }

fn continuum_bark_cylinder(p: vec3f, radius_m: f32) -> BarkChart {
    let n = normalize(vec3f(p.x,0,p.z));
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
fn bark_furrows(uv: vec2f, period: f32, fp: f32, seed: u32, depth: f32) -> BarkCut {
    let count = bark_columns(period,.106);
    let pitch = bark_pitch(period,count,.106);
    let col = i32(floor(uv.x/pitch+.5));
    var cut = BarkCut(0.,vec2f(0),0.,0.,0.);
    for (var x = -1; x <= 1; x++) {
        let lane = col+x;
        let bias = f32(bark_event(vec2i(lane,0),count,seed) & 65535u)/65536.;
        let sway = 5.8*uv.y+6.2831853*bias;
        let fray = 14.1*uv.y-3.1*bias;
        let drift = .016*sin(sway)+.009*sin(fray);
        let drift_v = .0928*cos(sway)+.1269*cos(fray);
        let z = uv.y/.73+bias;
        let row = i32(floor(z));
        for (var y = -1; y <= 1; y++) {
            let key = vec2i(lane,row+y);
            let h = bark_event(key,count,seed ^ 0x9d087edeu);
            let r = unpack4x8unorm(h);
            let s = unpack4x8unorm(continuum_hash(h ^ 0x2afa70efu));
            let center = .73*(f32(key.y)-bias+.5+.46*(r.x-.5));
            let half_len = mix(.10,.60,r.y);
            let t = (uv.y-center)/half_len;
            if abs(t) >= 1. { continue; }
            let tip = bark_taper(t,.55,1.);
            let c = (f32(lane)+.79*(r.z-.5))*pitch + drift + .015*(r.w-.5)*t
                + .026*(s.x-.5)*(t*t-.2) + .026*(s.y-.5)*t*t*t;
            let dc = drift_v + (.015*(r.w-.5)+.052*(s.x-.5)*t+.078*(s.y-.5)*t*t)/half_len;
            let w = .5*mix(.004,.018,s.z)*mix(.63,1.,tip.x);
            let width = max(w,.64*fp);
            let amp = tip.x*w/width;
            let derivative = tip.y/half_len*w/width;
            let dx = uv.x-c;
            let f = bark_jet(dx,width,dc,amp,derivative);
            let lip = bark_jet(dx-2.06*w,1.65*width,dc,amp,derivative);
            let flank = bark_jet(dx-2.5*w,max(mix(.020,.041,r.y),4.8*width),dc,amp,derivative);
            let d = mix(.005,.024,s.w)*depth;
            let rel = d*(-f+.42*lip+.29*flank);
            cut.height += rel.x;
            cut.slope += rel.yz;
            cut.opening = max(cut.opening,f.x);
            cut.shoulder = max(cut.shoulder,max(.68*lip.x,.92*flank.x));
            cut.damp = max(cut.damp,f.x*mix(.26,.96,r.w));

            // A secondary cubic starts tangent to the primary. It leaves
            // at variable axial stations and dies before the parent tip.
            let fork = t - mix(-.56,.02,s.x);
            if s.y > .36 && fork > 0. && fork < .80 {
                let end = smoothstep(0.,.24,fork)*(1.-smoothstep(.44,.80,fork));
                let div = (s.w-.45)*.13*fork*fork*(1.+.45*fork);
                let div_v = (s.w-.45)*.13*(2.*fork+1.35*fork*fork)/half_len;
                let child = bark_jet(dx-div,width*.68,dc+div_v,end*amp,0.);
                cut.height -= .55*d*child.x;
                cut.slope -= .55*d*child.yz;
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
    let count = bark_columns(period,spacing.x);
    let pitch = vec2f(bark_pitch(period,count,spacing.x),spacing.y);
    let q = uv/pitch;
    let cell = vec2i(floor(q));
    let f = fract(q);
    let w = f*f*(3.-2.*f);
    let dw = 6.*f*(1.-f)/pitch;
    let a = f32(bark_event(cell,count,seed) & 65535u)/65535.;
    let b = f32(bark_event(cell+vec2i(1,0),count,seed) & 65535u)/65535.;
    let c = f32(bark_event(cell+vec2i(0,1),count,seed) & 65535u)/65535.;
    let d = f32(bark_event(cell+vec2i(1,1),count,seed) & 65535u)/65535.;
    return vec3f(mix(mix(a,b,w.x),mix(c,d,w.x),w.y),
        mix(b-a,d-c,w.y)*dw.x,mix(c-a,d-b,w.x)*dw.y);
}

fn bark_check(u: f32, lane: i32, row: i32, count: i32, seed: u32) -> vec2f {
    let r = unpack4x8unorm(bark_event(vec2i(lane,row),count,seed ^ 0x6de2f835u));
    // Shared breaks vary the 37.5 mm axial interval to roughly 15–60 mm.
    // Two chatter scales leave small teeth where the rind tears across grain.
    let coarse = mix(184.,353.,r.y);
    let fine = mix(610.,1120.,r.x);
    let a = coarse*u+6.2831853*r.z;
    let b = fine*u+6.2831853*r.w;
    let slant = .16*(r.y-.5);
    return vec2f(.014*(r.x-.5)+slant*u+.00115*sin(a)+.00069*sin(b),
        slant+.00115*coarse*cos(a)+.00069*fine*cos(b));
}

fn bark_scale_edge(lane: i32, pitch: f32, count: i32, seed: u32) -> f32 {
    let mark = f32(bark_event(vec2i(lane,0),count,seed ^ 0x049903bdu) & 65535u)/65536.;
    // Neighbouring ridges share each split but can be narrow splinters
    // or broad strips with widths from roughly 18 to 68 mm.
    return (f32(lane)+.62*(mark-.5))*pitch;
}

fn bark_scales(uv: vec2f, period: f32, fp: f32, seed: u32) -> BarkCut {
    // Drop the transverse silhouettes once their narrow lips cover only
    // part of a distant pixel; the longitudinal growth still reads.
    let keep = 1.-smoothstep(.00125,.0041,fp);
    if keep == 0. { return BarkCut(0.,vec2f(0),0.,0.,0.); }
    let drift = bark_field(uv,period,vec2f(.091,.127),seed ^ 0xd8f527abu);
    let x = uv.x+.029*(drift.x-.5);
    let dx = vec2f(1,0)+.029*drift.yz;
    let count = bark_columns(period,.043);
    let pitch = bark_pitch(period,count,.043);
    let col = i32(floor(x/pitch));
    let edge0 = bark_scale_edge(col,pitch,count,seed);
    let edge1 = bark_scale_edge(col+1,pitch,count,seed);
    let lane = col - i32(x < edge0) + i32(x >= edge1);
    let left = bark_scale_edge(lane,pitch,count,seed);
    let right = bark_scale_edge(lane+1,pitch,count,seed);
    let span = right-left;
    let u = x-.5*(left+right);
    let strip = f32(bark_event(vec2i(lane,0),count,seed ^ 0x22bbf345u) & 65535u)/65536.;
    let row_m = uv.y+.0375*strip;
    let row = i32(floor(row_m/.0375));
    let a = bark_check(u,lane,row,count,seed);
    let b = bark_check(u,lane,row+1,count,seed);
    let here = row - i32(row_m < .0375*f32(row)+a.x)
        + i32(row_m >= .0375*f32(row+1)+b.x);
    let lo = bark_check(u,lane,here,count,seed);
    let hi = bark_check(u,lane,here+1,count,seed);
    let d = vec2f(row_m-.0375*f32(here)-lo.x,.0375*f32(here+1)+hi.x-row_m);
    let dd = mat2x2f(vec2f(0,1)-lo.y*dx,hi.y*dx-vec2f(0,1));
    let mark = unpack4x8unorm(bark_event(vec2i(lane,here),count,seed ^ 0x8d72161bu));
    let side = bark_taper(u,(.21+.18*mark.z)*span,.50*span);
    // Millimetre lips carry the edge steepness across pixels. Keep the
    // narrowest chip bevel broad enough for equivalent wrapped f32 charts.
    let width = max(vec2f(mix(.00135,.00265,mark.x),mix(.00165,.0043,mark.y)),vec2f(.91*fp));
    let bottom = bark_taper(d.x,0.,width.x);
    let top = bark_taper(d.y,0.,width.y);
    let crust = (1.-bottom.x)*(1.-top.x);
    let dcrust = dd * -vec2f(bottom.y*(1.-top.x),top.y*(1.-bottom.x));
    let age = d.y/(d.x+d.y);
    let dage = dd*vec2f(-age,1.-age)/(d.x+d.y);
    // Each attached upper end sits low. Its free lower lip lifts ~1–4 mm
    // and turns steeply into the sheltered check underneath.
    let lift = .24+.76*age*age;
    let crown = crust*lift;
    let dcrown = lift*dcrust+crust*1.52*age*dage;
    // Runout leaves some checks barely open on thin bark and deeper ones
    // where several layers have built up at once.
    let stand = bark_field(uv,period,vec2f(.054,.093),seed ^ 0xdc0e571fu);
    let w = saturate((stand.x+.19*(mark.w-.5)-.21)/.58);
    let exposed = .16+.84*w*w*(3.-2.*w);
    let dexposed = (.84*6./.58)*w*(1.-w)*stand.yz;
    let thickness = mix(.00135,.0046,mark.w);
    let height = keep*thickness*side.x*crown*exposed;
    let grad = keep*thickness*(exposed*(side.y*crown*dx+side.x*dcrown)+side.x*crown*dexposed);
    // Transverse checks die against the axial cleft. Their shadow shares
    // the same support, so colour follows the peeling layer's actual edge.
    let check = keep*exposed*min(1.,.00145/max(.00145,fp))*side.x*max(bottom.x,.72*top.x);
    let crest = keep*exposed*side.x*crust*(.31+.37*age+.32*mark.w);
    return BarkCut(height,grad,check,crest,check*(.31+.56*mark.y));
}

fn bark_donor(bank: u32, uv: vec2f, world_tiles: f32, lod: f32, gain: f32, seed: u32) -> ContinuumTexel {
    if world_tiles == 0. { return continuum_sample_meso_tri(bank,uv,lod,gain,seed,0u,false); }
    // Close the lattice by an integer number of columns. Subtract each
    // vertex's physical origin from the donor phase, so both the hash and
    // sampled texels agree through 0/2pi without scaling the grain metric.
    let count = max(1,i32(round(world_tiles)));
    let stride = (world_tiles + f32(world_tiles == 0.))/f32(count);
    let lx = uv.x/stride - uv.y*.57735026919;
    let ly = uv.y*1.15470053838;
    let cell = vec2i(floor(vec2f(lx,ly)));
    let f = fract(vec2f(lx,ly));
    let upper = f.x+f.y>1.;
    let keys = array(cell+select(vec2i(0),vec2i(1),upper),cell+vec2i(1,0),cell+vec2i(0,1));
    let weights = vec3f(abs(1.-f.x-f.y),select(f.x,1.-f.y,upper),select(f.y,1.-f.x,upper));
    var t: ContinuumTexel;
    for (var i = 0u; i < 3u; i++) {
        let k = keys[i];
        let h = bark_event(k,count,seed ^ 0x6e11bc11u);
        let origin = vec2f(stride*(f32(k.x)+.5*f32(k.y)),.8660254038*f32(k.y));
        let shift = vec2f(vec2u(h & 65535u,h >> 16u))/65536.;
        let m = continuum_sample_trilinear(bank,uv-origin+shift,lod,gain);
        t.pigment_phase += weights[i]*m.pigment_phase;
        t.slope_height_r4 += weights[i]*m.slope_height_r4;
        t.second_mask += weights[i]*m.second_mask;
    }
    return t;
}

fn continuum_bark_surface(chart: BarkChart, fp: MaterialFootprint,
                            state: ContinuumState, growth: vec3f) -> BarkSurface {
    let seed = state.seed;
    let period = chart.circumference_m;
    var uv = chart.uv;
    // Keep the open chart exactly in place without forming a zero
    // divisor in the cylindrical wrap calculation.
    let wrap_m = period + f32(period == 0.);
    uv.x -= period*floor(uv.x/wrap_m+.5);
    let f = bark_furrows(uv,period,fp.width_m,seed,growth.x);
    let wound = bark_wound(uv,period,fp.width_m,seed,growth.z);
    let phase = 6.2831853*f32(seed & 255u)/256.;
    let a = 9.666439*uv.y+phase;
    let b = 16.981582*uv.y-.65*phase;
    let shear = .012*sin(a)+.0048*sin(b);
    // det(J)=1, |J[1].x| <= .198 radians of slope (< tan 12 deg).
    let k = .11599727*cos(a)+.08151159*cos(b);
    let metric = mat2x2f(vec2f(chart.u_per_m,0),vec2f(0,1));
    let j = mat2x2f(vec2f(1,0),vec2f(k,1)) * metric;
    let warped = uv+vec2f(shear,0);
    let to_chart = transpose(chart.frame_ws);
    let dx = j*(to_chart*fp.dx_m).xy;
    let dy = j*(to_chart*fp.dy_m).xy;
    let major = continuum_major_axis(dot(dx,dx),dot(dx,dy),dot(dy,dy));
    let scales = bark_scales(warped,period,major,seed);
    let opening = max(max(f.opening,wound.opening),.86*scales.opening);
    let shoulder = max(f.shoulder,wound.shoulder);
    let wet = max(max(f.damp,wound.damp),.62*scales.damp);
    let pitch = bitcast<f32>(state.pitch0_bits);
    let span = 256.*pitch;
    let lod = log2(max(1.,major/pitch));
    let gain = bitcast<f32>(state.gain_bits);
    let rind = bark_donor(0u,warped/span,period/span,lod,gain,seed);
    var t = rind;
    let bast = smoothstep(.17,.79,opening);
    if bast > 0. {
        t = continuum_mix(rind,bark_donor(1u,warped/span,period/span,lod,gain,seed),bast);
    }
    // Patchy low flanks supply moisture; small colonies survive only where
    // the axial fissure or lifted transverse lip shields them from abrasion.
    let catchment = bark_field(warped,period,vec2f(.087,.158),seed ^ 0x147dbbc3u).x;
    let spores = bark_field(warped,period,vec2f(.0046,.0078),seed ^ 0xbc84f59du);
    let spore_keep = continuum_band_gain(major,75.,220.);
    let colony = smoothstep(.55,.77,catchment+.38*(spores.x-.5)*spore_keep
        -.065*sin(14.7*warped.y+phase));
    let shelter = saturate(.29*shoulder+.55*opening+.72*wet)*(1.-.66*scales.shoulder);
    let moss = saturate(1.57*growth.y*colony*shelter);
    // Sun-bleached grey-brown rind catches on the curls. The inner bast is
    // warmer, and the floor of a closed fissure sits near umber-charcoal.
    // A weathered lip breaks into smaller chips across its dry face.
    // Broad faces retain some granular relief after the bast mips soften.
    let chip = saturate((spores.x-.27)/.47);
    let flake = chip*chip*(3.-2.*chip);
    let flake_keep = 1.-smoothstep(.00112,.0036,major);
    let skin = .00062*flake_keep*(.51+.49*scales.shoulder)*(1.-.57*wet);
    let skin_slope = skin*(6./.47)*chip*(1.-chip)*spores.yz;
    let flakes = (flake-.5)*flake_keep*(.22+.12*scales.shoulder);
    let rind_exposure = saturate(.27+.64*scales.shoulder+.28*shoulder+flakes);
    let rind_tint = mix(vec3f(.275,.206,.145),vec3f(.329,.288,.226),catchment);
    var mean = mix(vec3f(.118,.072,.043),rind_tint,rind_exposure);
    mean = mix(mean,vec3f(.044,.028,.022),.92*opening);
    mean = mix(mean,vec3f(.105,.124,.044),moss);
    mean *= 1.-.20*wet;
    // Deposit stores the bast fibres' raw slope products alongside the
    // signed slope. Mip reduction folds that lost detail into roughness.
    t.slope_height_r4.w = mix(t.slope_height_r4.w,.78,moss);
    let m = continuum_reconstruct_moments(continuum_pullback(t,j));
    let slope = transpose(metric)*(f.slope+wound.slope)+m.mu+transpose(j)*(scales.slope+skin_slope);
    let normal = chart.frame_ws*normalize(vec3f(-slope,1.));
    let rough = clamp(continuum_fold_residual_variance(m.r_eff-.038*wet,.021*(1.-flake_keep*flake_keep)),.69,.96);
    let color = continuum_compose_albedo(mean,t.pigment_phase.rgb,1.,vec3f(0),0.);
    return BarkSurface(color,normal,rough,f.height+wound.height+scales.height+skin*flake+t.slope_height_r4.z);
}

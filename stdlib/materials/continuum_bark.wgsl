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
    if count == 0 { return i; }
    return ((i % count) + count) % count;
}
fn bark_columns(period: f32, pitch: f32) -> i32 {
    return select(0,max(1,i32(round(period/pitch))),period>0.);
}
fn bark_pitch(period: f32, count: i32, nominal: f32) -> f32 {
    return select(nominal,period/f32(max(1,count)),count>0);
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

fn bark_donor(bank: u32, uv: vec2f, world_tiles: f32, lod: f32, gain: f32, seed: u32) -> ContinuumTexel {
    if world_tiles == 0. { return continuum_sample_meso_tri(bank,uv,lod,gain,seed,0u,false); }
    // Close the lattice by an integer number of columns. Subtract each
    // vertex's physical origin from the donor phase, so both the hash and
    // sampled texels agree through 0/2pi without scaling the grain metric.
    let count = max(1,i32(round(world_tiles)));
    let stride = world_tiles/f32(count);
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
    if period>0. { uv.x -= period*floor(uv.x/period+.5); }
    let f = bark_furrows(uv,period,fp.width_m,seed,growth.x);
    let wound = bark_wound(uv,period,fp.width_m,seed,growth.z);
    let wet = max(f.damp,wound.damp);
    let opening = max(f.opening,wound.opening);
    let shoulder = max(f.shoulder,wound.shoulder);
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
    let minor = abs(dx.x*dy.y-dx.y*dy.x)/max(major,1e-20);
    let pitch = bitcast<f32>(state.pitch0_bits);
    let span = 256.*pitch;
    let lod = log2(max(1.,major/pitch));
    let gain = bitcast<f32>(state.gain_bits);
    let rind = bark_donor(0u,warped/span,period/span,lod,gain,seed);
    var t = rind;
    let bast = smoothstep(.14,.78,opening);
    if bast > 0. {
        t = continuum_mix(rind,bark_donor(1u,warped/span,period/span,lod,gain,seed),bast);
    }
    let m = continuum_reconstruct_moments(continuum_pullback(t,j));
    let moss = growth.y * wet * smoothstep(-.48,.71,sin(16.8*uv.y+phase)+.37*sin(61.4*uv.y-phase));
    let plates = clamp(t.second_mask.w,0.,1.);
    let cycle = 6.2831853 / bark_pitch(period,bark_columns(period,.078),.078);
    let v = warped.y;
    let packet = sin(cycle*warped.x + 1.81*sin(13.7*v+phase))
        + .62*sin((6.2831853/bark_pitch(period,bark_columns(period,.051),.051))*warped.x-1.7*sin(9.9*v));
    let weather = smoothstep(-.81,1.10,packet)*continuum_band_gain(major,11.,29.);
    let peel = clamp(.17+.49*shoulder+.36*weather+.26*plates,0.,1.);
    var mean = mix(vec3f(.086,.035,.013),vec3f(.251,.165,.099),peel);
    mean = mix(mean,vec3f(.047,.018,.007),.88*opening);
    mean = mix(mean,vec3f(.073,.101,.033),.97*moss);
    mean *= 1.-.31*wet;
    var relief = vec3f(0);
    var residual = 0.;
    for (var octave = 0u; octave < 2u; octave++) {
        let wave_m = select(.00112,.0036,octave==0u);
        if !continuum_band_active(minor,1./wave_m) { continue; }
        let frequency = 6.2831853/bark_pitch(period,bark_columns(period,wave_m),wave_m);
        let packet = 84.*v+phase+f32(octave)*.9;
        let bundle_rate = 6.2831853/bark_pitch(period,bark_columns(period,5.7*wave_m),5.7*wave_m);
        let bundle = bundle_rate*warped.x + .88*sin(packet);
        let a = frequency*warped.x+1.03*sin(bundle)+.27*sin(182.*v-phase);
        let ridge = .5+.5*cos(a);
        let ridges = ridge*ridge*ridge;
        let grad = vec2f(frequency+1.03*cos(bundle)*bundle_rate,
            1.03*cos(bundle)*.88*84.*cos(packet)+.27*182.*cos(182.*v-phase));
        let keep = continuum_band_gain(minor,1./wave_m,1.44/wave_m);
        let scale = keep*select(.000068,.000165,octave==0u)*(.58+.42*bast);
        relief += scale*vec3f(ridges,-1.5*ridge*ridge*sin(a)*grad);
        residual += keep*(ridges-.3125)*.16;
    }
    // Exfoliating scales survive primarily on dry crowns.
    let keep = continuum_band_gain(minor,620.,1700.);
    if keep > 0. {
        let frequency = 6.2831853/bark_pitch(period,bark_columns(period,.00176),.00176);
        let x = frequency*warped.x;
        let sheet = 2280.*v+1.2*sin(x);
        let chip = sin(sheet);
        let f = saturate((chip-.22)/.66);
        let step = f*f*(3.-2.*f);
        let jet = (6./.66)*f*(1.-f)*cos(sheet);
        let crust = keep*(.15+.85*plates)*(1.-.66*wet)*.000048;
        relief += crust*vec3f(step,1.2*cos(x)*jet*frequency,2280.*jet);
        residual += keep*.11*plates*step;
    }
    let slope = transpose(metric)*(f.slope+wound.slope)+m.mu+transpose(j)*relief.yz;
    let normal = chart.frame_ws*normalize(vec3f(-slope,1.));
    let lost = .022*(1.-continuum_band_gain(minor,277.,1400.));
    let rough = clamp(continuum_fold_residual_variance(m.r_eff-.115*wet,lost),.48,.96);
    let color = continuum_compose_albedo(mean,t.pigment_phase.rgb,1.,vec3f(residual),1.);
    return BarkSurface(color,normal,rough,f.height+wound.height+t.slope_height_r4.z+relief.x);
}

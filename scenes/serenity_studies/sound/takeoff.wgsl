{{LR}}
@group(1) @binding(0) var<storage,read> Response: array<vec4f>;
@group(1) @binding(1) var<storage,read> Join: array<vec4f>;
@group(2) @binding(0) var<storage,read_write> Kernel: array<vec4f>;
@group(2) @binding(1) var<storage,read_write> Drive: array<vec4f>;
@group(2) @binding(2) var<storage,read_write> Field: array<vec4f>;
@group(2) @binding(3) var<storage,read_write> Track: array<vec4f>;

const fs = 48000.;

// Filter the impulse once. By linearity every sample of the two
// performances then sees the same acoustic LR4 pair. Join rows contain
// measured arrival in samples, direct gain, common scale and crossover Hz.
@compute @workgroup_size(1)
fn crossover() {
    for (var ear = 0u; ear < 2u; ear++) {
        let j = Join[ear];
        let c = lr4_design(j.w, fs);
        var state = lr4_state_zero();
        // The probe responds to volume flux. A pressure-driven slug has
        // inertance (dQ/dt) and resistance. Its lag cancels the radiation
        // derivative at the join. The direct pressure ray needs only the
        // magnitude of this admittance at crossover.
        let a = 1. - exp(-2.*LR4_PI*90./fs);
        let y = a / length(vec2f(1.,0.) - (1.-a)*vec2f(cos(2.*LR4_PI*j.w/fs),sin(2.*LR4_PI*j.w/fs)));
        var flux = 0.;
        var gas = vec2f(0.);
        for (var i = 0u; i < arrayLength(&Kernel); i++) {
            let t = floor(j.x) - f32(i);
            let direct = lr4_catmull_rom(
                select(0.,1.,t==1.), select(0.,1.,t==0.),
                select(0.,1.,t== -1.), select(0.,1.,t== -2.), fract(j.x));
            let p = Response[i][ear] * (1. - smoothstep(1152.,1535.,f32(i)));
            flux += a*(p-flux);
            let lo = lr4_lowpass(flux, c, &state.lp1, &state.lp2);
            let hi = lr4_highpass(y * j.y * direct, c, &state.hp1, &state.hp2);
            gas += (1.-exp(-2.*LR4_PI*850./fs)) * (vec2f(lo,hi)-gas);
            Kernel[i][ear] = gas.x * j.z;
            Kernel[i][ear + 2u] = gas.y * j.z;
        }
    }
}

fn draw01(seed: u32) -> f32 {
    var x = seed;
    x = (x ^ (x >> 16u)) * 0x7feb352du;
    x = (x ^ (x >> 15u)) * 0x846ca68bu;
    return f32((x ^ (x >> 16u)) >> 8u) / 16777216.;
}

fn eddy(t: f32, seed: u32) -> f32 {
    let n = seed + u32(floor(t));
    return mix(draw01(n), draw01(n+1u), smoothstep(0.,1.,fract(t))) * 2. - 1.;
}

// Differenced eddies remove steady flow. Equal-shape octaves at twice
// the rate get 2^(-1/3) pressure, i.e. f^(-5/3) power per Hz.
fn jet(t: f32, seed: u32, scale: f32, count: u32) -> f32 {
    var p = 0.;
    var s = scale * t + 2.;
    var gain = 1.;
    for (var k = 0u; k < count; k++) {
        let a = seed + 97133u * k;
        p += gain * (eddy(s,a) - eddy(s-.83,a));
        gain *= .7937005;
        s *= 2.;
    }
    return p;
}

// Positive compression followed by negative rarefaction. No oscillators.
fn front(age: f32, attack: f32, width: f32) -> f32 {
    let x = max(0.,age-attack)/width;
    return smoothstep(0.,attack,age) * (1.-x) * exp(-x);
}

// A 0.5 ms Bernoulli clock with jittered births and heavy-tailed strengths.
// Sum live shocks at the sample, including births in earlier clock cells.
fn crackle(t: f32, seed: u32) -> f32 {
    let tick = u32(t*2000.);
    var p = 0.;
    for (var k = 0u; k < 22u; k++) {
        let n = tick-k;
        let s = seed + n*5u;
        if draw01(s) < .118 {
            let age = t - (f32(n) + draw01(s+1u))*.0005;
            let u = draw01(s+2u);
            p += (.25 + 1.9*u*u*u) * front(age, .00009+.00015*draw01(s+3u),
                                            .00048+.00078*draw01(s+4u));
        }
    }
    return p;
}

@compute @workgroup_size(64)
fn plume(@builtin(global_invocation_id) id: vec3u) {
    let t = f32(id.x)/fs;
    let age = t-.2;
    let blast = .25*front(age+.032,.001,.009)
              + front(age,.00038,.012) + .5*front(age-.115,.00076,.016)
              + .32*front(age-.31,.0013,.022);
    let thrust = smoothstep(-.032,.018,age);
    let gust = 1. + .29*eddy(7.*t,131u) + .16*eddy(19.*t,984u);
    let drive = thrust * gust;
    let core = jet(t, 4101u, 104., 3u);
    let shear = jet(t, 4203u, 740., 5u);
    let nozzle = 2.5*blast + drive*(.83*core + .19*shear + .52*crackle(t,4301u));
    // The expansion leaves turbulent gas at the ignition site. Independent
    // parcels keep radiating as the nozzle recedes. Separate shear layers
    // share the pressure of the largest eddies across the aperture.
    let wake = drive * exp(-.48*max(age-.23,0.));
    let sub = jet(t, 82771u, 109., 2u);
    let body = jet(t, 69170u, 395., 3u);
    let edge = vec2f(jet(t, 247u, 505., 3u),jet(t, 624u, 505., 3u));
    let snaps = vec2f(crackle(t,81413u),crackle(t,18413u));
    // Small shear eddies lose coherence before the large ones. The
    // opening shock briefly exposes the very fine scales at the rim.
    let spray = vec2f(jet(t,7743u,4450.,3u),jet(t,6832u,4450.,3u));
    let tear = (.235*exp(-1.2*max(age,0.)) + .34*abs(blast))*spray;
    let gas = wake * (sub + .59*body + .295*edge + tear + .54*snaps*exp(-1.25*max(age,0.)));
    Drive[id.x] = vec4f(nozzle,gas,blast);
}

@compute @workgroup_size(64)
fn radiate(@builtin(global_invocation_id) id: vec3u) {
    var p = vec4f(0.);
    for (var k = 0u; k < min(id.x+1u,arrayLength(&Kernel)); k++) {
        let d = Drive[id.x-k];
        let h = Kernel[k];
        p += d.xxyz * (h.xyxy + h.zwzw);
    }
    Field[id.x] = p;
}

// Film clock relative to 12.8 s. Solve arrival = emission + excess
// distance/c. Static port-to-mic flight is already in the measured IR.
// Recession makes this map monotone even after launch exceeds Mach 1.
fn travel(t: f32) -> f32 {
    let l = max(t-.16,0.);
    return l*l*(9.+52.*l*l*l);
}

@compute @workgroup_size(64)
fn receive(@builtin(global_invocation_id) id: vec3u) {
    let t = f32(id.x)/fs;
    var moving = vec2f(0.);
    for (var ear = 0u; ear < 2u; ear++) {
        let mic = select(vec2f(0.,28.), vec2f(20.,21.), ear==1u)*.013;
        let r = length(mic);
        var a = 0.;
        var b = t;
        for (var k = 0; k < 24; k++) {
            let q = .5*(a+b);
            let d = length(mic + vec2f(0.,travel(q)));
            if q+(d-r)/343. < t { a = q; } else { b = q; }
        }
        let pos = a*fs;
        let i = u32(pos);
        let d = length(mic + vec2f(0.,travel(a)));
        moving[ear] = r/d * lr4_catmull_rom(Field[max(i,1u)-1u][ear],Field[i][ear],
            Field[i+1u][ear],Field[i+2u][ear],fract(pos));
    }
    let p = (moving + Field[id.x].zw) * (1.-smoothstep(2.85,4.98,t));
    // Linked soft knee preserves the probe ratio during overpressure spikes.
    let peak = max(abs(p.x),abs(p.y));
    let excess = max(peak-1.55,0.);
    // Retain a finite slope so that quantization cannot turn an
    // extended bass crest into a plateau near the ceiling.
    let gain = 1. - .87*(excess-.85*tanh(excess/.85))/max(peak,.001);
    Track[id.x] = vec4f(p*gain,moving);
}

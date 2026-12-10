{{CORE}}
@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }
fn pulse_random(k: u32) -> f32 { return f32(continuum_hash(k) >> 8u)/16777216.; }

// One donor is 256 mm wide. Wrap event displacements, so both height and its
// derivatives match at the tile edges. All event envelopes die before ±128 mm.
fn donor_height(p: vec2f, bank: u32, seed: u32) -> vec2f {
    var h = 0.;
    var broken = 0.;
    let count = select(12u,29u,bank == 1u);
    for (var i=0u; i<count; i++) {
        let k = seed + i*11u;
        let center = vec2f(pulse_random(k),pulse_random(k+1u));
        let q = (fract(p/.256-center+.5)-.5)*.256;
        if bank == 0u {
            let front = q.x + 4.5*q.y*q.y;
            let pulse = .016*pulse_random(k+2u) + .49*length(q-vec2f(-.025,.064));
            let envelope = (1.-smoothstep(.037,.111,abs(q.y))) * smoothstep(-.08,-.012,q.x)
                         * (1.-smoothstep(.076,.11,q.x));
            let x = (front-pulse)/(.002+.0016*pulse_random(k+3u));
            h += envelope * .00056 * exp(-x*x);
        } else {
            let u = q.x + (.28-pulse_random(k+2u)*.65)*q.y;
            let span = .006+.027*pulse_random(k+3u);
            let t = u/span+.5;
            let flank = q.y/(.002+span*.11);
            let shell = max(0.,1.-abs(flank+.25*t)-max(0.,.9*t));
            let wedge = shell*smoothstep(0.,.12,t)*(1.-smoothstep(.60,1.,t));
            h += .0012*wedge;
            broken = max(broken,wedge);
        }
    }
    if bank == 0u {
        h += .000026*sin(6.283185*(p.y*4.+p.x)/.256 + .8*sin(6.283185*p.x/.256));
    }
    return vec2f(h,broken);
}
@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                         @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let input = {{INPUTS}}();
    for (var i=id.x; i<131072u; i+=groups.x*64u) {
        let bank = i >> 16u;
        let p = (vec2f(f32(i&255u),f32((i>>8u)&255u))+.5)*.001;
        let k = continuum_hash(input.seed+bank);
        let v = donor_height(p,bank,k);
        let e = vec2f(.0005,0);
        let s = vec2f(donor_height(p+e,bank,k).x-donor_height(p-e,bank,k).x,
                      donor_height(p+e.yx,bank,k).x-donor_height(p-e.yx,bank,k).x)*1000.;
        let row = ContinuumTexel(vec4f(vec3f(.34*v.y),v.y),vec4f(s,v.x,0),
                                  vec4f(s.x*s.x,s.x*s.y,s.y*s.y,v.y));
        ContinuumBank[continuum_level_offset(bank,0u)+(i&65535u)] = continuum_pack_texel(row,.5);
    }
}

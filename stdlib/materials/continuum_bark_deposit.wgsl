{{CORE}}
@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }

fn bark_lamination(uv: vec2f, count: vec2i, seed: u32) -> vec3f {
    let z = uv*vec2f(count);
    var lamina = vec3f(0);
    for (var side = -1; side <= 1; side++) {
        let x = i32(floor(z.x))+side;
        let strip = continuum_hash((u32(x) & u32(count.x-1)) ^ seed);
        let y = z.y+f32(strip & 255u)/256.;
        let row = i32(floor(y));
        let r = unpack4x8unorm(continuum_hash(strip ^ (u32(row) & u32(count.y-1))));
        let t = fract(y)-.5;
        // Stagger and curl the individual splinters; every dry fibre ends
        // in its own axial station with a short taper and a chipped side.
        let d = z.x-f32(x)-.5-.71*(r.x-.5)-.64*(r.w-.5)*t-.57*(t*t-.09);
        let width = mix(.17,.63,r.y);
        let u = d/width;
        let end = mix(.34,.49,r.z);
        let y_fade = saturate((abs(t)-.20)/(end-.20));
        let x_fade = saturate((abs(u)-.06)/.94);
        let tip = 1.-y_fade*y_fade*(3.-2.*y_fade);
        let cross_section = 1.-x_fade*x_fade*(3.-2.*x_fade);
        let across = -6.*x_fade*(1.-x_fade)*sign(u)/(.94*width);
        let along = -6.*y_fade*(1.-y_fade)*sign(t)/(end-.20);
        let crest = mix(.18,1.,r.w*r.w);
        lamina += crest*vec3f(tip*cross_section,tip*across*f32(count.x),
            (tip*across*(-.64*(r.w-.5)-1.14*t)+along*cross_section)*f32(count.y));
    }
    return lamina;
}

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                        @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let gain = bitcast<f32>(inputs.gain_bits);
    for (var i = id.x; i < 131072u; i += groups.x * 64u) {
        let bank = i >> 16u;
        let cell = i & 65535u;
        let uv = (vec2f(vec2u(cell & 255u, cell >> 8u))+.5)/256.;
        // The 40 mm donor holds weathered crust and split bast from about
        // 0.5 to 3 mm. The finer layer interrupts the wider axial splinters.
        let rind = bark_lamination(uv,vec2i(16,16),inputs.seed);
        let bast = bark_lamination(uv,vec2i(32,16),inputs.seed ^ 0xad90177du);
        let fine = bark_lamination(uv,vec2i(64,32),inputs.seed ^ 0xc4bcc39cu);
        let weights = select(vec3f(.00033,.00024,.000088),vec3f(.00017,.00032,.000108),bank==1u);
        let height_jet = weights.x*rind + weights.y*bast + weights.z*fine;
        let slope = height_jet.yz/(256.*bitcast<f32>(inputs.pitch0_bits));
        // Dry exposed splinters are pale, with cinnamon grit between them.
        let tint = .38*(rind.x-.15) - .37*(bast.x-.15) + .33*(fine.x-.15);
        let pigment = vec3f(.88,1.,1.14)*tint;
        let rough = clamp(select(.81,.76,bank==1u)+.12*rind.x-.058*bast.x,.72,.92);
        let t = ContinuumTexel(vec4f(pigment,saturate(bast.x)),vec4f(slope,height_jet.x,pow(rough,4.)),
            vec4f(slope.x*slope.x,slope.x*slope.y,slope.y*slope.y,saturate(rind.x)));
        ContinuumBank[continuum_level_offset(bank,0u) + cell] = continuum_pack_texel(t,gain);
    }
}

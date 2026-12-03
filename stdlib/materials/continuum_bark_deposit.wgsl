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
        let d = z.x-f32(x)-.5-.62*(r.x-.5)-.38*(r.w-.5)*t-.33*(t*t-.09);
        let width = mix(.105,.32,r.y);
        let tip = 1.-smoothstep(.17,mix(.36,.49,r.z),abs(t));
        let u = d/width;
        let crown = tip*exp(-u*u);
        let jet = -2.*u*crown/width;
        let k = select(0.,-sign(t)*6.*saturate((abs(t)-.17)/(mix(.36,.49,r.z)-.17))
            *(1.-saturate((abs(t)-.17)/(mix(.36,.49,r.z)-.17)))/(mix(.36,.49,r.z)-.17),tip>0.);
        lamina += vec3f(crown, jet*f32(count.x), (jet*(-.38*(r.w-.5)-.66*t)+k*exp(-u*u))*f32(count.y));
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
        let rind = bark_lamination(uv,vec2i(8,2),inputs.seed);
        let bast = bark_lamination(uv,vec2i(32,4),inputs.seed ^ 0xad90177du);
        let fine = bark_lamination(uv,vec2i(32,8),inputs.seed ^ 0xc4bcc39cu);
        let weights = select(vec3f(.00093,.00032,.00012),vec3f(.00025,.00058,.00029),bank==1u);
        let height_jet = weights.x*rind + weights.y*bast + weights.z*fine;
        let slope = height_jet.yz/(256.*bitcast<f32>(inputs.pitch0_bits));
        let tint = .32*(rind.x-.26) - .24*(bast.x-.24) + .21*(fine.x-.24);
        let pigment = vec3f(.86,1.,1.14)*tint;
        let rough = clamp(select(.78,.69,bank==1u)+.11*rind.x-.08*bast.x,.42,.92);
        let t = ContinuumTexel(vec4f(pigment,saturate(bast.x)),vec4f(slope,height_jet.x,pow(rough,4.)),
            vec4f(slope.x*slope.x,slope.x*slope.y,slope.y*slope.y,saturate(rind.x)));
        ContinuumBank[continuum_level_offset(bank,0u) + cell] = continuum_pack_texel(t,gain);
    }
}

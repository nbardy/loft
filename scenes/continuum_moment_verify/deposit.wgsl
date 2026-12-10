{{CORE}}
@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
@group(1) @binding(2) var<storage,read_write> VerifyWords: array<u32>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                         @builtin(num_workgroups) groups: vec3u) {
    // Count actual deposit executions separately from the publisher's counter.
    if ContinuumStatus[0].dirty == 0u { return; }
    if id.x == 0u { VerifyWords[0] += 1u; }
    let inputs = {{INPUTS}}();
    let gain = bitcast<f32>(inputs.gain_bits);
    let slopes = array(vec2f(0.6,0),vec2f(-0.6,0),vec2f(0,0.6),vec2f(0,-0.6));
    for (var i = id.x; i < 131072u; i += groups.x * 64u) {
        let bank = i >> 16u;
        let quadrant = ((i >> 7u) & 1u) + 2u * ((i >> 15u) & 1u);
        var s = slopes[quadrant];
        if bank == 1u { s = select(vec2f(0),vec2f(0.3,-0.2),inputs.p0 != 0u); }
        let q = f32(quadrant);
        // Deliberately different signed pigment, height and mask values expose
        // channel swaps and byte offsets independently of the slope tests.
        let bytes = vec3f(68.0+40.0*q, 158.0-20.0*q, 128);
        let t = ContinuumTexel(vec4f((bytes-128.0)*(gain/127.0), (60.0+40.0*q)/255.0),
            vec4f(s, q-1.5, 0.0016), vec4f(s.x*s.x, s.x*s.y, s.y*s.y, q/4.0));
        ContinuumBank[continuum_level_offset(bank,0u) + (i & 65535u)] = continuum_pack_texel(t,gain);
    }
}

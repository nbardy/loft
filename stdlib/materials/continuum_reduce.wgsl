{{CORE}}
@group(1) @binding(0) var<storage, read_write> {{BANK}}: array<ContinuumRow>;
@group(1) @binding(1) var<storage, read_write> {{STATE}}: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return {{BANK}}[index]; }

// Inputs are immutable for the ordered frame submission. Compare the actual
// words, including recipe revision in the last ABI word, without a hash collision.
@compute @workgroup_size(1) fn classify_dirty() {
    let old = {{STATE}}[0];
    let next = {{INPUTS}}();
    let changed = old.ready == 0u || old.seed != next.seed || old.pad != next.pad
        || any(vec4u(old.p0, old.p1, old.p2, old.p3) != vec4u(next.p0, next.p1, next.p2, next.p3))
        || any(vec3u(old.gain_bits, old.pitch0_bits, old.pitch1_bits)
            != vec3u(next.gain_bits, next.pitch0_bits, next.pitch1_bits));
    {{STATE}}[0].dirty = u32(changed);
}

@compute @workgroup_size(64) fn reduce_mip(@builtin(global_invocation_id) id: vec3u,
                                            @builtin(num_workgroups) groups: vec3u) {
    if {{STATE}}[0].dirty == 0u { return; }
    let dst = u32({{MIP}});
    let side = continuum_level_dim(dst);
    let count = side * side;
    let gain = bitcast<f32>({{INPUTS}}().gain_bits);
    for (var i = id.x; i < 2u * count; i += groups.x * 64u) {
        let bank = i / count;
        let cell = i % count;
        let src = continuum_level_offset(bank, dst - 1u) + 2u * (cell % side) + 4u * side * (cell / side);
        let a = continuum_unpack_texel(continuum_load(src), gain);
        let b = continuum_unpack_texel(continuum_load(src + 1u), gain);
        let c = continuum_unpack_texel(continuum_load(src + 2u*side), gain);
        let d = continuum_unpack_texel(continuum_load(src + 2u*side + 1u), gain);
        let mean = ContinuumTexel(0.25*(a.pigment_phase+b.pigment_phase+c.pigment_phase+d.pigment_phase),
            0.25*(a.slope_height_r4+b.slope_height_r4+c.slope_height_r4+d.slope_height_r4),
            0.25*(a.second_mask+b.second_mask+c.second_mask+d.second_mask));
        {{BANK}}[continuum_level_offset(bank, dst) + cell] = continuum_pack_texel(mean, gain);
    }
}

@compute @workgroup_size(1) fn publish_ready() {
    let old = {{STATE}}[0];
    if old.dirty == 0u { return; }
    var next = {{INPUTS}}();
    next.ready = 1u;
    next.dirty = 0u;
    next.generation = old.generation + 1u;
    {{STATE}}[0] = next;
}

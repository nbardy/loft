{{CORE}}
@group(1) @binding(0) var<storage,read> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
@group(1) @binding(2) var<storage,read_write> {{OUT_WORDS}}: array<u32>;
@group(1) @binding(3) var<storage,read> {{IN_WORDS}}: array<u32>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }
fn record(i: u32, x: f32) { {{OUT_WORDS}}[i] = bitcast<u32>(x); }
fn measure_terminal(bank: u32, first: u32) {
    let m = continuum_reconstruct_moments(continuum_sample_mip(bank, vec2f(-1.25,0.1), 8u, 0.5));
    record(first, m.mu.x); record(first+1u, m.mu.y);
    record(first+2u, m.covariance.x); record(first+3u, m.covariance.y); record(first+4u, m.covariance.z);
    record(first+5u, m.r_eff);
    record(first+6u, m.normal_ts.x); record(first+7u, m.normal_ts.y); record(first+8u, m.normal_ts.z);
}
@compute @workgroup_size(1) fn measure() {
    let header = ContinuumStatus[0];
    {{OUT_WORDS}}[1] = header.generation;
    {{OUT_WORDS}}[2] = header.dirty;
    {{OUT_WORDS}}[3] = header.ready;
    measure_terminal(0u, 4u);
    measure_terminal(1u, 13u);
    let axes = array(vec3f(1,0,0),vec3f(-1,0,0),vec3f(0,1,0),vec3f(0,-1,0),
                     vec3f(0,0,1),vec3f(0,0,-1),normalize(vec3f(1)));
    for (var i = 0u; i < 7u; i++) {
        let n = axes[i];
        let fp = continuum_fp_from_cone(0.003, n, normalize(vec3f(3,2,1)));
        let t = continuum_tri_sample_meso(1u,vec3f(-0.3,0.1,0.8),n,fp,0.002,0.5,37u,3u,false,true);
        let shaded = continuum_surface_frame(n) * continuum_reconstruct_moments(t).normal_ts;
        record(22u+i, dot(shaded,n));
    }

    // Each boundary straddles exactly four different base quadrants through mip 7.
    // Off-center weights distinguish periodic neighbors from a clamped edge.
    var wrap_error = 0.0;
    for (var mip = 0u; mip <= 8u; mip++) {
        let uv = vec2f(-0.125,-0.25) / f32(continuum_level_dim(mip));
        let s = continuum_sample_mip(0u,uv,mip,0.5).slope_height_r4.xy;
        let expect = select(vec2f(-0.0625,-0.1875)*0.60009765625,vec2f(0),mip==8u);
        wrap_error = max(wrap_error, length(s-expect));
    }
    record(29u,wrap_error);
    let frac = continuum_sample_trilinear(0u,vec2f(0.25),7.5,0.5);
    record(30u, frac.slope_height_r4.x);
    record(31u, frac.second_mask.z);
    let t = continuum_sample_mip(0u,vec2f(0),8u,0.5);
    for (var i = 0u; i < 4u; i++) { record(32u+i,t.pigment_phase[i]); }
    record(36u,t.slope_height_r4.z); record(37u,t.second_mask.w);
    let n = normalize(vec3f(2,-1,3));
    let frame_ts = continuum_surface_frame(n);
    let primary = continuum_fp_from_grad(frame_ts[0]*0.001,(frame_ts[0]+frame_ts[1])*0.001,n);
    let width = continuum_advance_cone(0.003,0.5,0.021,0.2);
    let bounce = continuum_fp_from_cone(width,n,frame_ts[0]);
    record(38u,primary.width_m); record(39u,primary.min_axis_m);
    record(40u,bounce.width_m); record(41u,bounce.min_axis_m);
    let tilted = continuum_tri_sample_meso(1u,vec3f(-0.31,0.29,0.83),n,bounce,0.002,0.5,37u,3u,false,false);
    record(42u,tilted.slope_height_r4.x); record(43u,tilted.slope_height_r4.y);
    for (var i = 0u; i < 3u; i++) { record(44u+i,tilted.second_mask[i]); }
    let rotated = continuum_sample_meso_tri(1u,vec2f(0),2.5,0.5,37u,3u,true);
    record(47u,rotated.slope_height_r4.x); record(48u,rotated.slope_height_r4.y);
    for (var i = 0u; i < 3u; i++) { record(49u+i,rotated.second_mask[i]); }
    {{OUT_WORDS}}[52] = arrayLength(&ContinuumBank);
    var sentinel_mask = 0u;
    for (var i = 1u; i <= 8u; i++) {
        if continuum_load(continuum_level_offset(1u,i)).w0 == 0xdeadbeefu { sentinel_mask |= 1u << (i-1u); }
    }
    {{OUT_WORDS}}[53] = sentinel_mask;
    {{OUT_WORDS}}[54] = header.pad;
    {{OUT_WORDS}}[55] = header.p0;
    record(56u,continuum_band_gain(0.001,1000,2000));
    record(57u,continuum_band_gain(0.001,500,1000));
    record(58u,continuum_band_gain(0.001,750,750));
    record(59u,continuum_fold_residual_variance(0.2,0.36));
    let south = normalize(vec3f(0.001,0,-1));
    record(60u,dot(south,continuum_rnm(south,vec3f(0,0,1))));
    record(61u,continuum_fast_far_brdf(vec3f(0,0,1),vec3f(0,0,1),vec3f(0.25),0.5,vec3f(0.04)).x);
    {{OUT_WORDS}}[62] = header.seed;
    // Read the deposited and repeatedly reduced words without unpacking them:
    // the host verifies lane order and binary16 bytes with an independent codec.
    let raw = continuum_load(continuum_level_offset(1u,0u) + 128u);
    {{OUT_WORDS}}[63] = raw.w0; {{OUT_WORDS}}[64] = raw.w1; {{OUT_WORDS}}[65] = raw.w2;
    {{OUT_WORDS}}[66] = raw.w3; {{OUT_WORDS}}[67] = raw.w4;
    {{OUT_WORDS}}[68] = continuum_load(87380u).w3;
    {{OUT_WORDS}}[69] = continuum_pack_half2(vec2f(-1.0/16777216.0, 1.0+0.5/1024.0));
    {{OUT_WORDS}}[70] = continuum_pack_half2(vec2f(3.0/33554432.0, 1.0+1.5/1024.0));
    {{OUT_WORDS}}[71] = 0x31415926u;
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(f32((i<<1u)&2u)*2.0-1.0, f32(i&2u)*2.0-1.0, 0, 1);
}
// The server exposes PNG readback. Black and white transmit exact f32/u32 bits
// through the sRGB swapchain without depending on byte rounding or gamma.
@fragment fn show_word(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let word = {{IN_WORDS}}[u32(pixel.y)];
    let bit = (word >> (u32(pixel.x) & 31u)) & 1u;
    return vec4f(vec3f(f32(bit)),1);
}

{{CORE}}
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{STUDY}}
{{OBSERVATION_TYPE}}
{{OBSERVER}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) gid: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let state = {{INPUTS}}();
    let bank = u32({{BANK}});
    let pitch = bitcast<f32>(select(state.pitch0_bits,state.pitch1_bits,bank==1u));
    let gain = bitcast<f32>(state.gain_bits);
    let uv = (vec2f(vec2u(gid.x & 255u,gid.x >> 8u))+.5)/256.;
    // Sample the fine inset on a sound section. A 26 mm tile clipped
    // across the original central granite ledge would replicate its lip
    // as short diagonal scars on every intact slab.
    let pos = (uv-.5)*(256.*pitch)+select(vec2f(0),study_fine_origin(),bank==0u);
    // A bark inset stores the signed error of the broad reconstruction.
    // Unbroken granite stores absolute mineral observations instead: its
    // only broad landmark has finite support and is never tiled.
    let s = {{SAMPLE}}(pos,pitch,u32(bitcast<f32>(state.p1)));
    var t = study_linear(s);
    if bank == 0u && u32({{SUBTRACT_BROAD}})!=0u {
        let broad_uv = .5+pos/(256.*bitcast<f32>(state.pitch1_bits));
        let broad = continuum_sample_mip(1u,broad_uv,0u,gain);
        t.pigment_phase -= vec4f(broad.pigment_phase.rgb,0);
        t.slope_height_r4 -= broad.slope_height_r4;
        let delta = t.slope_height_r4.xy;
        t.second_mask = vec4f(delta.xxy*delta.xyy,s.phase.y);
    }
    ContinuumBank[continuum_level_offset(bank,0u)+gid.x] = continuum_pack_texel(t,gain);
}

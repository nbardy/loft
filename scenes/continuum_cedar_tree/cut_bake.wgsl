{{NOISE}}
{{CHART}}
{{PATTERN}}

@group(1) @binding(0) var<storage,read_write> CedarCuts: array<CedarCutRow>;
@group(1) @binding(1) var<storage,read> CedarCutStamp: array<CedarCutState>;

@compute @workgroup_size(8,8) fn deposit(@builtin(global_invocation_id) local: vec3u) {
    let state = CedarCutStamp[0];
    if state.dirty==0u { return; }
    let row = local.y+u32({{BAND}})*256u;
    let turn = f32(local.x)/f32(CUT_RES);
    let y = CUT_Y0+CUT_SPAN_Y*f32(row)/f32(CUT_RES-1u);
    var depth = vec4f(0);
    for (var j=0u;j<3u;j++) {
        let period = TURN*CHART_RADII[j];
        depth[j] = cedar_cut_pattern(vec2f(turn*period,y),period,state.seed+151u*j);
    }
    CedarCuts[row*CUT_RES+local.x] = CedarCutRow(depth);
}

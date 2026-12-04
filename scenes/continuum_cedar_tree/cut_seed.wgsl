{{CHART}}
@group(1) @binding(0) var<storage,read_write> CedarCutStamp: array<CedarCutState>;

@compute @workgroup_size(1) fn classify() {
    let seed = u32(round({{CONTROLS}}().z));
    // Seeds are positive; a zero-initialized table always bakes on first use.
    CedarCutStamp[0] = CedarCutState(seed,u32(seed!=CedarCutStamp[0].seed));
}

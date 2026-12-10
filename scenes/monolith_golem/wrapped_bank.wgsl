// One selected recipe occupies both donors. Every part and bounce reads that same bank.
@group(1) @binding(7) var<storage,read> ContinuumBank: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{STUDY}}
{{OBSERVATION_TYPE}}
{{OBSERVATION}}
{{WRAPPED}}

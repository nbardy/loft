{{NOISE}}
{{LEAVES}}
{{LITTER}}
{{PROTOTYPES}}

struct SampleRow { p: vec4f, n: vec4f }
@group(1) @binding(0) var<storage, read_write> PrototypeSamples: array<SampleRow>;

fn store_sample(i: u32, s: LeafPoint) {
    PrototypeSamples[i] = SampleRow(vec4f(s.p, 1), vec4f(s.n, 0));
}

@compute @workgroup_size(1)
fn sample_prototypes() {
    let seed = 41u;
    let corner = vec2f(1, 1);
    store_sample(0u, LeafPoint({{FERN_SPINE}}(seed, .5), vec3f(0)));
    store_sample(1u, {{FERN_RACHIS}}(seed, vec2f(.25, .5)));
    store_sample(2u, {{FERN_PINNA}}(seed, 12u, vec2f(.75, .5)));
    store_sample(3u, {{ALDER_SHOOT}}(seed, 98u, corner));
    store_sample(4u, {{CEDAR_BOUGH}}(seed, 37u, corner));
    let moss_quads = {{MOSS_COUNT}}(2u, seed);
    store_sample(5u, {{MOSS_COLONY}}(2u, seed, moss_quads - 1u, corner));
    for (var kind = 0u; kind < 5u; kind++) {
        let quads = {{LITTER_COUNT}}(kind);
        store_sample(6u + kind, {{LITTER_ELEMENT}}(kind, seed, quads - 1u, corner));
    }

    let a = {{QUAD_BOUNDS}}({{CEDAR_BOUGH}}(seed, 37u, vec2f(0, 0)).p,
                            {{CEDAR_BOUGH}}(seed, 37u, vec2f(1, 0)).p,
                            {{CEDAR_BOUGH}}(seed, 37u, corner).p,
                            {{CEDAR_BOUGH}}(seed, 37u, vec2f(0, 1)).p);
    let b = {{QUAD_BOUNDS}}({{CEDAR_BOUGH}}(seed, 38u, vec2f(0, 0)).p,
                            {{CEDAR_BOUGH}}(seed, 38u, vec2f(1, 0)).p,
                            {{CEDAR_BOUGH}}(seed, 38u, corner).p,
                            {{CEDAR_BOUGH}}(seed, 38u, vec2f(0, 1)).p);
    let parent = {{BLAS_UNION}}(a, b);
    store_sample(11u, LeafPoint(parent.lo, vec3f(0)));
    store_sample(12u, LeafPoint(parent.hi, vec3f(0)));
}

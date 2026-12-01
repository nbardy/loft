// Include value3.wgsl. Sample a repeat-wrapped exemplar at p + offset for
// each global tile vertex, in order (0,0),(1,0),(0,1),(1,1). For textures,
// sample with the unshifted coordinate derivatives (textureSampleGrad).
fn untile_offset(vertex: vec2i) -> vec2f {
    return vec2f(lattice(vec3i(vertex,71)),lattice(vec3i(vertex,131)));
}
fn untile_weights(p: vec2f) -> vec4f {
    let t = fract(p);
    let w = t*t*(3.0-2.0*t);
    return vec4f(1.0-w.x,w.x,1.0-w.x,w.x)*vec4f(1.0-w.y,1.0-w.y,w.y,w.y);
}
// Heitz–Neyret operator on standard-normal samples. For an arbitrary
// histogram use z = Phi_inverse(F(sample)), then F_inverse(Phi(result)).
// Independent samples with the same variance retain it at any set of weights.
fn hp_blend(gaussian: vec4f, weights: vec4f) -> f32 {
    return dot(gaussian,weights)*inverseSqrt(dot(weights,weights));
}

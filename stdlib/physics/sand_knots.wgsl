// Three signed fractions share an integer range in metres. At 32 m
// each coordinate rounds by at most 0.49 mm. The final halfword is
// the range, so a long throw never wraps at a fixed distance.
fn pack_shift(p:vec3f)->vec2u {
    let r=max(1.,ceil(max(max(abs(p.x),abs(p.y)),abs(p.z))));
    return vec2u(pack2x16snorm(p.xy/r),pack2x16snorm(vec2f(p.z/r,0.))|(u32(r)<<16u));
}
fn unpack_shift(pair:vec2u)->vec3f {
    return vec3f(unpack2x16snorm(pair.x),unpack2x16snorm(pair.y).x)*f32(pair.y>>16u);
}

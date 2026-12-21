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
// Store the full-step change h * delta_v, in metres, and the fraction
// at impact. At a 24 Hz step a 12-bit fraction rounds within 5.09 us.
fn pack_turn(d:vec3f,a:f32)->vec2u {
    let h=max(max(abs(d.x),abs(d.y)),abs(d.z));
    let power=u32(ceil(log2(max(1.,h))));
    let v=d/exp2(f32(power));
    let phase=u32(round(4095.*saturate(a)));
    return vec2u(pack2x16snorm(v.xy),pack2x16snorm(vec2f(v.z,0.))|(power<<16u)|(phase<<20u));
}
fn unpack_turn(pair:vec2u)->vec4f {
    let power=f32((pair.y>>16u)&15u);
    let d=vec3f(unpack2x16snorm(pair.x),unpack2x16snorm(pair.y).x)*exp2(power);
    return vec4f(d,f32(pair.y>>20u)/4095.);
}
fn shifted_path(p:vec3f,q:vec3f,turn:vec4f,u:f32)->vec3f {
    // A secant pays out some impulse before the collision. Remove
    // that triangular error with exact agreement at both endpoints.
    return mix(p,q,u)-turn.xyz*min(u*(1.-turn.w),turn.w*(1.-u));
}

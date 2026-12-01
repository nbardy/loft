// Requires grad_deriv.wgsl. Four normalized, rotated octaves per field.
// q and r are signed displacement vectors in the input coordinate system.
struct NoiseWarp { value: f32, q: vec2f, r: vec2f }
alias loft_type_NoiseWarp = NoiseWarp;
fn warp_octaves(p: vec2f) -> f32 {
    var x = p;
    var sum = 0.0;
    var amp = 8.0/15.0;
    for (var i=0; i<4; i++) {
        sum += amp*(2.0*noised2(x).x-1.0);
        x = 2.03*NOISE_ROT*x+vec2f(23.71,7.39);
        amp *= 0.5;
    }
    return sum;
}
fn domain_warp2(p: vec2f, strength: f32) -> NoiseWarp {
    let q = vec2f(warp_octaves(p),warp_octaves(p+vec2f(18.2,6.7)));
    let b = NOISE_ROT*(p+strength*q);
    let r = transpose(NOISE_ROT)*vec2f(warp_octaves(b+vec2f(3.1,17.9)),warp_octaves(b+vec2f(9.7,4.6)));
    return NoiseWarp(warp_octaves(p+strength*r),q,r);
}

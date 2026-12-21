// Split at a binary fraction before multiplying by 24. An almost
// simultaneous release and tick may be only a few microseconds apart.
// Subtracting nearly equal world times corrupts the first segment.
fn release_phase(t:f32)->vec2f {
    let block=floor(8.*t);
    let u=24.*(t-.125*block);
    return vec2f(3.*block+floor(u),fract(u));
}

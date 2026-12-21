// Padded cloth in rest metres. Tension falls to zero loft at the seam.
// clearance is the signed in-surface distance to the nearest binding.
fn quilt_relief(uv:vec2f,spacing:vec2f,clearance:f32,loft:f32)->f32 {
    let wave=abs(sin(3.14159265*uv/spacing));
    let cushion=sqrt(.026+wave.x*wave.y)-.161245;
    let stitch=1.-smoothstep(0.,.28,min(wave.x,wave.y));
    return loft*smoothstep(.0,.036,clearance)*(cushion-.16*stitch);
}

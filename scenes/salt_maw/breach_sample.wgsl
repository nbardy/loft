// Local cover and the angular discharge follow the same simulation
// clock as the coarse packet budget. A zero ghost layer preserves the
// finite-volume integral after bilinear interpolation at the boundary.
fn cover_sample(p:vec2f,sec:f32)->vec4f {
    let q=(p-vec2f(-27.,0.))/.72+vec2f(31.5,23.5);
    if any(q<=vec2f(-1.)) || any(q>=vec2f(64,48)) {return vec4f(0.);}
    let grid=vec2i(floor(q));
    let t=clamp(sec*24.,0.,144.);
    let base=min(143u,u32(t));
    var sum=vec4f(0.);
    for(var i=0u;i<4u;i++){
        let shift=vec2i(i32(i&1u),i32(i>>1u));
        let cell=grid+shift;
        if any(cell<vec2i(0)) || any(cell>=vec2i(64,48)) {continue;}
        let a=select(1.-fract(q),fract(q),shift==vec2i(1));
        let j=base*3072u+u32(cell.x+64*cell.y);
        sum+=a.x*a.y*mix(Breach[j],Breach[j+3072u],t-f32(base));
    }
    return sum;
}

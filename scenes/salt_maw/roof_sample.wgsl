// Breach.x counts only material. The top also spans any air below a
// falling slab. Sample both on the same grid with the same ghost cells.
fn roof_height(p:vec2f,sec:f32)->f32 {
    let q=(p-vec2f(-27.,0.))/.72+vec2f(31.5,23.5);
    if any(q<=vec2f(-1.)) || any(q>=vec2f(64,48)) {return 0.;}
    let grid=vec2i(floor(q));
    let t=clamp(sec*24.,0.,144.);
    let base=min(143u,u32(t));
    var sum=0.;
    for(var i=0u;i<4u;i++){
        let shift=vec2i(i32(i&1u),i32(i>>1u));
        let cell=grid+shift;
        if any(cell<vec2i(0)) || any(cell>=vec2i(64,48)) {continue;}
        let a=select(1.-fract(q),fract(q),shift==vec2i(1));
        let j=base*3072u+u32(cell.x+64*cell.y);
        let before=Roof[j].y+Support[j].x;
        let after=Roof[j+3072u].y+Support[j+3072u].x;
        sum+=a.x*a.y*mix(before,after,t-f32(base));
    }
    return sum;
}

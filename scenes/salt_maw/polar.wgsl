// The last 428032 pairs follow the near leg in a cylindrical chart.
// Each bitwise-wrapped pair of meridians shares one atlas address.
fn polar(p:vec3f)->vec2f {
    let v=p.xz-BITE;
    return vec2f(128.*fract(atan2(v.y,v.x+.000001)/6.28318530718),2.*(p.y+8.)-.5);
}
fn radius_slot(cell:vec2i,j:u32)->u32 {
    let x=u32(cell.x+128)&127u;
    return 1400832u+2816u*j+64u*u32(cell.y)+(x>>1u);
}

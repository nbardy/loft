{{BURROW_ENTRY}}
fn approach_frame(q:f32,index:u32)->BurrowFrame {
    let bend=smoothstep(7.,29.,{{PROPORTIONS}}().y)/22.;
    return burrow_entry(q,index,vec3f(0,1,0),bend);
}

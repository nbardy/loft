// The transport operator and its optical tracers use exactly the same
// undirected edges. A tongue makes a smaller contact than a full arch.
fn pressure_offset(j:u32,arch:bool)->vec2i {
    let n=select(2,4,arch);
    let d=select(2,3,arch);
    return array(vec2i(-n,0),vec2i(n,0),vec2i(0,-n),vec2i(0,n),
        vec2i(-d,-d),vec2i(d,-d),vec2i(-d,d),vec2i(d,d))[j];
}

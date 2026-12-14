// Browser entry for the same flight module. One fragment per pixel, no
// multisampling. The next pair reads only its own lane of the preceding
// render pass. A 256 x 32 scratch tile bounds memory independently of film size.
struct PairRecord { state:FilmProgress, stars:vec4f }
@group(2) @binding(0) var<storage,read_write> pairs:array<PairRecord>;
struct PairVertex {
    @builtin(position) position:vec4f,
    @location(0) @interpolate(flat) pair:u32,
}
@vertex fn pairScreen(@builtin(vertex_index) i:u32,@builtin(instance_index) pair:u32)->PairVertex {
    let xy=array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
    return PairVertex(vec4f(xy[i],0,1),pair);
}
@fragment fn pairFilm(v:PairVertex)->@location(0) vec4f {
    let key=(u32(v.position.x)&255u)+256u*(u32(v.position.y)&31u);
    if v.pair>0u {
        exposure=pairs[key].state;
        if exposure.complete!=0u {discard;}
        starSum=pairs[key].stars;
    }
    let color=expose(v.position,2*i32(v.pair+1u));
    pairs[key]=PairRecord(exposure,starSum);
    return color;
}

// The bed may receive light from any patch. Dispatch after the whole light table
// has been published, not from the workgroup producing the same numbered row.
@compute @workgroup_size(64) fn bathymetry(@builtin(global_invocation_id) g:vec3u){
    if CreekBed[g.x].valid.w!=0. {return;}
    for(var i=g.x;i<arrayLength(&CreekBed);i+=16384u){
        let uv=(vec2f(f32(i%256u),f32(i/256u))+.5)/vec2f(BATHYMETRY);
        let p=probe_site(uv);
        var h=trace_forest(p,-UP,5.,false,true);
        var point=p-UP*h.t;
        if h.id==EMPTY {
            // The coarse bank can expose water inside a fine soil triangle.
            // Recover its upper surface instead of leaving a black shoreline.
            h=trace_forest(p,UP,1.,false,true);
            point=p+UP*h.t;
        }
        if h.id==EMPTY {
            CreekBed[i]=BedSample(vec4f(0),vec4f(0,0,0,1));
            continue;
        }
        // The spherical gather already includes contact occlusion from cobbles.
        let col=lit_hit(h,point,UP);
        CreekBed[i]=BedSample(vec4f(col,min(point.y,p.y-.018)),vec4f(1,0,0,1));
    }
}

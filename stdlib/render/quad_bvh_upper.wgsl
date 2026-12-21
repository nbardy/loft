{{COMMON}}
@compute @workgroup_size(128) fn reduce_roots(@builtin(local_invocation_index) lane:u32){
    let blocks=u32({{BLOCKS}});
    let enabled={{CONTROLS}}().x>0.;
    if lane==0u {QuadBvh[0]=vec4u(select(0u,1u,enabled),0u,0u,0u);}
    if !enabled {return;}
    for(var span=blocks/2u;span>0u;span/=2u){
        for(var k=lane;k<span;k+=128u){merge_tiles(span+k);}
        storageBarrier();
    }
}

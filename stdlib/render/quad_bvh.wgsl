{{COMMON}}
{{GEOMETRY}}
fn write_tile(index:u32,leaves:u32,variant:f32) {
    let node=leaves+index;
    let tile=quad_tile(index,variant);
    if tile.y==0u {empty_tile(node);return;}
    var points:array<vec4u,9>;
    var lo=vec3f(1.e30);
    var hi=-lo;
    for(var j=0u;j<9u;j++){
        let id=tile.x+j%3u+tile.y*(j/3u);
        let p=quad_vertex(id);
        lo=min(lo,p);
        hi=max(hi,p);
        points[j]=vec4u(bitcast<vec3u>(p),id);
    }
    let first=4u*leaves+24u*index;
    for(var j=0u;j<4u;j++){
        let i=j%2u+3u*(j/2u);
        let t=first+6u*j;
        QuadBvh[t]=points[i];
        QuadBvh[t+1u]=points[i+1u];
        QuadBvh[t+2u]=points[i+3u];
        QuadBvh[t+3u]=points[i+1u];
        QuadBvh[t+4u]=points[i+4u];
        QuadBvh[t+5u]=points[i+3u];
    }
    let margin=max(vec3f(.0001),max(abs(lo),abs(hi))*1.e-6);
    bound_pair(node,lo-margin,QUAD_LEAF|first,hi+margin,8u);
}
@compute @workgroup_size(64) fn collect(@builtin(local_invocation_index) lane:u32,@builtin(workgroup_id) group:vec3u){
    let ctl={{CONTROLS}}();
    if ctl.x<=0. {return;}
    let blocks=u32({{BLOCKS}});
    write_tile(64u*group.x+lane,64u*blocks,ctl.y);
    for(var span=32u;span>0u;span/=2u){
        storageBarrier();
        if lane<span {merge_tiles((blocks+group.x)*span+lane);}
    }
}

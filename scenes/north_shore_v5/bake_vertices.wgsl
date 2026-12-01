@compute @workgroup_size(64) fn store_vertices(@builtin(global_invocation_id) g:vec3u){
    if RasterReady[0]!=0u {return;}
    for(var i=g.x;i<arrayLength(&RasterVertices);i+=32768u){
        let index=i/4u;
        if index>=OFFSETS[18] && index<OFFSETS[18]+SPRAY_CARDS {continue;}
        let v=mesh_vertex(index,i%4u);
        RasterVertices[i]=RasterVertex(v.p,v.id,normal_pack(v.n),pack2x16unorm(v.uv),pack4x8unorm(vec4f(v.light,0)),v.m);
    }
}
@compute @workgroup_size(1) fn seal_vertices(){RasterReady[0]=1u;}

@compute @workgroup_size(64) fn store_vertices(@builtin(global_invocation_id) g:vec3u){
    if RasterReady[0]!=0u {return;}
    for(var i=g.x;i<arrayLength(&RasterVertices);i+=32768u){
        let index=i/4u;
        if index>=OFFSETS[18] && index<OFFSETS[18]+SPRAY_CARDS {continue;}
        let v=mesh_vertex(index,i%4u);
        let sources=pack4x8unorm(vec4f(v.sources,0,0));
        RasterVertices[i]=RasterVertex(v.p,v.id,pack2x16snorm(oct_xy(v.n)),pack2x16unorm(v.uv),
            pack4x8unorm(v.sky),(v.m<<16u)|sources);
    }
}
@compute @workgroup_size(1) fn seal_vertices(){RasterReady[0]=1u;}

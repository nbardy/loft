struct Fields { albedo:vec4f,normal:vec4f }
@group(1) @binding(2) var AtlasAlbedoAO:texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var AtlasNormalRT:texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var<storage,read> BlockMeans:array<Fields>;
@group(1) @binding(5) var<storage,read> CraftReady:array<u32>;
fn store_level(p:vec2u,tile:u32,level:u32,f:Fields) {
    let at=vec2i(p+vec2u(1024u-2u*(512u>>level),512u*tile));
    textureStore(AtlasAlbedoAO,at,f.albedo);
    textureStore(AtlasNormalRT,at,f.normal);
}
@compute @workgroup_size(64) fn filter_coarse(@builtin(global_invocation_id) g:vec3u){
    if CraftReady[0]!=0u {return;}
    // Each invocation owns one destination cell in the six smallest levels.
    // All box filters use the unrounded 8x8 block means of the same fine field.
    let tile=g.x/1024u;let ij=vec2u(g.x%32u,(g.x/32u)%32u);
    for(var level=4u;level<=9u;level++){
        let count=512u>>level;if any(ij>=vec2u(count)) {break;}
        let width=1u<<(level-3u);let origin=ij*width;var f:Fields;
        for(var y=0u;y<width;y++){for(var x=0u;x<width;x++){
            let sample=BlockMeans[tile*4096u+(origin.y+y)*64u+origin.x+x];
            f.albedo+=sample.albedo;f.normal+=sample.normal;
        }}
        let inv=1./f32(width*width);store_level(ij,tile,level,Fields(f.albedo*inv,f.normal*inv));
    }
}

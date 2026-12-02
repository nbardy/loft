struct Fields { albedo:vec4f,normal:vec4f }
@group(1) @binding(0) var MicroJoinedColor:texture_2d<f32>;
@group(1) @binding(1) var MicroJoinedSlope:texture_2d<f32>;
@group(1) @binding(2) var MicroAlbedoAO:texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var MicroSlopeMoment:texture_storage_2d<rgba32float,write>;
@group(1) @binding(4) var<storage,read_write> {{BLOCK_OUT}}:array<Fields>;
@group(1) @binding(5) var<storage,read> MicroAtlasReady:array<u32>;
@group(1) @binding(6) var<storage,read> {{BLOCK_IN}}:array<Fields>;
var<workgroup> block:array<Fields,64>;
fn store_level(p:vec2u,tile:u32,level:u32,f:Fields) {
    let at=vec2i(p+vec2u(1024u-2u*(512u>>level),512u*tile));
    textureStore(MicroAlbedoAO,at,f.albedo);
    textureStore(MicroSlopeMoment,at,f.normal);
}
fn height(p:vec2i,base:vec2i)->f32 {
    return textureLoad(MicroJoinedColor,(p&vec2i(511))+base,0).a;
}
fn sky_view(p:vec2i,base:vec2i,h:f32)->f32 {
    var slope=vec4f(0);
    for(var i=0u;i<7u;i++){
        let r=1i<<i;let x=vec2i(r,0);let y=x.yx;
        let rim=vec4f(height(p+x,base),height(p-x,base),height(p+y,base),height(p-y,base));
        slope=max(slope,(rim-h)/f32(r));
    }
    // Integrate cosine-weighted sky above each directional horizon.
    return dot(vec4f(.25),1./(1.+slope*slope));
}
@compute @workgroup_size(64) fn filter_tiles(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32){
    if MicroAtlasReady[0]!=0u {return;}
    for(var i=g.x;i<16384u;i+=256u){
        let tile=i/4096u;let ij=vec2u(i%64u,(i/64u)%64u);
        let corner=vec2u(lane%8u,lane/8u);let xy=ij*8u+corner;
        let base=vec2i(0,i32(tile)*512);let at=vec2i(xy)+base;
        let color=textureLoad(MicroJoinedColor,at,0);
        let s=textureLoad(MicroJoinedSlope,at,0);
        // Lift each slope before any averaging. Opposite facets have zero mean
        // tilt but still broaden the lobe, including between adjacent mip levels.
        let f=Fields(vec4f(color.rgb,s.w*sky_view(vec2i(xy),base,color.a)),
                     vec4f(s.xy,s.z+.5*dot(s.xy,s.xy),color.a));
        block[lane]=f;store_level(xy,tile,0u,f);
        for(var level=1u;level<=3u;level++){
            workgroupBarrier();
            let size=1u<<level;let d=size/2u;
            if all((corner%size)==vec2u(0)) {
                let a=block[lane];let b=block[lane+d];let c=block[lane+8u*d];let e=block[lane+9u*d];
                let mean=Fields(.25*(a.albedo+b.albedo+c.albedo+e.albedo),.25*(a.normal+b.normal+c.normal+e.normal));
                block[lane]=mean;store_level(xy/size,tile,level,mean);
            }
        }
        if lane==0u { {{BLOCK_OUT}}[i]=block[0];}
        workgroupBarrier();
    }
}

@compute @workgroup_size(64) fn filter_coarse(@builtin(global_invocation_id) g:vec3u){
    if MicroAtlasReady[0]!=0u {return;}
    // Each invocation owns one destination cell in the six smallest levels.
    // All box filters use the unrounded 8x8 block means of the same fine field.
    let tile=g.x/1024u;let ij=vec2u(g.x%32u,(g.x/32u)%32u);
    for(var level=4u;level<=9u;level++){
        let count=512u>>level;if any(ij>=vec2u(count)) {break;}
        let width=1u<<(level-3u);let origin=ij*width;var f:Fields;
        for(var y=0u;y<width;y++){for(var x=0u;x<width;x++){
            let sample={{BLOCK_IN}}[tile*4096u+(origin.y+y)*64u+origin.x+x];
            f.albedo+=sample.albedo;f.normal+=sample.normal;
        }}
        let inv=1./f32(width*width);store_level(ij,tile,level,Fields(f.albedo*inv,f.normal*inv));
    }
}

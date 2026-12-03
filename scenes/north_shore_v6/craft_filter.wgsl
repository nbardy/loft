struct Fields { albedo:vec4f,normal:vec4f }
@group(1) @binding(0) var SurfaceColor:texture_2d<f32>;
@group(1) @binding(1) var SurfaceSlope:texture_2d<f32>;
@group(1) @binding(2) var AtlasAlbedoAO:texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var AtlasNormalRT:texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var<storage,read_write> BlockMeans:array<Fields>;
@group(1) @binding(5) var<storage,read> CraftReady:array<u32>;
var<workgroup> block:array<Fields,64>;
fn store_level(p:vec2u,tile:u32,level:u32,f:Fields) {
    let at=vec2i(p+vec2u(1024u-2u*(512u>>level),512u*tile));
    textureStore(AtlasAlbedoAO,at,f.albedo);
    textureStore(AtlasNormalRT,at,f.normal);
}
fn height(p:vec2i,base:vec2i)->f32 {
    return textureLoad(SurfaceColor,(p&vec2i(511))+base,0).a;
}
fn sky_view(p:vec2i,base:vec2i,h:f32)->f32 {
    var slope=vec4f(0);
    for(var i=0u;i<7u;i++){
        let r=1i<<i;let x=vec2i(r,0);let y=x.yx;
        let rim=vec4f(height(p+x,base),height(p-x,base),height(p+y,base),height(p-y,base));
        slope=max(slope,(rim-h)/(.5*f32(r)));
    }
    // Integrate cosine-weighted sky above each directional horizon.
    return dot(vec4f(.25),1./(1.+slope*slope));
}
@compute @workgroup_size(64) fn filter_tiles(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32){
    if CraftReady[0]!=0u {return;}
    for(var i=g.x;i<16384u;i+=256u){
        let tile=i/4096u;let ij=vec2u(i%64u,(i/64u)%64u);
        let corner=vec2u(lane%8u,lane/8u);let xy=ij*8u+corner;
        let base=vec2i(0,i32(tile)*512);let at=vec2i(xy)+base;
        let color=textureLoad(SurfaceColor,at,0);
        let f=Fields(vec4f(color.rgb,sky_view(vec2i(xy),base,color.a)),textureLoad(SurfaceSlope,at,0));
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
        if lane==0u {BlockMeans[i]=block[0];}
        workgroupBarrier();
    }
}

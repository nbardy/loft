{{CAMERA_STATE}}
@group(1) @binding(0) var TraceBatch:texture_2d<f32>;
@group(1) @binding(1) var<storage,read_write> Exposure:array<vec4f>;
@group(1) @binding(2) var<storage,read> ExposureCamera:array<FilmCamera>;
@group(1) @binding(3) var BatchAlbedo:texture_2d<f32>;
@group(1) @binding(4) var BatchGeometry:texture_2d<f32>;
@group(1) @binding(5) var<storage,read_write> AlbedoMoment:array<vec4f>;
@group(1) @binding(6) var<storage,read_write> NormalDepth:array<vec4f>;
@compute @workgroup_size(8,8) fn accumulate(@builtin(global_invocation_id) gid:vec3u){
    if any(gid.xy>=frame.size.xy){return;}
    let i=gid.y*frame.size.x+gid.x; let c=film_camera(); let old=ExposureCamera[0];
    let same=same_camera(old,c);
    let batch=textureLoad(TraceBatch,gid.xy,0);
    let total=select(vec4f(0),Exposure[i],same)+batch;
    let blend=batch.w/total.w;
    AlbedoMoment[i]=mix(AlbedoMoment[i],textureLoad(BatchAlbedo,gid.xy,0),blend);
    NormalDepth[i]=mix(NormalDepth[i],textureLoad(BatchGeometry,gid.xy,0),blend);
    Exposure[i]=total;
}

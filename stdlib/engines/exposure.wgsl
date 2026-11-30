{{CAMERA_STATE}}
@group(1) @binding(0) var TraceBatch:texture_2d<f32>;
@group(1) @binding(1) var<storage,read_write> Exposure:array<vec4f>;
@group(1) @binding(2) var<storage,read> ExposureCamera:array<FilmCamera>;
@compute @workgroup_size(8,8) fn accumulate(@builtin(global_invocation_id) gid:vec3u){
    if any(gid.xy>=frame.size.xy){return;}
    let i=gid.y*frame.size.x+gid.x; let c=film_camera(); let old=ExposureCamera[0];
    let same=same_camera(old,c);
    Exposure[i]=select(vec4f(0),Exposure[i],same)+textureLoad(TraceBatch,gid.xy,0);
}

{{TRANSPORT}}
{{CAMERA_STATE}}
@group(2) @binding(0) var<storage,read> Exposure:array<vec4f>;
@group(2) @binding(1) var<storage,read> ExposureCamera:array<FilmCamera>;
@group(2) @binding(2) var TraceBatch:texture_storage_2d<rgba16float,write>;
@group(2) @binding(3) var FilmGuide:texture_storage_2d<rgba16float,write>;
@compute @workgroup_size(8,8) fn path_sample(@builtin(global_invocation_id) gid:vec3u){
    if any(gid.xy>=frame.size.xy){return;}
    let camera=ExposureCamera[0];
    let same=same_camera(camera,film_camera());
    let offset=u32(select(0.0,Exposure[gid.y*frame.size.x+gid.x].w,same));
    let batch={{BATCH}}u*max(1u,frame.cold.w);
    var sum=vec3f(0);
    var guide=vec4f(1,1,1,100);
    for(var j=0u;j<batch;j++){
        guide=vec4f(1,1,1,100); // A lens ray escaping to the sky has no surface guide.
        sum+=march_path(gid.xy,offset+j,&guide);
    }
    textureStore(FilmGuide,gid.xy,guide);
    textureStore(TraceBatch,gid.xy,vec4f(sum,f32(batch)));
}

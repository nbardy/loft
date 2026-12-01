{{TRANSPORT}}
{{CAMERA_STATE}}
@group(2) @binding(0) var<storage,read> Exposure:array<vec4f>;
@group(2) @binding(1) var<storage,read> ExposureCamera:array<FilmCamera>;
@group(2) @binding(2) var TraceBatch:texture_storage_2d<rgba16float,write>;
@group(2) @binding(3) var BatchAlbedo:texture_storage_2d<rgba16float,write>;
@group(2) @binding(4) var BatchGeometry:texture_storage_2d<rgba16float,write>;
@compute @workgroup_size(8,8) fn path_sample(@builtin(global_invocation_id) gid:vec3u){
    if any(gid.xy>=frame.size.xy){return;}
    let camera=ExposureCamera[0];
    let same=same_camera(camera,film_camera());
    let offset=u32(select(0.0,Exposure[gid.y*frame.size.x+gid.x].w,same));
    let batch=u32({{BATCH}})*max(1u,frame.cold.w);
    var sum=vec3f(0);
    var rho=vec3f(0);var geometry=vec4f(0);var moment=0.0;
    for(var j=0u;j<batch;j++){
        var albedo=vec3f(1);var hit=vec4f(0,0,0,80);
        let L=march_path(gid.xy,offset+j,&albedo,&hit);
        let Y=dot(L,vec3f(.2126,.7152,.0722));
        sum+=L;rho+=albedo;geometry+=hit;moment+=Y*Y;
    }
    textureStore(BatchAlbedo,gid.xy,vec4f(rho,moment)/f32(batch));
    textureStore(BatchGeometry,gid.xy,geometry/f32(batch));
    textureStore(TraceBatch,gid.xy,vec4f(sum,f32(batch)));
}

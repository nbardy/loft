{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{BOTANY}}
{{LAYERS}}
{{VOLUME}}
{{SURFACE}}
{{OPTICS}}
{{ATMOSPHERE}}
{{RAYS}}
{{FLAME}}
{{SOBOL}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Habitat:array<EcoCell>;
{{BOUNCES}}
fn march_path(px:vec2u,idx:u32,albedo:ptr<function,vec3f>,guide:ptr<function,vec4f>)->vec3f {
    let key=hash_u(px.x+px.y*frame.size.x);
    let sub=vec2f(sobol(idx,0u,key),sobol(idx,1u,key));let dir=loft_ray(vec2f(px)+sub);
    let forward=loft_ray(vec2f(frame.size.xy)*.5);let right=normalize(cross(forward,vec3f(0,1,0)));let up=cross(right,forward);
    // 43 degrees on a 24 mm gate gives a 30.5 mm lens. The 24 mm entrance
    // pupil keeps the near boulder and fern in focus while separating the stand.
    let aperture=disk(vec2f(sobol(idx,2u,key),sobol(idx,3u,key)))*.012;
    var o=frame.eye.xyz+right*aperture.x+up*aperture.y;var d=normalize(frame.eye.xyz+dir*(5.42/dot(dir,forward))-o);
    return trace_radiance(o,d,idx,key,true,false,.79/f32(frame.size.y),albedo,guide);
}

{{CHART}}
struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct FirstField { sky:vec4f, body:vec4f, ground:vec4f }
struct Panel { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct LightPair { once:vec4f, twice:vec4f }
struct Lamp { source:vec4f, once:vec4f, twice:vec4f }
struct SurfaceLight { sky:vec4f, body:vec4f, ground:vec4f, second:vec4f, through:vec4f }
@group(1) @binding(0) var<storage,read_write> LampRead:array<Lamp>;
@group(1) @binding(1) var<storage,read_write> SurfaceMap:array<SurfaceLight>;
@group(1) @binding(2) var<storage,read> Panels:array<Panel>;
@group(1) @binding(3) var<storage,read> Irradiance:array<LightPair>;
@group(1) @binding(4) var<storage,read> VertexLamps:array<VertexLamp>;
@group(1) @binding(5) var<storage,read> Through:array<vec4f>;
@group(1) @binding(6) var<storage,read> MeshFirst:array<FirstField>;
@group(1) @binding(7) var<storage,read> MeshSecond:array<vec4f>;
@compute @workgroup_size(64) fn gather(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i<1920u {LampRead[i]=Lamp(Panels[i].source,Irradiance[i].once,Irradiance[i].twice);}
    if {{TRANSPORT}}().x<=0. || i>=200322u {return;}
    let c=chart_of(i);
    let p=VertexLamps[i];
    var sky=vec4f(0);
    var wall=vec4f(0);
    var sand=vec4f(0);
    var extra=vec4f(0);
    var thin=vec4f(0);
    var total=0.;
    for(var y=-1;y<=1;y++){
        for(var x=-1;x<=1;x++){
            let j=relative_to(c,x,y);
            let adj=VertexLamps[j];
            let delta=p.position.xyz-adj.position.xyz;
            let cosine=saturate(dot(p.axis.xyz,adj.axis.xyz));
            // Preserve rolled edges and disconnected teeth. Diffuse light
            // may move along a fold, but must not blur across the cleft.
            let w=exp(-.43*f32(x*x+y*y)-.51*dot(delta,delta))*cosine*cosine;
            let first=MeshFirst[j];
            sky+=w*first.sky;
            wall+=w*vec4f(first.body.rgb,adj.source.w);
            sand+=w*vec4f(first.ground.rgb,adj.albedo.w);
            extra+=w*MeshSecond[j];
            thin+=w*Through[j];
            total+=w;
        }
    }
    let inv=1./max(1.e-7,total);
    // Give direct visibility and through-light a smaller kernel so that
    // the few silhouettes thinner than the interval keep their contour.
    wall.w=mix(wall.w*inv,p.source.w,.46);
    sand.w=mix(sand.w*inv,p.albedo.w,.46);
    SurfaceMap[i]=SurfaceLight(sky*inv,vec4f(wall.rgb*inv,wall.w),vec4f(sand.rgb*inv,sand.w),
        extra*inv,mix(thin*inv,Through[i],.17));
}

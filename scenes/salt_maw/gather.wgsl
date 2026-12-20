{{CHART}}
struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct FirstField { sky:vec4f, body:vec4f, ground:vec4f }
struct SurfaceLight { sky:vec4f, body:vec4f, ground:vec4f, second:vec4f, through:vec4f, outgoing:vec4f }
@group(1) @binding(0) var<storage,read_write> SurfaceMap:array<SurfaceLight>;
@group(1) @binding(1) var<storage,read> VertexLamps:array<VertexLamp>;
@group(1) @binding(2) var<storage,read> Through:array<vec4f>;
@group(1) @binding(3) var<storage,read> MeshFirst:array<FirstField>;
@group(1) @binding(4) var<storage,read> MeshSecond:array<vec4f>;
@group(1) @binding(5) var<storage,read> SheetBlur:array<vec4f>;
@compute @workgroup_size(64) fn gather(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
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
    let b={{LIGHTING}}();
    let returns=(wall.rgb+sand.rgb)*saturate(b.w)+extra.rgb*saturate(b.w-1.);
    let arrival=sky.rgb*inv+b.z*returns*inv+vec3f(2.97,2.23,1.51)*sand.w;
    let passed=mix(thin*inv,Through[i],.17);
    var scatter=vec3f(1.41,.62,.312)*passed.rgb;
    if {{STAIN}}().w>0. && i>=416u*241u && i<560u*241u {
        let source=SheetBlur[(i/241u-416u)*240u+(i%241u)%240u];
        scatter+=vec3f(.74,.52,.31)*{{STAIN}}().w*source.xyz;
    }
    let radiance=p.albedo.xyz*arrival+scatter*{{FINISH}}().w;
    SurfaceMap[i]=SurfaceLight(sky*inv,vec4f(wall.rgb*inv,wall.w),vec4f(sand.rgb*inv,sand.w),
        extra*inv,passed,vec4f(radiance,1.));
}

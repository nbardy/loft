{{CHART}}
struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct FirstField { sky:vec4f, body:vec4f, ground:vec4f }
struct SurfaceLight { sky:vec4f, body:vec4f, ground:vec4f, second:vec4f, through:vec4f, outgoing:vec4f }
@group(1) @binding(0) var<storage,read_write> SurfaceMap:array<SurfaceLight>;
@group(1) @binding(2) var<storage,read> VertexLamps:array<VertexLamp>;
@group(1) @binding(3) var<storage,read> Through:array<vec4f>;
@group(1) @binding(4) var<storage,read> MeshFirst:array<FirstField>;
@group(1) @binding(5) var<storage,read> MeshSecond:array<vec4f>;
@group(1) @binding(6) var<storage,read> SheetBlur:array<vec4f>;
@group(1) @binding(7) var<storage,read> ArcExposure:array<vec4f>;
struct IrradianceSlope { x:vec4f, y:vec4f, z:vec4f }
@group(1) @binding(1) var<storage,read_write> BounceSlope:array<IrradianceSlope>;
@group(1) @binding(8) var<storage,read> MeshGradient:array<IrradianceSlope>;
// Carry available sunlight around a folded edge, including the parts
// facing away from the eye. Spacing varies with both roll and stretch.
fn margin_source(i:u32,clear_fraction:f32)->vec2f {
    let row=i/241u;
    let x=i%241u;
    if row<400u || row>=560u {return vec2f(0.);}
    if row<=416u {
        let centre=VertexLamps[408u*241u+x].position.xyz;
        var sum=0.;
        var span=0.;
        for(var r=396u;r<=420u;r+=2u){
            let j=r*241u+x;
            let a=VertexLamps[j-241u].position.xyz;
            let b=VertexLamps[j+241u].position.xyz;
            let node=VertexLamps[j];
            let w=distance(b,a);
            sum+=w*node.albedo.w*exp(-.86*distance(node.position.xyz,centre));
            span+=w;
        }
        return vec2f(sum/max(1.e-7,span));
    }
    // Pair the same rest station across the wall, including the
    // unequal steps on the two sides of the chart.
    let opposite=400.-1.0546875*f32(row-416u);
    let j=241u*u32(opposite)+x;
    let a=VertexLamps[j];
    let b=VertexLamps[j+241u];
    let mate=mix(a.position.xyz,b.position.xyz,fract(opposite));
    let d=distance(mate,VertexLamps[i].position.xyz);
    // The same incident light can pass through two different amounts
    // of backing. The clear path still has to cross the wet cover.
    let incoming=mix(a.albedo.w,b.albedo.w,fract(opposite));
    return incoming*exp(-.72*d*vec2f(1.,1.-clear_fraction));
}
@compute @workgroup_size(64) fn gather(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if {{TRANSPORT}}().x<=0. || i>=220826u {return;}
    if i>=200322u && VertexLamps[i].axis.w==0. {
        BounceSlope[i]=IrradianceSlope();
        SurfaceMap[i]=SurfaceLight(vec4f(0.),vec4f(0.),vec4f(0.),vec4f(0.),vec4f(0.),vec4f(0.));
        return;
    }
    let c=chart_of(i);
    let p=VertexLamps[i];
    var sky=vec4f(0);
    var wall=vec4f(0);
    var sand=vec4f(0);
    var extra=vec4f(0);
    var grad=mat3x3f();
    var thin=vec4f(0);
    var rim=0.;
    let lit_arc={{ARC_LAMP}}().x>0. && i<96400u;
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
            let dr=MeshGradient[j];
            grad+=mat3x3f(dr.x.xyz,dr.y.xyz,dr.z.xyz)*w;
            sky+=w*first.sky;
            wall+=w*vec4f(first.body.rgb,adj.source.w);
            sand+=w*vec4f(first.ground.rgb,adj.albedo.w);
            extra+=w*MeshSecond[j];
            thin+=w*Through[j];
            if lit_arc && j<96400u {rim+=w*ArcExposure[j].w;}
            total+=w;
        }
    }
    let inv=1./max(1.e-7,total);
    if lit_arc {
        // The arc contributes to diffuse sky light and the light returned
        // by a glossy reflection. Keep the measured sky opening intact.
        sky+=vec4f(3.62,1.04,.274,0.)*rim;
    }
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
    var across=vec2f(0.);
    let edge_light={{MARGINS}}();
    if any(edge_light.edges.xy>vec2f(0.)) || edge_light.cover.x>0. {
        across=margin_source(i,edge_light.cover.z);
    }
    // Keep the bounce RGB. The scene has no use for a second hit
    // count after filtering, so in SurfaceLight this lane carries
    // irradiance behind the wet cover (outgoing.w has the full wall).
    BounceSlope[i]=IrradianceSlope(vec4f(grad[0]*inv,0.),vec4f(grad[1]*inv,0.),vec4f(grad[2]*inv,0.));
    SurfaceMap[i]=SurfaceLight(sky*inv,vec4f(wall.rgb*inv,wall.w),vec4f(sand.rgb*inv,sand.w),
        vec4f(extra.rgb*inv,across.y),passed,vec4f(radiance,across.x));
}

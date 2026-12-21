{{BASIS}}
{{TRACE}}
{{COMMON}}
@group(1) @binding(0) var<storage,read_write> MeshSecond:array<vec4f>;
@group(1) @binding(3) var<storage,read> MeshFirst:array<FirstField>;
fn reflected(i:u32)->vec3f {
    let first=MeshFirst[i];
    return (first.sky.rgb+first.body.rgb+first.ground.rgb)*VertexLamps[i].albedo.rgb;
}
@compute @workgroup_size(64) fn second(@builtin(global_invocation_id) id:vec3u) {
    let ctl={{CONTROLS}}();
    let i=id.x;
    if ctl.x<=0. || i>=arrayLength(&MeshSecond) {return;}
    let p=VertexLamps[i];
    let eps=p.axis.w;
    if eps<=0. || ctl.w<=1. {MeshSecond[i]=vec4f(0);return;}
    let basis=disk_frame(p.axis.xyz);
    let rot=phase_shift(i+0xbd1798u);
    let start=p.position.xyz+eps*p.axis.xyz;
    let count=max(1u,u32(round(ctl.y)));
    var sum=vec4f(0);
    for(var k=0u;k<count;k++){
        let d=cosine_sample(basis,rot,k,count);
        let h=intersectMesh(start,d,eps*.25,1.e8,false);
        if h.tri!=0u {
            let v=hit_vertices(h);
            let w=hit_weights(h);
            if emitting(v,w,d) {
                let light=reflected(v.x)*w.x+reflected(v.y)*w.y+reflected(v.z)*w.z;
                sum+=vec4f(light,1.);
            }
        }
    }
    MeshSecond[i]=sum/f32(count);
}

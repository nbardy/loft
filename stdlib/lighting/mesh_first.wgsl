{{BASIS}}
{{TRACE}}
{{COMMON}}
@group(1) @binding(0) var<storage,read_write> MeshFirst:array<FirstField>;
@compute @workgroup_size(64) fn first(@builtin(global_invocation_id) id:vec3u) {
    let ctl={{CONTROLS}}();
    let i=id.x;
    if ctl.x<=0. || i>=arrayLength(&MeshFirst) {return;}
    let p=VertexLamps[i];
    let eps=p.axis.w;
    if eps<=0. {MeshFirst[i]=FirstField(vec4f(0),vec4f(0),vec4f(0));return;}
    let basis=disk_frame(p.axis.xyz);
    let rot=phase_shift(i);
    let start=p.position.xyz+eps*p.axis.xyz;
    let count=max(1u,u32(round(ctl.y)));
    var sky=vec4f(0);
    var body=vec4f(0);
    var ground=vec4f(0);
    for(var k=0u;k<count;k++){
        let d=cosine_sample(basis,rot,k,count);
        let h=intersectMesh(start,d,eps*.25,1.e8,false);
        if h.tri==0u {
            sky+=vec4f({{SKY}}(d),1.);
        }else{
            let v=hit_vertices(h);
            let w=hit_weights(h);
            var e=vec3f(0);
            if emitting(v,w,d) {
                e=VertexLamps[v.x].source.rgb*w.x+VertexLamps[v.y].source.rgb*w.y+VertexLamps[v.z].source.rgb*w.z;
            }
            if VertexLamps[v.x].position.w>.5 {ground+=vec4f(e,1.);}
            else {body+=vec4f(e,1.);}
        }
    }
    let inv=1./f32(count);
    MeshFirst[i]=FirstField(sky*inv,body*inv,ground*inv);
}

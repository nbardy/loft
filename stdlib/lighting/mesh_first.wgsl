{{BASIS}}
{{TRACE}}
{{COMMON}}
@group(1) @binding(0) var<storage,read_write> MeshFirst:array<FirstField>;
struct IrradianceSlope { x:vec4f, y:vec4f, z:vec4f }
@group(1) @binding(1) var<storage,read_write> MeshGradient:array<IrradianceSlope>;
@compute @workgroup_size(64) fn first(@builtin(global_invocation_id) id:vec3u) {
    let ctl={{CONTROLS}}();
    let i=id.x;
    if ctl.x<=0. || i>=arrayLength(&MeshFirst) {return;}
    let p=VertexLamps[i];
    let eps=p.axis.w;
    if eps<=0. {
        MeshFirst[i]=FirstField(vec4f(0),vec4f(0),vec4f(0));
        MeshGradient[i]=IrradianceSlope();
        return;
    }
    let basis=disk_frame(p.axis.xyz);
    let rot=phase_shift(i);
    let start=p.position.xyz+eps*p.axis.xyz;
    let count=max(1u,u32(round(ctl.y)));
    var sky=vec4f(0);
    var body=vec4f(0);
    var ground=vec4f(0);
    var tilt=vec3f(0.);
    var slope=mat3x3f();
    for(var k=0u;k<count;k++){
        let d=cosine_sample(basis,rot,k,count);
        let h=intersectMesh(start,d,eps*.25,1.e8,false);
        var incident=vec3f(0.);
        if h.tri==0u {
            incident={{SKY}}(d);
            sky+=vec4f(incident,1.);
        }else{
            let v=hit_vertices(h);
            let w=hit_weights(h);
            var e=vec3f(0);
            if emitting(v,w,d) {
                e=VertexLamps[v.x].source.rgb*w.x+VertexLamps[v.y].source.rgb*w.y+VertexLamps[v.z].source.rgb*w.z;
            }
            if VertexLamps[v.x].position.w>.5 {ground+=vec4f(e,1.);}
            else {body+=vec4f(e,1.);}
            incident=e;
        }
        // d/dn integral L(w) (n.w)+ / pi dw. The horizon term is
        // zero. The cosine pdf cancels pi and leaves 1 / (n.w).
        // The midpoint spiral keeps n.w >= sqrt(.5/count).
        let axis=p.axis.xyz;
        let t=d/max(dot(d,axis),.0001)-axis;
        tilt+=t;
        slope+=mat3x3f(t.x*incident,t.y*incident,t.z*incident);
    }
    let inv=1./f32(count);
    MeshFirst[i]=FirstField(sky*inv,body*inv,ground*inv);
    // The finite spiral has a nonzero mean tangent. Subtract the
    // measured constant field so a uniform dome gives zero slope.
    let mean=(sky.rgb+ground.rgb+body.rgb)*inv;
    MeshGradient[i]=IrradianceSlope(vec4f((slope[0]-tilt.x*mean)*inv,0.),
        vec4f((slope[1]-tilt.y*mean)*inv,0.),vec4f((slope[2]-tilt.z*mean)*inv,0.));
}

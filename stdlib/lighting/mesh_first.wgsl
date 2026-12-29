{{BASIS}}
{{TRACE}}
{{COMMON}}
@group(1) @binding(0) var<storage,read_write> MeshFirst:array<FirstField>;
struct IrradianceSlope { x:vec4f, y:vec4f, z:vec4f }
@group(1) @binding(1) var<storage,read_write> MeshGradient:array<IrradianceSlope>;
// A fixed spiral undersamples the horizon. Correct its tangent weights
// so the response to any affine environment A+B.w is exactly (2/3)B_t.
// Fit once about +Z, then rotate the two weights with the sample spiral.
// The same rays still serve the original diffuse fields.
struct DiskFit { x:vec4f, y:vec4f }
var<workgroup> fit:DiskFit;
fn disk_fit(count:u32)->DiskFit {
    let inv=1./f32(count);
    var centre=vec3f(0.);
    var tilt=vec2f(0.);
    var moment=mat3x3f();
    var tangent=mat2x3f();
    for(var k=0u;k<count;k++) {
        let z=sqrt(1.-(f32(k)+.5)*inv);
        let d=disk_point(0.,k,z);
        let u=d.xy/z;
        centre+=d;
        tilt+=u;
        moment+=mat3x3f(d.x*d,d.y*d,d.z*d);
        tangent+=mat2x3f(u.x*d,u.y*d);
    }
    let mean=centre*inv;
    var x=vec3f(0.);
    var y=vec3f(0.);
    // With four rays an exact fit exists, but the variance at a hard
    // horizon is worse than the centred estimate. Keep the latter.
    if count>=6u {
        let s=moment-mat3x3f(centre.x*mean,centre.y*mean,centre.z*mean);
        let cofactor=mat3x3f(cross(s[1],s[2]),cross(s[2],s[0]),cross(s[0],s[1]));
        let inverse=cofactor*(1./dot(s[0],cofactor[0]));
        let extent=f32(count)*(2./3.);
        x=inverse*(vec3f(extent,0.,0.)-tangent[0]+tilt.x*mean);
        y=inverse*(vec3f(0.,extent,0.)-tangent[1]+tilt.y*mean);
    }
    return DiskFit(vec4f(x,-dot(x,mean)-tilt.x*inv),vec4f(y,-dot(y,mean)-tilt.y*inv));
}

@compute @workgroup_size(64) fn first(@builtin(global_invocation_id) id:vec3u,
                                      @builtin(local_invocation_index) lane:u32) {
    let ctl={{CONTROLS}}();
    let count=max(1u,u32(round(ctl.y)));
    if lane==0u {fit=disk_fit(count);}
    let weights=workgroupUniformLoad(&fit);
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
    let x=cos(rot)*basis[0]+sin(rot)*basis[1];
    let y=cos(rot)*basis[1]-sin(rot)*basis[0];
    var sky=vec4f(0);
    var body=vec4f(0);
    var ground=vec4f(0);
    var reference=vec3f(0.);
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
        let q=vec4f(dot(d,x),dot(d,y),dot(d,p.axis.xyz),1.);
        let u=q.xy/max(.0001,q.z)+vec2f(dot(weights.x,q),dot(weights.y,q));
        let t=x*u.x+y*u.y;
        // These weights sum to zero. Remove the DC level explicitly
        // so a constant environment gives exactly zero even in fp32.
        if k==0u {reference=incident;}
        let change=incident-reference;
        slope+=mat3x3f(t.x*change,t.y*change,t.z*change);
    }
    let inv=1./f32(count);
    MeshFirst[i]=FirstField(sky*inv,body*inv,ground*inv);
    MeshGradient[i]=IrradianceSlope(vec4f(slope[0]*inv,0.),
        vec4f(slope[1]*inv,0.),vec4f(slope[2]*inv,0.));
}

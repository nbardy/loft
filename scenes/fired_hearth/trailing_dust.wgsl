@group(1) @binding(0) var<storage,read> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> WindTunnel:array<vec4f>;
{{WAKE_SAMPLE}}

// X runs away from the sun, Y points up, Z runs downwind from the
// line between the hind prints. The same shear sets the ground cut in the light pass.
fn windSpace(p:vec3f)->vec3f {
    let z=p.x/1.37;
    return vec3f((p.z+.35*z)/1.24,(p.y-.106*z)/1.13,z);
}

fn billowingDust(source:vec3f,ro:vec3f,rd:vec3f,l:vec3f,t:f32,cfg:vec4f)->vec3f {
    let depth=WindTunnel[0].z;
    if depth<=0. || inspectionMode()>.5 {return driftingDust(source,ro,rd,l,t,cfg);}
    // Replace the heavy bank on the downwind side. Leave air behind
    // the ring, the hands and the two wires.
    let distant=sandBanks(source,ro,rd,l,t,cfg,1.-.24*saturate(depth));
    let heel=legPose(false,0.,false).heel;
    let origin=windSpace(ro-vec3f(heel.x,.103,0.));
    let dir=windSpace(rd);
    let inv=select(vec3f(-1.),vec3f(1.),dir>=vec3f(0.))/max(abs(dir),vec3f(.000001));
    let lo=(vec3f(-5.,-5.,-.5)-origin)*inv;
    let hi=(vec3f(5.,5.,7.5)-origin)*inv;
    let near=min(lo,hi);
    let far=max(lo,hi);
    let start=max(0.,max(near.x,max(near.y,near.z)));
    // Stop the camera ray at the actual surface, including a raised
    // hoof. Dust behind a leg must never cross its outline.
    let end=min(t,min(far.x,min(far.y,far.z)));
    if end<=start {return distant;}
    let count=clamp(i32(ceil((end-start)*11.7)),1,160);
    let ds=(end-start)/f32(count);
    let forward=pow(saturate(dot(rd,l)),3.);
    let sun=vec3f(2.08,.921,.211)*(.53+.72*forward)*cfg.x;
    let sky=vec3f(.465,.38,.255);
    let bounce=vec3f(.619,.224,.055);
    var tr=1.;
    var light=vec3f(0.);
    for(var j=0;j<count;j++){
        let p=origin+(start+ds*(f32(j)+.5))*dir;
        let f=read_wake(p);
        if f.x<=.0003 {continue;}
        let gain=1.-exp(-1.23*depth*ds*f.x);
        light+=tr*gain*(sun*f.y+sky*f.z+bounce*f.w+vec3f(.148,.051,.011)*f.x)/f.x;
        tr*=1.-gain;
        if tr<.002 {break;}
    }
    return light+tr*distant;
}

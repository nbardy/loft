// Engine study fork of ../../../orbital_burn/fitted-quartz.wgsl: the bulb's radius and slope follow the shape (engineDelta, SHAPED from the block in gen/view.wgsl).
{{VIEW}}
@group(1) @binding(3) var<storage,read> Gas:array<vec4f>;
@group(3) @binding(0) var BulbLight:texture_2d<f32>;
{{GAS_SHADER}}

// The same pressure vessel as hvGap. Increasing t runs towards the nozzle.
fn profile(t:f32)->vec2f {
    let u=(t-1.354)/.845;
    let base=vec2f(.433-u*(.075+.264*u),(.075+.528*u)/.845);
    if SHAPED { let d=engineDelta(t); return vec2f(base.x+d.x,base.y-d.y); }
    return base;
}

// Sample outgoing radiance in the frame of the curved glass.
@fragment fn incident(@builtin(position) frag:vec4f)->@location(0) vec4f {
    camera();
    if noHull() || (channel>0 && channel<5) {return vec4f(0.);}
    if hangar {return vec4f(3.85,1.12,.19,1.);}
    for(var j=0u;j<16u;j++) {coals[j]=Gas[j];}
    let phi=6.283185307*(frag.x/128.-.5);
    let radial=vec2f(cos(phi),sin(phi));
    let t=1.354+.773*frag.y/48.;
    let shell=profile(t);
    let n=normalize(vec3f(radial,-shell.y));
    let u=vec3f(-radial.y,radial.x,0.);
    let v=cross(n,u);
    let start=vec3f(radial*shell.x,-t)-.005*n;
    var light=vec3f(0.);
    for(var i=0u;i<7u;i++) {
        let ray=exitRay(i);
        let gas=hotChamber(start,ray.z*n+ray.x*u+ray.y*v,instant);
        light+=ray.w*gas.rgb;
    }
    // Lighting trim relative to the old rig at the orbital bank.
    // One stop on the spill, the same gain on R, G and B. Keep the
    // on-camera exposure of the gas independent of that lighting trim.
    return vec4f((2.*.961)*light,1.);
}

// An exposed patch sees a broad part of the glass. Tabulate the average
// radiance at a representative receiving radius. Weight each conical band
// by its projected area / distance². The angular coordinate wraps at -pi.
@fragment fn broad(@builtin(position) frag:vec4f)->@location(0) vec4f {
    camera();
    if noHull() || (channel>0 && channel<5) {return vec4f(0.);}
    let r=.74;
    let z=1.354+.773*frag.y/24.;
    var sum=vec4f(0.);
    for(var j=0;j<16;j++){
        let t=1.354+.773*(f32(j)+.5)/16.;
        let b=profile(t);
        for(var k=-8;k<8;k++){
            let x=4*k+2;
            let c=cos(6.283185307*f32(x)/128.);
            let d2=r*r+b.x*b.x-2.*b.x*r*c+(t-z)*(t-z);
            // The normalized cosine and the sloping area factor cancel.
            let facing=max(0.,r*c-b.x-b.y*(t-z));
            let w=b.x*facing*inverseSqrt(d2)/d2;
            let index=vec2i((i32(frag.x*2.)+x)&127,3*j+1);
            sum+=w*textureLoad(BulbLight,index,0);
        }
    }
    return vec4f(sum.rgb/max(.0001,sum.a),1.);
}

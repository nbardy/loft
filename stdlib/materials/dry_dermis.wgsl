// Nearest two jittered nuclei in the deformed skin volume. The bisector
// distance controls both fissure occlusion and the slope of its banks.
fn cells(q:vec3f)->vec3f {
    let i=vec3i(floor(q));
    let f=fract(q);
    var a=10.; var b=10.; var seed=0.;
    for(var z=-1;z<=1;z++){
        for(var y=-1;y<=1;y++){
            for(var x=-1;x<=1;x++){
                let o=vec3i(x,y,z);
                let k=i+o;
                let h=bitcast<u32>(k.x)*0x8da6b343u ^ bitcast<u32>(k.y)*0xd8163841u ^ bitcast<u32>(k.z)*0xcb1ab31fu;
                let u=hash_u(h);
                let jitter=vec3f(vec3u(u,u>>10u,u>>20u)&vec3u(1023))*(.86/1023.)+.07;
                let d=vec3f(o)+jitter-f;
                let r=dot(d,d);
                if r<a {b=a;a=r;seed=rnd(u);} else {b=min(b,r);}
            }
        }
    }
    return vec3f(sqrt(b)-sqrt(a),sqrt(a),seed);
}
// Loss of slope detail broadens the lobe at the pixel scale.
fn dryLobe(roughness:f32,pitch:f32)->f32 {
    return 2./(pow(roughness,4.)+.093*smoothstep(.001,.006,pitch));
}
fn mudCoverage(clay:f32,gap:f32,grain:f32,pitch:f32)->f32 {
    let width=.054+min(.16,8.*pitch);
    return clay*smoothstep(.075-width,.075+width,gap+.075*(grain-.5));
}

// Tangent stretches are (major, minor, area, principal angle) from
// skin_deformation_strain. Return buckle strength and pore relief gain.
fn dermalResponse(stretch:vec4f,pocket:f32)->vec2f {
    let compression=1.-smoothstep(.73,1.,stretch.y);
    let taut=smoothstep(1.,1.32,stretch.x);
    return vec2f(saturate(.77*pocket+.64*compression)*(1.-.46*taut),
                 clamp(1./max(.5,stretch.z),.78,1.16)*(1.-.32*taut));
}
// Curved lamellae in a digit's growth chart. Filter before evaluating slopes.
fn keratinBands(height:f32,across:f32,drift:f32,pitch:f32)->vec2f {
    let arc=height+.017*across*across+.006*drift;
    let broad=sin(199.*arc+1.1*drift)*(1.-smoothstep(.007,.016,pitch));
    let fine=sin(612.*arc+2.7*drift)*(1.-smoothstep(.002,.005,pitch));
    return vec2f(.00049*broad+.00013*fine,.5+.27*broad+.13*fine);
}

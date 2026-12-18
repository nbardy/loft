// Camera study fork of ../../orbital_burn/bore-light.wgsl: the bore is lit until gates().w.
{{VIEW}}
@group(1) @binding(3) var<storage,read_write> Chamber:array<u32>;

// Dispatch 16 x 8 workgroups. The first 2048 x 512 words contain the
// manufactured finish. Only the trailing 128 x 64 light grid changes.
@compute @workgroup_size(8,8)
fn illuminate(@builtin(global_invocation_id) id:vec3u) {
    camera();
    if !flying || instant>=gates().w {return;}

    // Polar angles refer to the seat's fixed design eye even when the
    // lens has left the bore. Only the glossy response follows the lens.
    let a=f32(id.x)*6.28318530718/128.;
    let theta=f32(id.y)*8.*.00336;
    let radial=vec2f(cos(a),sin(a));
    var p=vec3f(.835*tan(theta)*radial,-1.355);
    var n=vec3f(0.,0.,-1.);
    if theta>atan(.434/.835) {
        p=vec3f(.434*radial,-2.19+.434/tan(theta));
        n=vec3f(-radial,0.);
    }
    let view=normalize(eye-p);
    let nv=saturate(dot(n,view));
    let reflection=2.*nv*n-view;
    let fresnel=.04+.96*pow(1.-nv,5.);
    var sum=vec2f(0.);
    let count=Vessel[0].draw.y;
    for(var j=0u;j<count;j++){
        let coal=Sprites[j].posGlow;
        let intensity=coal.w*(1.-Sprites[j].velocityEscape.w);
        if intensity<=0. {continue;}
        let delta=coal.xyz-p;
        let d2=dot(delta,delta);
        let l=delta*inverseSqrt(max(1.e-9,d2));
        // A finite .03 radius keeps near contacts bounded.
        let incident=intensity*max(0.,dot(n,l))/(d2+.0009);
        let lobe=1.+80.*max(0.,1.-dot(reflection,l));
        sum+=vec2f(incident,incident/(lobe*lobe));
    }
    let power=sum*vec2f(.00011,.0023*fresnel);
    Chamber[1048576u+id.y*128u+id.x]=pack2x16unorm(sqrt(power/(1.+power)));
}

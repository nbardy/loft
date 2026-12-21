{{NOISE_SRC}}
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

// Project only the visible interval of the ray, in unscaled rank metres.
fn glow(origin:vec3f,ray:vec3f,end:f32,r:f32)->f32 {
    let t=clamp(-dot(origin,ray),0.,end);
    let d=(origin+t*ray)/r;
    return exp(-dot(d,d));
}
@fragment fn air(@builtin(position) px:vec4f)->@location(0) vec4f {
    let base=textureLoad(hdr_tex,vec2i(px.xy),0);
    let settings={{CASTING}}();
    let rig={{FINISH}}();
    let solo=i32(round(settings.x));
    if {{NORMALS}}u==1u || (solo!=0 && solo!=7) {return base;}
    let hit=textureLoad(vis_tex,vec2i(px.xy),0).xy;
    let scale=select(1.,1.58,solo==7);
    let end=select(bitcast<f32>(hit.y),40.,hit.x==0xffffffffu)/scale;
    let yaw=select(-.27,0.,solo==7);
    let rot=mat3x3f(vec3f(cos(yaw),0,sin(yaw)),vec3f(0,1,0),vec3f(-sin(yaw),0,cos(yaw)));
    let axis=vec3f(cos(settings.y*.5235988),0,-sin(settings.y*.5235988));
    let eye=rot*(frame.eye.xyz-select(3.54*axis,vec3f(0),solo==7))/scale;
    let ray=rot*loft_ray(px.xy);
    let bowl=eye-vec3f(-.365,2.331,.186);
    let hand=eye-vec3f(.357,1.427,.32);
    let halo=glow(bowl-vec3f(.012,.104,0),ray,end,.183)+.64*glow(hand,ray,end,.107);
    var color=base.rgb+rig.y*vec3f(.56,.102,.009)*halo;
    let center=bowl-vec3f(0,.41,0);
    let t=-dot(center,ray);
    if length(center+t*ray)<.52 && t-.52<end {
        let start=max(.0,t-.52);
        let stepM=max(0.,min(end,t+.52)-start)/36.;
        var density=0.;
        for(var i=0;i<36;i++){
            let p=bowl+ray*(start+(f32(i)+.5)*stepM);
            let h=p.y;
            let drift=vec2f(.18*h+.063*sin(14.*h)+.017*sin(27.*h),.051*sin(9.*h));
            let u=p.xz-drift;
            let turb=vec2f(grain3(p*10.),grain3(p*13.+7.))-.5;
            let width=.035+.073*max(h,0.);
            let d=length(u+.137*turb)/width;
            let curl=length(u-.075*turb+vec2f(.042*cos(21.*h),.022))/(width*.42);
            let veil=smoothstep(.09,.24,h)*(1.-smoothstep(.4,.85,h));
            let wisps=smoothstep(.25,.78,grain3(p*vec3f(32.,12.,32.)+turb.x*2.));
            density+=stepM*veil*(exp(-d*d)*(.26+wisps)+.83*exp(-curl*curl));
        }
        color=mix(color,vec3f(.86,.794,.723),1.-exp(-rig.z*4.75*density));
    }
    return vec4f(color,base.a);
}

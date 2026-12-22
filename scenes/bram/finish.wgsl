//@import "../../stdlib/materials/dermis.wgsl" as skin
//@import "../../stdlib/groom/curve.wgsl" as fiber
@group(1) @binding(0) var<storage,read> Lens:array<vec4f>;
@group(3) @binding(2) var HairLayer:texture_2d<f32>;
@fragment fn clear()->@location(0) vec4f {return vec4f(0);}
//@import "../../stdlib/core/frame_uniform.wgsl" as cam
@group(3) @binding(0) var Plate:texture_2d<f32>;
@group(3) @binding(1) var Z:texture_depth_2d;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn harbor(p:vec2f)->vec3f{
    let u=p.x;
    let y=1.-p.y;
    let glow=exp(-4.*distance(p,vec2f(.19,.29)));
    var c=mix(vec3f(1.,.59,.3),vec3f(.145,.29,.49),smoothstep(.34,1.,y));
    let ridge=.54+.067*sin(9.*u)+.035*sin(14.*u);
    c=mix(c,vec3f(.25,.245,.3),1.-smoothstep(ridge-.05,ridge+.05,y));
    for(var i=0;i<13;i++){
        let x=f32(i)*.09;
        let h=.31+.125*sin(19.*x);
        let tower=.14*step(.82,cos(x*31.));
        let dx=abs(x-u);
        let roof=h+tower-.72*dx;
        let mask=(1.-smoothstep(.028,.069,dx))*(1.-smoothstep(roof-.014,roof+.023,y));
        c=mix(c,vec3f(.09,.14,.165)+vec3f(.22,.081,.01)*x,mask);
        let light=distance(vec2f(x,h-.07),vec2f(u,y));
        c+=vec3f(1.2,.52,.09)*(1.-smoothstep(.01,.022,light));
    }
    let wave=sin(y*150.+sin(u*43.)+cam::frame.eye.w)*.5+.5;
    c=mix(vec3f(.025,.12,.15)+wave*glow*vec3f(.7,.36,.085),c,smoothstep(.174,.215,y));
    return c+glow*vec3f(1.15,.59,.23);
}
@fragment fn expose(@builtin(position) xy:vec4f)->@location(0) vec4f{
    let p=xy.xy/vec2f(cam::frame.size.xy);
    let at=vec2i(xy.xy);
    let plate=textureLoad(Plate,at,0);
    var c=plate.xyz;
    if plate.w>.5 {
        // Radial midpoint quadrature. Distances are in mm. Reject disconnected
        // surfaces at the nose, eyelids and hairline before normalizing.
        let d=skin::diffusion_length(vec3f(5.2,2.55,1.68),vec3f(.395,.183,.121));
        let center=textureLoad(Z,at,0);
        let scale=f32(cam::frame.size.y)/(20.*Lens[0].z);
        var sum=vec3f(0);
        var weights=vec3f(0);
        for(var j=0;j<24;j++){
            let theta=f32(j)*2.399963;
            let radius=(f32(j)+.5)*.125;
            let delta=vec2i(round(vec2f(cos(theta),sin(theta))*radius*scale));
            let tap=clamp(at+delta,vec2i(0),vec2i(cam::frame.size.xy)-vec2i(1));
            let sample_color=textureLoad(Plate,tap,0);
            let dz=abs(textureLoad(Z,tap,0)-center)*2000.;
            let w=skin::burley(d,radius)*sample_color.w*(1.-smoothstep(1.,5.,dz));
            sum+=w*sample_color.xyz;
            weights+=w;
        }
        c=mix(c,sum/max(weights,vec3f(1e-6)),.83);
    }
    if textureLoad(Z,vec2i(xy.xy),0)>=1. {c=harbor(p);}
    if Lens[0].w<.5 {c=fiber::over(c,textureLoad(HairLayer,at,0));}
    c*=max(.28,0.88-1.14*dot(p-.5,p-.5));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    return vec4f(clamp(c,vec3f(0),vec3f(1)),1);
}

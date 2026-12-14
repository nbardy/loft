@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn dist(p:vec3f)->f32 {return scene(p).x;}
// Continuum variant for costly groom fields. Share the central differences
// with a signed Laplacian and use the light pass for direct visibility.
fn reliefNormal(p:vec3f,d:f32,h:f32)->vec4f {
    let e=vec2f(h,0);
    let hi=vec3f(dist(p+e.xyy),dist(p+e.yxy),dist(p+e.yyx));
    let lo=vec3f(dist(p-e.xyy),dist(p-e.yxy),dist(p-e.yyx));
    let diff=hi-lo;
    let bend=dot(hi+lo-vec3f(2.*d),vec3f(1))/max(length(diff),.25*h);
    return vec4f(normalize(diff),clamp(bend,-1.,1.));
}

// Contract: scene returns distance and continuous tag in local metres.
// localEye/localDir/worldDir must be a rigid change of frame.
struct CreaturePixel {
    @location(0) color:vec4f,
    @location(1) visibility:vec2u,
    @builtin(frag_depth) depth:f32,
}
fn castCreature(px:vec2f)->CreaturePixel {
    let size=vec2f(frame.size.xy);
    let ndc=(2.*px/size-1.)*vec2f(1,-1);
    let far=frame.inv_view_proj*vec4f(ndc,1,1);
    let rd=localDir(normalize(far.xyz/far.w-frame.eye.xyz));
    let ro=localEye();
    let l=localDir(normalize(frame.sun.xyz));
    var t=.05;
    for(var i=0;i<384;i++){
        let q=ro+rd*t;
        if q.y<0. || t>40. {break;}
        let a=scene(q);
        if a.x<.00048 {
            let pitch=2.*t*length(frame.inv_view_proj[1].xyz)/size.y;
            let geom=reliefNormal(q,a.x,clamp(.52*pitch,.0014,.009));
            let n=geom.xyz;
            let clip=frame.view_proj*vec4f(frame.eye.xyz+worldDir(t*rd),1);
            var col=worldDir(n)*.5+.5;
            if !normalView {
                let ao=saturate(.09+.24*dist(q+.018*n)/.018+.24*dist(q+.08*n)/.08+
                                .23*dist(q+.22*n)/.22+.2*dist(q+.58*n)/.58);
                col=surface(q,rd,n,l,a.y,pitch,ao,mappedSun(q,n,4.2),geom.w);
            }
            return CreaturePixel(vec4f(col,1),vec2u(0x77770010u+(u32(a.y)&15u),bitcast<u32>(t)),clip.z/clip.w);
        }
        t+=a.x*.49;
    }
    var sky=vec3f(0);
    if !normalView {sky=background(ro,rd,l,.5*ndc*vec2f(size.x/size.y,1));}
    return CreaturePixel(vec4f(sky,1),vec2u(0xffffffffu),.999999);
}
@fragment fn trace_creature(@builtin(position) px:vec4f)->CreaturePixel {
    if normalView {return castCreature(px.xy);}
    let jitter=array(vec2f(.375,.125),vec2f(-.375,-.125),vec2f(-.125,.375),vec2f(.125,-.375));
    let count=clamp(rayCount(),1,4);
    var sample=castCreature(px.xy+select(jitter[0],vec2f(0),count==1));
    for(var i=1;i<count;i++){
        sample.color+=castCreature(px.xy+jitter[i]).color;
    }
    sample.color/=f32(count);
    return sample;
}

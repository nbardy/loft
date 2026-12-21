@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn dist(p:vec3f)->f32 {return scene(p).x;}
fn normalAt(p:vec3f)->vec3f {
    let h=vec2f(.0014,0);
    return normalize(vec3f(dist(p+h.xyy)-dist(p-h.xyy),dist(p+h.yxy)-dist(p-h.yxy),dist(p+h.yyx)-dist(p-h.yyx)));
}
fn shadow(p:vec3f,l:vec3f)->f32 {
    var t=.006;
    var a=1.;
    for(var j=0;j<38;j++){
        let d=dist(p+t*l);
        a=min(a,14.*d/t);
        t+=clamp(d,.004,.26);
        if a<.008 || t>3.7 {break;}
    }
    return smoothstep(0.,1.,a);
}

// Contract: scene returns distance and continuous tag in local metres.
// localEye/localDir/worldDir must be a rigid change of frame.
struct CreaturePixel {
    @location(0) color:vec4f,
    @location(1) visibility:vec2u,
    @builtin(frag_depth) depth:f32,
}
fn castCreatureWithLimit(px:vec2f,limit:i32,refine:bool)->CreaturePixel {
    let size=vec2f(frame.size.xy);
    let ndc=(2.*px/size-1.)*vec2f(1,-1);
    let far=frame.inv_view_proj*vec4f(ndc,1,1);
    let rd=localDir(normalize(far.xyz/far.w-frame.eye.xyz));
    let ro=localEye();
    let l=localDir(normalize(frame.sun.xyz));
    var t=.05;
    var outside=t;
    var inside=41.;
    for(var i=0;i<limit;i++){
        let q=ro+rd*t;
        if q.y<0. || t>40. {break;}
        let a=scene(q);
        // Displaced surfaces can cross zero within one step. Keep the
        // bracket in the same loop so recovery calls the field once per
        // iteration and counts against the caller's original ray budget.
        if refine && a.x< -.00048 && t-outside>.00012 && i+1<limit {
            inside=t;
            t=.5*(outside+inside);
            continue;
        }
        if a.x<.00048 {
            let n=normalAt(q);
            let clip=frame.view_proj*vec4f(frame.eye.xyz+worldDir(t*rd),1);
            var col=worldDir(n)*.5+.5;
            if !normalView {
                let ao=saturate(.09+.24*dist(q+.018*n)/.018+.24*dist(q+.08*n)/.08+
                                .23*dist(q+.22*n)/.22+.2*dist(q+.58*n)/.58);
                let pitch=2.*t*length(frame.inv_view_proj[1].xyz)/size.y;
                col=surface(q,rd,n,l,a.y,pitch,ao,mix(shadow(q+n*.004,l),mappedSun(q,n,3.4),.68));
            }
            return CreaturePixel(vec4f(col,1),vec2u(0x77770010u+u32(a.y),bitcast<u32>(t)),clip.z/clip.w);
        }
        outside=t;
        t=select(t+a.x*.49,.5*(outside+inside),inside<=40.);
    }
    var sky=vec3f(0);
    if !normalView {sky=background(ro,rd,l,.5*ndc*vec2f(size.x/size.y,1));}
    return CreaturePixel(vec4f(sky,1),vec2u(0xffffffffu),.999999);
}
fn castCreature(px:vec2f)->CreaturePixel {
    return castCreatureWithLimit(px,384,false);
}

// A near tangent can consume the usual budget before a ray reaches
// an opaque surface behind it. Let the caller allow more steps without
// increasing the step length or the hit epsilon for any ray.
fn resolveCreatureWithLimit(px:vec4f,limit:i32,refine:bool)->CreaturePixel {
    if normalView {return castCreatureWithLimit(px.xy,limit,refine);}
    let jitter=array(vec2f(.375,.125),vec2f(-.375,-.125),vec2f(-.125,.375),vec2f(.125,-.375));
    let count=clamp(rayCount(),1,4); // One centered ray or up to four rotated samples.
    var sample=castCreatureWithLimit(px.xy+select(jitter[0],vec2f(0),count==1),limit,refine);
    for(var i=1;i<count;i++){
        sample.color+=castCreatureWithLimit(px.xy+jitter[i],limit,refine).color;
    }
    sample.color/=f32(count);
    return sample;
}

fn resolveCreature(px:vec4f)->CreaturePixel {
    return resolveCreatureWithLimit(px,384,false);
}
@fragment fn trace_creature(@builtin(position) px:vec4f)->CreaturePixel {
    return resolveCreature(px);
}

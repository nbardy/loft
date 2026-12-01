{{SCENE}}
{{SCREEN}}
{{LIBRARY}}
{{LOOKUP}}
{{ADAPTER}}

fn rtBasis(z:vec3f)->mat3x3f {
    // Frisvad's basis stays continuous across the visible cyclorama. A
    // cardinal-axis switch rotates a small deterministic sky quadrature.
    if z.z<-.999999 {return mat3x3f(vec3f(0,-1,0),vec3f(-1,0,0),z);}
    let a=1.0/(1.0+z.z);let b= -z.x*z.y*a;
    return mat3x3f(vec3f(1.0-z.x*z.x*a,b,-z.x),vec3f(b,1.0-z.y*z.y*a,-z.y),z);
}
fn cosineRay(axis:vec3f,i:u32,n:u32)->vec3f {
    let t=(f32(i)+.5)/f32(n);let a=2.39996323*f32(i);
    return rtBasis(axis)*vec3f(sqrt(t)*vec2f(cos(a),sin(a)),sqrt(1.0-t));
}
fn ambientAt(n:vec3f)->vec3f {
    var sum=vec3f(0);
    for(var i=0u;i<32u;i++){sum+=sky(cosineRay(n,i,32u));}
    return sum/32.0;
}
fn reflectedLight(s:Surface,v:vec3f)->vec3f {
    let r=reflect(-v,s.n);let basis=rtBasis(s.n);let a2=pow(s.rough,4.0);
    var sum=vec3f(0);var weight=0.0;
    for(var i=0u;i<24u;i++){
        let u=(f32(i)+.5)/24.0;let phi=f32(i)*2.39996323;
        let c=sqrt((1.0-u)/(1.0+(a2-1.0)*u));
        let h=basis*vec3f(sqrt(1.0-c*c)*vec2f(cos(phi),sin(phi)),c);
        let wi=reflect(-v,h);let nl=max(dot(s.n,wi),0.0);
        if nl<=0.0{continue;}
        var incident=sky(wi);
        if s.metal>.5 {
            let origin=s.p+.001*s.gn;let hit=trace(origin,wi);
            if hit.id!=0u && hit.id!=5u {
                let next=surface(origin+wi*hit.t,wi,hit);
                incident=next.base*(vec3f(.13,.16,.17)+.53*max(0.0,next.n.y));
            }
            // The spherical emitter is sampled explicitly by the direct term.
            if hit.id==5u {incident=vec3f(0);}
        }
        sum+=nl*incident;weight+=nl;
    }
    if weight==0 {return sky(r);}return sum/weight;
}
fn nearVisibility(s:Surface)->f32 {
    var sum=0.0;
    for(var i=0u;i<5u;i++){
        let d=cosineRay(s.gn,i,5u);let h=trace(s.p+.001*s.gn,d);
        sum+=smoothstep(0.0,.8,h.t);
    }
    return sum/5.0;
}
fn lampContribution(s:Surface,v:vec3f,dfg:vec2f)->vec3f {
    // Project each slice of the flame onto the light-facing plane. This
    // finite-source quadrature keeps the same emission profile as transport.
    let delta=LIGHT_POS-s.p;let w=normalize(delta);
    let side=rtBasis(w)[0];let azimuthal=sqrt(max(0.0,1.0-w.y*w.y));
    var result=vec3f(0);
    for(var i=0u;i<4u;i++){
        let a=flamePoint(i);let b=flamePoint(i+1u);let mid=(a+b)*.5;
        let lateral=2.0*mid.z*(b.y-a.y)*azimuthal;
        let cap=3.14159265*abs(b.z*b.z-a.z*a.z)*max(0.0,sign(a.z-b.z)*(-w.y));
        for(var j=0u;j<2u;j++){
            let samplePoint=LIGHT_POS+vec3f(mid.x,mid.y,0)+side*(f32(j)-.5)*mid.z;
            let wi=normalize(samplePoint-s.p);
            let ro=s.p+select(-s.gn,s.gn,dot(s.gn,wi)>=0.0)*.0004;
            let h=trace(ro,wi);let d2=dot(samplePoint-s.p,samplePoint-s.p);
            if h.id==5u {result+=directLobe(s,v,wi,dfg)*flameLe(ro+h.t*wi)*(.5*(lateral+cap)/d2);}
        }
    }
    return result;
}
fn rtLight(ro:vec3f,rd:vec3f,px:vec2i)->vec3f {
    let hit=trace(ro,rd);var color=sky(rd);
    if hit.id==5u {color=flameLe(ro+rd*hit.t);}
    else if hit.id!=0u {
        let s=surface(ro+rd*hit.t,rd,hit);let v= -rd;
        let dfg=lookupDFG(max(.0001,dot(s.n,v)),s.rough);
        let occlusion=ambientVisibility(s,px);
        color=environmentLobe(s,v,dfg,occlusion)+lampContribution(s,v,dfg);
    }
    let fog=participatingAir(ro,rd,hit.t,vec2u(px));
    return color*fog.w+fog.xyz;
}
@fragment fn shade(@builtin(position) px:vec4f)->@location(0) vec4f {
    return vec4f(rtLight(eye(),cameraRay(px.xy,vec2f(frame.size.xy)),vec2i(px.xy)),1);
}

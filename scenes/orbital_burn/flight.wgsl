@group(1) @binding(0) var<storage,read> Weather:array<u32>;
@group(1) @binding(1) var<storage,read> HullBounce:array<u32>;
{{GEOMETRY}}
{{SAMPLING}}
{{NOISE}}
{{SKY}}
{{FORM}}
{{CAMERA}}
{{FINISH}}
{{TRANSPORT}}
{{PLANET}}
{{WAKE}}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn expose(uv:vec2f,t:f32)->vec3f {
    setup(t);
    let incoming=viewRay(uv);
    let shock=waveGeometry(incoming);
    let rd=normalize(incoming+vec3f(shock.xy,0.));
    let eye=cam.eye-cam.position;
    let closest=-dot(eye,rd);
    // Evaluate the impact parameter directly. The usual b*b-dot(eye,eye)
    // form loses the vanishing ship to cancellation late in the launch.
    let center=eye+rd*closest;
    let chord=2.7*2.7-dot(center,center);
    var depth=1.e6;
    var color=vec3f(0.);
    if chord>0. && closest>0. && t<14.575 {
        let far=closest+sqrt(chord);
        var h=max(.01,closest-sqrt(chord));
        for(var j=0;j<218;j++){
            let p=eye+h*rd;
            let s=field(p);
            let fp=pixelAngle()*h;
            let eps=clamp(.145*fp,.00015,.00124);
            if s.x<eps && s.y!=0. {
                let b=vec2f(eps*1.32,-eps*1.32);
                let g=b.xyy*field(p+b.xyy).x+b.yyx*field(p+b.yyx).x
                     +b.yxy*field(p+b.yxy).x+b.xxx*field(p+b.xxx).x;
                let n=g*inverseSqrt(max(dot(g,g),1.e-22));
                color=lighting(p,n,-rd,s.y,fp);
                depth=h;
                break;
            }
            h+=.73*max(s.x,.25*eps);
            if h>far {break;}
        }
    }
    if depth>9.e5 {color=background(rd);}
    else if t>14.3 {color=mix(color,background(rd),smoothstep(14.3,14.48,t));}
    let iris=1./(1.+.428*dot(uv,uv));
    return (color+wake(uv,rd,depth,shock))*iris;
}
@fragment fn film(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(px.xy-.5*size)*vec2f(1,-1)/size.y;
    options={{SETTINGS}}();
    chromeAmount={{POLISH}}();
    let samples=clamp(i32(options.x),1,16);
    let clock=clamp(frame.eye.w,0.,18.);
    // Keep the shutter within one edit so a cut is never a cross-dissolve.
    let left=select(0.,select(6.,10.625,clock>=10.625),clock>=6.);
    let right=select(5.99999,select(10.62499,18.,clock>=10.625),clock>=6.);
    var out=vec3f(0);
    for(var j=0;j<samples;j++){
        // The same scrambled Sobol sequence used by cinema_pathtrace.
        // Keep its scramble fixed through the shot to avoid temporal sparkle.
        var jitter=pmj_pair(vec2u(px.xy),u32(j),0u)-.5;
        if samples==4 {
            jitter=array<vec2f,4>(vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125),vec2f(-.375,-.125))[j];
        }
        let dt=((f32(j)+.5)/f32(samples)-.5)*options.w/24.;
        let sub=uv+select(vec2f(0.),jitter,samples>1)/size.y;
        out+=expose(sub,clamp(clock+dt,left,right));
    }
    let fade=smoothstep(-.13,.59,clock)*(1.-smoothstep(16.77,18.,clock));
    return vec4f(max(vec3f(0),out)*(.753*exp2(options.y)*fade/f32(samples)),1);
}

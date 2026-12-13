// Inspection rig for authored distance estimates. Model space, +Y up, +Z front.
// FORM supplies field(p) -> (distance, region), FINISH supplies pigment.
// Put ground in FINISH for field_study or in WORLD for field_cinema.
// The cinema pass reserves region zero for steps through empty bounds.
// Visual estimates only. No distance or convergence certificates.
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn frameRig()->vec4f {return {{RIG}}();}
fn sculpt()->vec3f {return {{CONTROLS}}();}
{{GEOMETRY}}
{{SAMPLING}}
{{ADAPTIVE}}
{{FORM}}
{{NOISE_SRC}}
{{SKY_UTILS}}
{{FINISH}}
fn pixelAngle()->f32 {
    let cam={{EYE}}();
    return cam.z/(cam.w*f32(frame.size.y));
}
fn lensSettings()->vec4f {return {{LENS}}();}
{{ILLUMINATION}}
{{WORLD}}
fn filmSample(screenPos:vec2f,time:f32)->FilmSample {
    let invH=1./f32(frame.size.y);
    var cone=FilmCone(1.e6,1.e6);
    let uv=rot(screenPos,fieldRoll());
    let cam={{EYE}}();
    let aim={{AIM}}();
    // aim.xyz shifts the lens target. The field stays at the origin.
    fieldRadius=aim.w;
    filmExtraSteps=24;
    let back=vec3f(sin(cam.x)*cos(cam.y),sin(cam.y),cos(cam.x)*cos(cam.y));
    let side=vec3f(cos(cam.x),0,-sin(cam.x));
    let ro=aim.xyz+cam.w*back;
    let rd=normalize(cam.z*(side*uv.x+cross(back,side)*uv.y)-cam.w*back);
    let b=dot(ro,rd);
    let det=b*b-dot(ro,ro)+aim.w*aim.w;
    if det>0. {
        let farT=sqrt(det)-b;
        var t=max(.01,-b-sqrt(det));
        for(var i=0;i<242;i++){
            let p=ro+t*rd;
            let part=field(p);
            let fp=t*cam.z/cam.w*invH;
            let eps=clamp(fp*.12,.00011,.00085);
            if part.x<eps && fieldSurface(part.y) {
                let e=vec2f(1,-1)*eps*1.35;
                var g=vec3f(0);
                for(var j=0;j<4;j++){
                    let k=array<vec3f,4>(e.xyy,e.yyx,e.yxy,e.xxx)[j];
                    g+=k*field(p+k).x;
                }
                let n=g*inverseSqrt(max(dot(g,g),1.e-22));
                return FilmSample(lighting(p,n,-rd,part.y,fp),n,part.y,t,fp,filmRisk(cone,n,rd,true));
            }
            if fieldSurface(part.y) {cone=filmPass(cone,part.x,fp);}
            // A step-only region at a boundary must advance without becoming a hit.
            t+=max(part.x,.25*eps)*.73;
            if t>farT {break;}
        }
    }
    var sky=vec3f(.059,.072,.086);
    if frameRig().x<=0. {sky=ground(rd,screenPos);}
    return FilmSample(sky,vec3f(0),0.,0.,0.,filmRisk(cone,vec3f(0),rd,false));
}
fn legacyOffset(pixel:vec2u,i:i32,count:i32)->vec3f {
    if count==1 {return vec3f(0);}
    if count>4 {return vec3f(pmj_pair(pixel,u32(i),0u)-.5,0.);}
    return vec3f(array<vec2f,4>(vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125),vec2f(-.375,-.125))[i],0.);
}
@fragment fn still(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(xy.xy-.5*size)*vec2f(1,-1)/size.y;
    let count=clamp(i32(frameRig().z),1,16);
    let film=filmIntegrate(vec2u(xy.xy),uv,1./size.y,0.,0.,vec2f(0),count,i32({{QUALITY}}()));
    let c=max(vec3f(0),film.rgb);
    if frameRig().x>0. {return vec4f(c,1);}
    let falloff=1./(1.+.8*dot(uv,uv));
    return vec4f(.69*falloff*c*fieldGain(),select(film.a,1.,filmMode==0));
}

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
fn sampleField(screenPos:vec2f,invH:f32)->vec3f {
    let uv=rot(screenPos,fieldRoll());
    let cam={{EYE}}();
    let aim={{AIM}}();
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
                return lighting(p,normalize(g),-rd,part.y,fp);
            }
            // A step-only region at a boundary must advance without becoming a hit.
            t+=max(part.x,.25*eps)*.73;
            if t>farT {break;}
        }
    }
    if frameRig().x>0. {return vec3f(.059,.072,.086);}
    return ground(rd,screenPos);
}
@fragment fn still(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let uv=(xy.xy-.5*size)*vec2f(1,-1)/size.y;
    var c=vec3f(0);
    let count=clamp(i32(frameRig().z),1,4);
    for(var i=0;i<count;i++){
        let off=array<vec2f,4>(vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125),vec2f(-.375,-.125))[i];
        c+=sampleField(uv+select(vec2f(0),off,count>1)/size.y,1./size.y);
    }
    c=max(vec3f(0),c/f32(count));
    if frameRig().x>0. {return vec4f(c,1);}
    let falloff=1./(1.+.8*dot(uv,uv));
    return vec4f(.69*falloff*c*fieldGain(),1);
}

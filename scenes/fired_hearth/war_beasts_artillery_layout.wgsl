fn localDir(p:vec3f)->vec3f {return p;}
fn localPoint(p:vec3f)->vec3f {return p;}
fn rotateRow(p:vec3f,a:f32)->vec3f {
    return vec3f(p.x*cos(a)-p.z*sin(a),p.y,p.z*cos(a)+p.x*sin(a));
}
fn assetBounds(i:i32)->vec4f {
    return array<vec4f,5>(vec4f(-7.28,1.16,2.2,1.86),vec4f(-3.78,1.25,1.74,2.2),
        vec4f(-.69,.85,1.66,2.65),vec4f(2.52,2.77,2.24,1.11),vec4f(7.27,3.17,3.35,1.))[i-1];
}
// Scale both members equally in a paired camera so relative sizes survive.
fn displayScale(i:i32)->f32 {
    switch i32(round(controls().x)) {
        case 0: {return 1.;}
        case 6: {return 1.55;}
        case 7: {return 1.18;}
        default: {return assetBounds(i).w;}
    }
}
fn assetPoint(p:vec3f,i:i32,scale:f32)->vec3f {
    let c=controls();
    let axis=rotateRow(vec3f(1,0,0),-frame.eye.w*.52359878);
    var shift=0.;
    switch i32(round(c.x)) {
        case 0: {shift=assetBounds(i).x;}
        case 6: {shift=select(-2.61,2.91,i==2);}
        case 7: {shift=select(-2.61,2.02,i==4);}
        default: {}
    }
    return rotateRow((p-axis*shift)/scale,-c.y);
}
fn scene(p:vec3f)->vec2f {
    let focus=i32(round(controls().x));
    var hit=vec2f(50,0);
    for(var i=1;i<=5;i++){
        if focus==6 {
            if i>2 {continue;}
        } else if focus==7 {
            if i<3 || i>4 {continue;}
        } else if focus!=0 && i!=focus {continue;}
        let spec=assetBounds(i);
        let scale=displayScale(i);
        let q=assetPoint(p,i,scale);
        let bound=max(abs(q.y-spec.y)-spec.y,length(q.xz)-spec.z);
        // Ground AO probes need the true field throughout the contact radius.
        if bound>select(.12,.79,p.y<.09) {
            hit=addPart(hit,bound*scale,0.);
            continue;
        }
        var part:vec2f;
        switch i {
            case 1:{part=warBoar(q);}
            case 2:{part=warBear(q);}
            case 3:{part=mortarCart(q);}
            case 4:{part=kilnTrebuchet(q);}
            default:{part=warElephant(q);}
        }
        hit=addPart(hit,part.x*scale,16.*f32(i)+part.y);
    }
    return hit;
}

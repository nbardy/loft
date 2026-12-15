@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn lamps(@builtin(position) pos:vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let right = pos.x >= .5*size.x;
    let p = (pos.xy-size*vec2f(select(.25,.75,right),.5))/(.432*min(size.y,.5*size.x));
    let r = dot(p,p);
    let bg = vec3f(.011,.016,.023)*(1.-.37*pos.y/size.y);
    if r >= 1. { return vec4f(bg,1.); }
    let n = vec3f(p.x,-p.y,sqrt(1.-r));
    let t = normalize(cross(vec3f(0,1,0),n));
    let frameT = mat3x3f(t,cross(n,t),n);
    let v = vec3f(0,0,1)*frameT;
    let l = normalize(vec3f(-.33,.54,.78))*frameT;
    let axis = vec3f(1,0,0)*frameT;
    let extent = vec2f(select(.035,{{EXTENT}}(),right),.035);
    let dv = {{STRIP}}(v,l,axis,.249,.32,extent);
    // A zero-size circular emitter must agree with the original point
    // lobe. Flag a lost normalization or back-face leak in magenta.
    let limit = {{STRIP}}(v,l,axis,.31,0.,vec2f(0.));
    let point = {{POINT}}(normalize(v+l).z,v.z,l.z,.31);
    if (l.z>0. && abs(point-limit)>.0003*max(.001,point)) || (l.z<=0. && dv!=0.) {
        return vec4f(1,0,1,1);
    }
    let fill = normalize(vec3f(.5,.21,-.84))*frameT;
    let rim = {{STRIP}}(v,fill,vec3f(0,1,0)*frameT,.27,.32,vec2f(.62,.07));
    let hdr = (.033+.024*n.y)*vec3f(.43,.54,.7) +
              vec3f(.65,.85,1.1)*dv*max(l.z,0.) + vec3f(.82,.41,.16)*rim*max(fill.z,0.);
    return vec4f(hdr/(1.+hdr),1.);
}

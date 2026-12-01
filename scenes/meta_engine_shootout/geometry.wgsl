{{SCENE}}
{{SCREEN}}
@fragment fn geometry(@builtin(position) px:vec4f)->@location(0) vec4f {
    let rd=cameraRay(px.xy,vec2f(frame.size.xy));let h=trace(eye(),rd);
    if h.id==0u{return vec4f(0);}
    let s=surface(eye()+rd*h.t,rd,h);
    return vec4f(s.gn,min(h.t,65504.0));
}

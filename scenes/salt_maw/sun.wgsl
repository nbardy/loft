fn key()->vec3f {
    let st=stop_settings();
    return vec3f(cos(st.z)*cos(st.w),sin(st.w),-sin(st.z)*cos(st.w));
}
fn key_clip(p:vec3f)->vec4f {
    let l=key();
    let x=normalize(cross(vec3f(0,1,0),l));
    let d=p-vec3f(6,16,6);
    return vec4f(dot(d,x)/48.,dot(d,cross(l,x))/48.,.5-dot(d,l)/180.,1);
}

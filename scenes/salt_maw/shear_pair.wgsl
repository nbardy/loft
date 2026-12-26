fn shear_pair(q:vec2f)->f32 {
    // Incommensurate ridges in metres. The broad wave turns the medium
    // and fine bands. Below about one metre the shutter integrates them.
    let f=sin(vec3f(dot(q,vec2f(.72,.46)),dot(q,vec2f(-.48,.87)),dot(q,vec2f(.39,-.53))));
    let g=sin(vec3f(dot(q,vec2f(1.49,-1.08)),dot(q,vec2f(.74,2.94)),dot(q,vec2f(4.63,1.66)))+
              1.53*f.yzx+.81*f.zxy);
    return dot(f,vec3f(.51,.36,.26))+dot(g,vec3f(.46,.215,.104));
}
fn dust_pull(p:vec3f,m:vec4f)->vec3f {
    var q=p-m.xyz;
    q.x+=m.w*shear_pair(q.yz);
    q.z+=m.w*shear_pair(q.xy+vec2f(3.7,-7.4));
    q.y+=m.w*shear_pair(q.zx+vec2f(-9.1,1.15));
    q.x-=.49*m.w*shear_pair(q.zy+vec2f(21.4,4.33));
    return q+m.xyz;
}
fn dust_push(p:vec3f,m:vec4f)->vec3f {
    var q=p-m.xyz;
    q.x+=.49*m.w*shear_pair(q.zy+vec2f(21.4,4.33));
    q.y-=m.w*shear_pair(q.zx+vec2f(-9.1,1.15));
    q.z-=m.w*shear_pair(q.xy+vec2f(3.7,-7.4));
    q.x-=m.w*shear_pair(q.yz);
    return q+m.xyz;
}

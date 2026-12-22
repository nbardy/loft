// Local coordinates on a unit corneal shell. Trace to a recessed iris;
// local +Z points forward. The outer shell carries the light reflection.
fn iris_point(normal:vec3f, eye:vec3f, look:vec2f)->vec2f {
    let ray=refract(-eye,normal,1./1.376);
    let hit=normal+ray*max(0.,normal.z-.87)/max(.04,-ray.z);
    return hit.xy-look;
}
fn iris_color(xy:vec2f, pigment:vec3f)->vec3f {
    let r=length(xy);
    let a=atan2(xy.y,xy.x+1e-7);
    let strand=.5+.28*sin(79.*a+7.*sin(32.*a)+8.*r)+.22*sin(113.*a-13.*r);
    let stroma=mix(vec3f(.14,.071,.024),pigment,smoothstep(.16,.26,r));
    let ring=(.55+.8*strand)*(1.-.82*smoothstep(.29,.39,r));
    let iris=mix(vec3f(.003,.002,.002),stroma*ring,smoothstep(.14,.16,r));
    return mix(iris,vec3f(.46,.36,.305),smoothstep(.39,.414,r));
}

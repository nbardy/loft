// A stable tangent frame about a given direction (Duff et al., 2017).
fn disk_frame(n:vec3f)->mat3x3f {
    let s=select(-1.,1.,n.z>=0.);
    let a=-1./(s+n.z);
    let b=n.x*n.y*a;
    return mat3x3f(vec3f(1.+s*n.x*n.x*a,s*b,-s*n.x),
                   vec3f(b,s+n.y*n.y*a,-n.y),n);
}
fn phase_shift(i:u32)->f32 {
    var bits=i*0x9e3779b9u+0x5b45e1c3u;
    bits=(bits^(bits>>16u))*0x7feb352du;
    return f32((bits^(bits>>15u))>>8u)*(6.2831853/16777216.);
}
fn disk_point(rot:f32,k:u32,z:f32)->vec3f {
    let phi=rot+2.39996323*f32(k);
    let r=sqrt(max(0.,1.-z*z));
    return vec3f(r*cos(phi),r*sin(phi),z);
}

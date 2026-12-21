// A fixed, elevated view keeps both the first contact and the landing visible.
const eyeRank=vec3f(5.47,3.41,7.35);
const aimRank=vec3f(1.73,1.02,3.62);
const rankTan=.388;
fn rankBasis()->mat3x3f {
    let f=normalize(aimRank-eyeRank);
    let r=normalize(cross(f,vec3f(0,1,0)));
    return mat3x3f(r,cross(r,f),f);
}
fn ragdoll_eye()->vec3f { return eyeRank; }
fn ragdoll_clip(p:vec3f)->vec4f {
    let d=transpose(rankBasis())*(p-eyeRank);
    let size=vec2f(frame.size.xy);
    return vec4f(d.x*size.y/(rankTan*size.x),d.y/rankTan,(d.z-.1)*100./99.9,d.z);
}
fn ragdoll_lit(p:vec3f,n:vec3f,v:vec3f,albedo:vec3f,rough:f32,metal:f32)->vec3f {
    let l=normalize(vec3f(-.36,.79,.48));
    let sky=vec3f(.21,.26,.32)*(.8+.34*n.y);
    let key=vec3f(1.74,1.43,1.11)*saturate(dot(n,l));
    let spec=pow(saturate(dot(n,normalize(l+v))),2./(rough*rough))*(1.-rough);
    return albedo*(sky+key)+mix(vec3f(.13),albedo,metal)*spec
        +vec3f(.54,.64,.8)*pow(1.-saturate(dot(n,v)),3.)*(.25+.28*n.y);
}

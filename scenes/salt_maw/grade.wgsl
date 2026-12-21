@group(1) @binding(0) var<storage,read> Grade:array<u32>;
fn cell(p:vec3u)->vec3f {
    let bits=Grade[dot(p,vec3u(1,33,1089))];
    return vec3f(vec3u(bits,bits>>10u,bits>>20u)&vec3u(1023))/1023.;
}
fn develop(c:vec3f)->vec3f {
    let p=saturate(c)*32.;
    let i=min(vec3u(p),vec3u(31));
    let d=p-vec3f(i);
    let a=mix(cell(i),cell(i+vec3u(1,0,0)),d.x);
    let b=mix(cell(i+vec3u(0,1,0)),cell(i+vec3u(1,1,0)),d.x);
    let e=mix(cell(i+vec3u(0,0,1)),cell(i+vec3u(1,0,1)),d.x);
    let f=mix(cell(i+vec3u(0,1,1)),cell(i+1u),d.x);
    return mix(mix(a,b,d.y),mix(e,f,d.y),d.z);
}

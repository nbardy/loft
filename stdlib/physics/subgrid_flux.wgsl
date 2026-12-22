// A periodic 64^3 RGB edge potential, x fastest, packed as RGBA16F.
// Sample in material coordinates before multiplying by an envelope.
// All loaded values and arithmetic after this conversion use f32.
// The portable runner does not require half-float shader capabilities.
// The offline asset contains only finite values, including subnormals.
fn edge_rgb(v:vec2u)->vec3f {
    let bits=vec3u(v.x&65535u,v.x>>16u,v.y&65535u);
    let magnitude=bits&vec3u(32767);
    let norm=bitcast<vec3f>((magnitude<<vec3u(13))+vec3u(939524096));
    let fp=select(norm,vec3f(magnitude)*(1./16777216.),magnitude<vec3u(1024));
    return select(fp,-fp,bits>=vec3u(32768));
}
fn edge_index(i:vec3u)->u32 {
    return dot(i&vec3u(63),vec3u(1,64,4096));
}
// Each component is the circulation around the corresponding lower face.
// Every oriented edge appears twice with opposite signs in a cell sum.
fn circulation(a:vec3f,ax:vec3f,ay:vec3f,az:vec3f)->vec3f {
    let x=ax-a;
    let y=ay-a;
    let z=az-a;
    return vec3f(y.z-z.y,z.x-x.z,x.y-y.x);
}
// The coarse flux is a face AVERAGE. Interpolate in the normal direction
// only. Its divergence is constant inside a parent and zero by Stokes.
fn residual_flux(f:vec3f,lo:vec3f,hi:vec3f,offset:vec3f)->vec3f {
    return f-mix(lo,hi,offset);
}
// Piecewise linear monotone reconstruction. At most 1.5x donor value
// reaches a face, so a donor Courant sum <= 2/3 preserves positivity.
fn face_mass(l:f32,m:f32,r:f32)->f32 {
    let a=m-l;
    let b=r-m;
    return m+.25*(sign(a)+sign(b))*min(abs(a),abs(b));
}

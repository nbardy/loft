struct SheetPoint { point:vec4f, light:vec4f }
struct SheetKernel { around:vec4f, along:vec4f }
@group(1) @binding(1) var<storage,read> SheetPoints:array<SheetPoint>;
fn adjacent(i:u32,s:i32,w:u32,ring:bool)->u32 {
    if ring {
        let x=u32((i32(i%w)+i32(w)+s)%i32(w));
        return i-i%w+x;
    }
    return u32(i32(i)+i32(w)*s);
}
fn radius_limit(scale:vec3f)->f32 {return 4.*max(scale.x,max(scale.y,scale.z));}
fn gaussian(d:f32,scale:vec3f)->vec3f {
    let z=d/max(vec3f(1.e-8),scale);
    return select(vec3f(0.),exp(-.5*z*z),scale>vec3f(0.));
}
fn support(w:u32,ring:bool)->u32 {
    // At the opposite meridian there are two different arc lengths to
    // the same sample. Use only the pairs with a unique short path.
    return select(40u,min(40u,(w-1u)/2u),ring);
}

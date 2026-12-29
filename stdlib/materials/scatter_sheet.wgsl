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
// The truncated Cycles Burley profile in dermis.wgsl has
// E[r²]/2 = 6.35312246 d². Fit its radial CDF with positive Gaussian
// masses subject to that constraint. These are standard deviations
// relative to the RMS supplied by the author, not filter diameters.
const LOBE_WIDTH=vec4f(.048198015,.22599947,.68889644,1.8069736);
const LOBE_MASS=vec4f(.10773139,.26007536,.38620777,.24598548);
fn profile_count()->u32 {return select(1u,4u,{{PROFILE}}()>.5);}
fn width_at(i:u32)->f32 {return select(1.,LOBE_WIDTH[i],{{PROFILE}}()>.5);}
fn support(w:u32,ring:bool)->u32 {
    // At the opposite meridian there are two different arc lengths to
    // the same sample. Use only the pairs with a unique short path.
    let cap=select(40u,64u,{{PROFILE}}()>.5);
    return select(cap,min(cap,(w-1u)/2u),ring);
}

// Rotate model-space offsets with the deforming triangle. Orthonormal frames
// keep the hair's arc length independent of the skin's stretch.
fn safely(v:vec3f, fallback:vec3f)->vec3f {
    let d=dot(v,v);
    return select(fallback,v*inverseSqrt(max(d,1e-16)),d>1e-16);
}
fn basis(a:vec3f,b:vec3f,c:vec3f)->mat3x3f {
    let t=safely(b-a,vec3f(1,0,0));
    let axis=select(vec3f(0,1,0),vec3f(0,0,1),abs(t.y)>.9);
    let n=safely(cross(t,c-a),normalize(cross(t,axis)));
    return mat3x3f(t,cross(n,t),n);
}

// Prescribed wind, root to tip. Every step projects onto the rest sphere.
fn follow(parent:vec3f, step:vec3f, deflection:vec3f)->vec3f {
    return parent+length(step)*safely(step+deflection,safely(step,vec3f(0,1,0)));
}

// Length of intersection with a one-pixel box perpendicular to the fiber.
// A subpixel strand needs raster support wider than its physical diameter.
fn coverage(signed_pixels:f32, radius:f32)->f32 {
    let x=abs(signed_pixels);
    return clamp(min(x+.5,radius)-max(x-.5,-radius),0.,1.);
}
fn layer(color:vec3f, opacity:f32)->vec4f {
    let optical=-log(max(.0001,1.-opacity));
    return vec4f(color,1.)*optical;
}
fn over(background:vec3f, sum:vec4f)->vec3f {
    return mix(background,sum.xyz/max(1e-6,sum.w),1.-exp(-sum.w));
}

// Moving vertices are x_i + u d_i. The oriented face changes the volume
// at the mean normal speed times its instantaneous area. Integrating
// from 0 to u gives these linear, quadratic and cubic coefficients.
// Sum all outward faces, including a cap on each moving open boundary.
fn swept_face(e:vec3f,f:vec3f,a:vec3f,b:vec3f,c:vec3f)->vec3f {
    let d=(a+b+c)/6.;
    let de=b-a;
    let df=c-a;
    return vec3f(dot(d,cross(e,f)),.5*dot(d,cross(de,f)+cross(e,df)),dot(d,cross(de,df))/3.);
}
fn swept_at(c:vec3f,u:f32)->f32 {return u*(c.x+u*(c.y+u*c.z));}
// Follow the root near unit displacement. Return the multiplier and
// residual volume. A stalled or unreachable correction stays measurable.
fn volume_scale(coeff:vec3f,wanted:f32)->vec2f {
    var u=1.;
    for(var i=0;i<4;i++){
        let rate=coeff.x+u*(2.*coeff.y+u*3.*coeff.z);
        if abs(rate)<.0000001 {break;}
        u=clamp(u-(swept_at(coeff,u)-wanted)/rate,0.,2.);
    }
    return vec2f(u,swept_at(coeff,u)-wanted);
}

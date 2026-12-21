// 24 equatorial directions and two hemispheres of 52. Put the
// equator first so grains escaping to the sides reject cheaply.
fn support_normal(i:u32)->vec3f {
    var y=0.;
    var n=24u;
    var j=i;
    if i>=24u {
        let k=(i-24u)%52u;
        let sign_y=select(1.,-1.,i>=76u);
        if k==51u {return vec3f(0,sign_y,0);}
        if k<18u {n=18u;j=k;y=.258819;}
        else if k<32u {n=14u;j=k-18u;y=.515038;}
        else if k<43u {n=11u;j=k-32u;y=.75471;}
        else {n=8u;j=k-43u;y=.939693;}
        y*=sign_y;
    }
    let a=6.28318530718*(f32(j)+select(0.,.5,n==18u || n==11u))/f32(n);
    let r=sqrt(1.-y*y);
    return vec3f(r*cos(a),y,r*sin(a));
}

// A point within 'width' contributes its full support. Penalise
// distant vertices continuously to avoid a jump as a new lobe enters.
fn local_support(p:vec3f,n:vec3f,level:f32,width:f32,falloff:f32)->f32 {
    let d=max(0.,abs(p.y-level)-width);
    return dot(n,p)-falloff*d*d;
}

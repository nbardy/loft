// Fraction of constant diffuse illumination intercepted by one sphere.
// a is the cosine to its centre, s = min(radius / distance, 1).
// The projected area on the unit disk is 1/2 ∮ (r × dr)·n. Above the
// horizon the cap contributes s² a θ − c √(s²−a²). The unit-circle
// arc joining its ends contributes φ. At a=0 this reduces to
// (asin(s)−s sqrt(1−s²))/π. At contact it is (1+a)/2.
fn sphere_occlusion(a:f32,s:f32)->f32 {
    // At contact c=0. Some fast atan2 paths disagree for -0.0 in
    // the second argument. Integrate this hemisphere directly.
    if s>=1. {return .5+.5*a;}
    if a<=-s {return 0.;}
    if a>=s {return a*s*s;}
    let c=sqrt(max(0.,1.-s*s));
    let edge=sqrt(max(0.,s*s-a*a));
    let phi=atan2(edge,c);
    let theta=atan2(edge,-c*a);
    return saturate((phi+s*s*a*theta-c*edge)*.318309886184);
}

// Wrapped domains only: integer angular harmonics and a 3D noise cylinder.
// radius_m is the basal wood radius, independent of sampling height.
fn cedar_fluted_bark_displacement(angle_rad:f32,height_m:f32,radius_m:f32,seed:u32)->vec2f {
    let h=max(0.,height_m);
    let r=max(0.,radius_m);
    let a=angle_rad+6.2831853*rnd(seed+73u);
    let ring=vec2f(cos(a),sin(a));
    let domain=vec3f(ring*2.3,h*.56)+9.*rnd(seed+3u);
    let drift=grain3(domain)-.5;
    let fold=.5+.5*cos(5.*a+1.3*sin(2.*a)+.42*sin(h*.7+a));
    let buttress=r*exp(-h/max(.08,1.75*r))*(.12+.86*fold*fold*fold);

    // Two incisions part and meet along a plate. Their shared phase also
    // shapes the four ridge octaves, keeping the deepest cut in the valley.
    let bands=clamp(round(28.*r),7.,18.);
    let phase=bands*a+1.6*sin(3.*a+.28*h)+4.8*drift;
    let fork=smoothstep(.39,.74,grain3(domain*1.37+3.7));
    let seam=min(abs(sin(.5*phase)),abs(sin(.5*phase-1.14*fork)));
    let furrow=1.-smoothstep(.10,.58,seam);
    let fine=grain3(domain*2.07+.6);
    let plate=.75*seam+.15*abs(sin(phase+2.4*fine))+
        .071*abs(sin(2.*phase+3.5*fine))+.029*abs(sin(4.*phase+5.*fine));
    let scale=min(1.,r/.29)*(.60+.40*exp(-h/12.));
    let incision=mix(.018,.030,fine);
    return vec2f(buttress+scale*(.103*(plate-.46)-incision*furrow),furrow);
}

fn deciduous_bark_relief(angle_rad:f32,height_m:f32,radius_m:f32,seed:u32)->vec2f {
    let h=max(height_m,0.);
    let r=max(radius_m,0.);
    let a=angle_rad+6.2831853*rnd(seed+11u);
    let ring=vec2f(cos(a),sin(a));
    let grain=grain3(vec3f(7.*ring,.92*h)+13.*rnd(seed+29u));
    let plate=.5+.5*sin(11.*a+3.5*grain+.7*sin(h+2.*a));
    let root=.5+.5*cos(4.*a+.85*sin(3.*a));
    let folds=.51*r*root*root*exp(-h/max(.06,1.4*r));
    let band=u32(floor(h/1.8));
    let knot_angle=6.2831853*rnd(seed+band*17u);
    let knot_y=1.8*(fract(h/1.8)-.35-.30*rnd(seed+band*17u+1u));
    let knot_x=2.*r*sin(.5*(a-knot_angle))/.066;
    let knot=exp(-knot_x*knot_x-knot_y*knot_y/.014);
    let lips=smoothstep(.53,.8,grain)*smoothstep(.45,.85,plate);
    let scale=min(1.,r/.21);
    return vec2f(folds+scale*(.019*(plate-.5)+.006*lips+.032*knot),1.-smoothstep(.04,.40,plate));
}

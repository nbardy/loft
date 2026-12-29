//@import "../noise/value3.wgsl"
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

    // Two incisions part and meet along a plate. Most of its shoulder is
    // weathered wood: a wrapped, elongated four-octave field breaks the ribs
    // into asymmetric faces, while the shared seam keeps the incisions open.
    let bands=clamp(round(28.*r),7.,18.);
    let phase=bands*a+1.6*sin(3.*a+.28*h)+4.8*drift;
    let fork=smoothstep(.39,.74,grain3(domain*1.37+3.7));
    let seam=min(abs(sin(.5*phase)),abs(sin(.5*phase-1.14*fork)));
    let furrow=1.-smoothstep(.10,.58,seam);
    let q=vec3f(.61*bands*ring,.94*h)+vec3f(.77,-1.29,.63)*drift+9.*rnd(seed+57u);
    let wood=.56*grain3(q)+.27*grain3(2.03*q+2.7)+
             .12*grain3(4.09*q-5.1)+.05*grain3(8.17*q+7.3);
    let plate=clamp(.038*(seam-.46)+.119*(wood-.5),-.055,.055);
    let girth=min(1.,r/.29);
    let scale=girth*(.60+.40*exp(-h/12.));
    let incision=girth*mix(.018,.030,grain3(domain*2.07+.6));
    return vec2f(buttress+scale*plate-incision*furrow,furrow);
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

// Hero redwood, 96 sectors. Both displacement (metres) and cleft mask stop
// at harmonic 22. Only height drives noise and phase drift: warping the angle
// with noise or thresholding a seam would reintroduce higher harmonics.
fn redwood_fluted_bark_displacement(angle_rad:f32,height_m:f32,radius_m:f32,seed:u32)->vec2f {
    let h=max(0.,height_m);
    let r=max(0.,radius_m);
    let a=angle_rad+6.2831853*(rnd(seed+73u)-.5);
    let phase=6.2831853*rnd(seed+23u);
    let lobes=5.+floor(3.*rnd(seed+19u));
    let fold=.5+.5*cos(lobes*a+.35*sin(.6*h+phase));
    // Approximate fold^2.5 by a quadratic/cubic blend. The uneven shoulder
    // adds just one angular harmonic: 3*7+1 = 22.
    let shoulder=.8+.2*cos(a+phase+.24*h);
    let buttress=r*exp(-h/max(.10,2.10*r))*(.10+.48*fold*fold*(.5+.5*fold)*shoulder);

    let domain=vec3f(9.*rnd(seed+3u),.56*h,9.*rnd(seed+57u));
    let drift=grain3(domain)-.5;
    let twist=select(-.04,.04,(seed&1u)!=0u)*h;
    let plate=10.*(a+twist)+3.6*drift;
    // Two cuts separate and rejoin with height. Squaring the raised cosine
    // gives a quartic-flat crown. The local blend costs 2*10+2 harmonics.
    let fork=2.9*smoothstep(.38,.72,grain3(1.25*domain+3.7));
    let cut=.5+.5*cos(plate);
    let split=.5+.5*cos(plate-fork);
    let weight=.5+.45*cos(2.*a+.24*h+phase);
    let v_cleft=mix(cut*cut,split*split,weight);
    let bands=clamp(round(24.*r),10.,16.);
    let fine=min(22.,round(1.92*bands));
    let wood=.34*cos(bands*a+.85*h+phase+drift)+.16*cos(fine*a-1.63*h-2.7*drift);
    let fade=min(1.,r/.29)*(1.-smoothstep(.72,.98,h/17.));
    let relief=fade*(.045*(.5-v_cleft)+.032*wood-.062*v_cleft);
    return vec2f(buttress+relief,v_cleft);
}

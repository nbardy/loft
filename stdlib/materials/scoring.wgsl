// Include after weathered_coat.wgsl for WearDetail. The chart is measured
// in physical units along two orthonormal rest-space axes. Pitch is the
// mean spacing across the drag direction, e.g. .012 for 12 mm.
//
// Half of a symmetric cut in units of trench radius. Height rises from
// -1 at the centre to 0 at the edge, +.5 at the burr, then falls to 0.
// Integrate the three linear pieces over [a,b]. The slope magnitude is
// one on all three. Return slope, height squared, bed and lip integrals.
fn score_half(a:f32,b:f32)->vec4f {
    let start=vec3f(0.,1.,1.5);
    let end=vec3f(1.,1.5,2.);
    let lo=clamp(vec3f(a),start,end);
    let hi=clamp(vec3f(b),start,end);
    let span=hi-lo;
    let h=(.5*(lo+hi)-vec3f(1.,1.,2.))*vec3f(1.,1.,-1.);
    let h2=dot(span,h*h+span*span/12.);
    return vec4f(span.x+span.y-span.z,h2,-span.x*h.x,dot(span.yz,h.yz));
}

fn scored_detail(uv:vec2f,along:vec3f,across:vec3f,pitch:f32,fp:f32)->WearDetail {
    let pixel=max(.0001,fp/pitch);
    // At distance retain the population moments. Each 6x1 cell has
    // E[radius]=.025, E[half length]=1.55 and E[pressure²]=.05693.
    // Each mask integrates to one radius. The squared transverse slope
    // integrates to four radii times the squared taper integral.
    let coverage=.025*1.75*1.55/6.;
    let energy=4.*.025*.056933333*(5./3.)*1.55/6.;
    if pixel>=.36 {return WearDetail(vec3f(0.),energy,coverage,coverage);}

    // Stagger rows and keep each rotated stroke, including its half-pixel
    // filter margin, inside its cell. Only one candidate per evaluation.
    let q=uv/pitch;
    let row=floor(q.y);
    let grid=vec2f(q.x/6.+.618034*row,q.y);
    let key=vec2u(vec2i(floor(grid)));
    var bits=(key.x*0x45d9f3bu) ^ (key.y*0x119de1f3u) ^ 16831u;
    bits=(bits^(bits>>16u))*0x7feb352du;
    bits=(bits^(bits>>15u))*0x846ca68bu;
    let rand=unpack4x8unorm(bits^(bits>>16u));
    let shape=unpack4x8unorm(bits*0x9e3779b9u);
    let p=(fract(grid)-.5)*vec2f(6,1)-(rand.xy-.5)*vec2f(1.04,.2);
    let axis=normalize(vec2f(1.,.11*(rand.z-.5)));
    let side=vec2f(-axis.y,axis.x);
    let x=dot(p,axis);
    let y=dot(p,side);
    let extent=1.+1.1*rand.w;
    let radius=.016+.018*shape.x;
    let pressure=.12+.22*shape.y;
    let fade=smoothstep(.19,.36,pixel);
    if abs(x)>extent+.5*pixel || abs(y)>2.*radius+.5*pixel {
        return WearDetail(vec3f(0.),fade*energy,fade*coverage,fade*coverage);
    }

    // Box filter in stroke coordinates. The longitudinal envelope is
    // flat over the middle three quarters and linear at the two ends.
    let cap=.25*extent;
    let t=extent-abs(x);
    let lo=clamp(t-.5*pixel,0.,cap);
    let hi=clamp(t+.5*pixel,0.,cap);
    let plateau=saturate((t+.5*pixel-cap)/pixel);
    let ramp=(hi-lo)/pixel;
    let mid=.5*(lo+hi)/cap;
    let taper=plateau+ramp*mid;
    let taper2=plateau+ramp*(mid*mid+(hi-lo)*(hi-lo)/(12.*cap*cap));

    let a=(y-.5*pixel)/radius;
    let b=(y+.5*pixel)/radius;
    let pos=score_half(a,b);
    let neg=score_half(-b,-a);
    let m=(pos+neg)*(radius/pixel);
    let height=.5*m.w-m.z;
    let dx=-sign(x)*ramp*radius/cap*height;
    let dy=taper*(pos.x-neg.x)*(radius/pixel);
    let slope=pressure*(dx*axis+dy*side);
    let support=(clamp(b,-2.,2.)-clamp(a,-2.,2.))*(radius/pixel);
    let slope2=pressure*pressure*(ramp*radius*radius/(cap*cap)*m.y+taper2*support);
    // Blend raw moments before subtracting the visible gradient energy.
    let mean=(1.-fade)*slope;
    let variance=max(0.,mix(slope2,energy,fade)-dot(mean,mean));
    let masks=mix(taper*m.zw,vec2f(coverage),fade);
    return WearDetail(mean.x*along+mean.y*across,variance,masks.x,masks.y);
}

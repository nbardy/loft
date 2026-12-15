// Include noise/value3.wgsl and noise/grad_deriv.wgsl. UV, spacing, height
// amplitude and pixel width share one unit. x is the signed height (use it
// for related pigment or roughness), yz the resolved physical slope and w
// the rejected slope variance, before the half trace in wear_finish.
fn stock_grain(uv:vec2f,spacing:vec2f,height:f32,fp:f32)->vec4f {
    let scale=height/spacing;
    let keep=1.-smoothstep(.25,1.,fp/min(spacing.x,spacing.y));
    // Same quintic field and per-axis slope moment as micro_filter.wgsl.
    let lost=(3620./4851.)*dot(scale,scale)*(1.-keep*keep);
    if keep==0. {return vec4f(0.,0.,0.,lost);}
    // Keep directed stock aligned. A square grain has no preferred
    // direction, so rotate it off the chart axes and pull back the slope.
    let roundGrain=spacing.x==spacing.y;
    let q=select(uv,NOISE_ROT*uv,roundGrain);
    var jet=noised2(q/spacing);
    jet=vec3f(jet.x,select(jet.yz,transpose(NOISE_ROT)*jet.yz,roundGrain));
    return vec4f(keep*height*(2.*jet.x-1.),keep*scale*(2.*jet.yz),lost);
}

// A chart can span many identical tiles. Break their phase with two
// smooth, non-periodic offsets. Keep the deformation gradient with the
// coordinates. Using only the offset makes highlights slide across pits.
// Include weathered_coat.wgsl for wear_detail. XY is an unrolled surface.
fn wear_chart(uv:vec2f,period:f32,fp:f32)->WearDetail {
    let q=uv*(2.13/period);
    let x=noised2(q+vec2f(7.8,29.));
    let y=noised2(q+vec2f(14.,-.65));
    let j=mat2x2f(vec2f(1,0)+.19*vec2f(x.y,y.y),vec2f(0,1)+.19*vec2f(x.z,y.z));
    let scale2=.5*(dot(j[0],j[0])+dot(j[1],j[1]));
    let st=uv+(.19/2.13)*period*(vec2f(x.x,y.x)-.5);
    var d=wear_detail(vec3f(st,0),vec3f(0,0,1),period,fp*sqrt(scale2));
    d.slope=vec3f(transpose(j)*d.slope.xy,0.);
    d.variance*=scale2;
    return d;
}

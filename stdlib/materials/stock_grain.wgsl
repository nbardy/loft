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

// Adapt Continuum's triangular sampling to isotropic pits on an unrolled
// chart. At half-period spacing a patch ends before its own tile repeats.
// Neighbouring triangles share vertex keys. Squaring their weights keeps
// each cluster local without introducing a hard transition between patches.
// Include weathered_coat.wgsl. Keep directed tool marks in their own chart.
fn wear_chart(uv:vec2f,period:f32,fp:f32)->WearDetail {
    let q=uv/period;
    let grid=2.*vec2f(q.x-.577350269*q.y,1.154700538*q.y);
    let cell=vec2i(floor(grid));
    let f=fract(grid);
    let upper=f.x+f.y>1.;
    let corner=select(vec2i(0),vec2i(1),upper);
    let b=vec3f(abs(1.-f.x-f.y),select(f,1.-f,upper));
    let w=b*b/dot(b,b);
    let lod=clamp(log2(max(1.,fp*(512./period))),0.,9.);
    var sum=vec4f(0.);
    for(var i=0u;i<3u;i++){
        let side=select(vec2i(1,0),vec2i(0,1),i==2u);
        let id=bitcast<vec2u>(cell+select(side,corner,i==0u));
        let h=hash_u(hash_u(id.x^0x9e3779b9u)^id.y);
        let shift=vec2f(vec2u(h&65535u,h>>16u))/65536.;
        let angle=6.283185307*rnd(h);
        let x=vec2f(cos(angle),sin(angle));
        let rotation=mat2x2f(x,vec2f(-x.y,x.x));
        let t=wear_sample(rotation*q+shift,lod);
        // Pull back each mean before mixing. Rotation preserves the raw
        // squared length. Subtracting per-patch means would lose spread.
        sum+=w[i]*vec4f(transpose(rotation)*t.xy,t.zw);
    }
    let lip=min(1.,5.8*length(sum.xy))*(1.-sum.w);
    return WearDetail(vec3f(sum.xy,0.),max(0.,sum.z-dot(sum.xy,sum.xy)),sum.w,lip);
}

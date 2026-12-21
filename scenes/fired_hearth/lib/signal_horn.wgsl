// Keep the bell fixed to the belt while swinging the narrow end outward.
// The material uses this same guide for the growth rings.
fn bellGuide(t:f32)->vec3f{
    return vec3f(.123+.155*t-.016*sin(3.14159*t),1.11-.294*t,
                 .202-.105*t*t+hornOffset()*t);
}
fn hornChart(p:vec3f)->vec4f{
    let dir=normalize(vec3f(.105,-.294,hornOffset()));
    let t=saturate(mix(dot(p-bellGuide(0.),dir)/.312,(1.11-p.y)/.294,smoothstep(.0,.1,1.11-p.y)));
    return vec4f(p-bellGuide(t),t);
}
fn signalHorn(p:vec3f)->vec2f{
    let chart=hornChart(p);
    let t=chart.w;
    let dir=normalize(vec3f(.105,-.294,hornOffset()));
    let depth=dot(p-bellGuide(0.),dir);
    let r=.006+.026*(1.-t)+.008*exp(-13.*t);
    let shell=length(chart.xyz)-r;
    let bore=length(chart.xyz)-r+.005+.08*max(0.,depth);
    let body=max(max(shell,-depth),min(-bore,.064-depth));
    let rim=length(vec2f(shell,depth-.004))-.003;
    var a=vec2f(min(rim,body),11);
    let tie=abs(t-.254)*.294-.021;
    a=pickNear(a,max(shell-.005,tie),9);
    a=pickNear(a,max(shell-.007,abs(tie)-.002),8);
    let strap=p-vec3f(.15,1.075,.147);
    let hanger=slab(vec3f(strap.x+.17*strap.y,strap.y,strap.z+.47*strap.y),
                    vec3f(.025,.055,.009),.008);
    return pickNear(a,hanger,9);
}

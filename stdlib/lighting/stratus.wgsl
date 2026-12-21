// One optically thin deck at a physical altitude. Sky and sun queries
// use the same advected pattern. A noise library supplying rnd is needed.
fn stratus_noise(p:vec2f)->f32 {
    let cell=bitcast<vec2u>(vec2i(floor(p)));
    let h=cell.x*0x8da6b343u+cell.y*0xd8163841u;
    let d=fract(p);
    let t=d*d*(3.-2.*d);
    let lo=mix(rnd(h),rnd(h+0x8da6b343u),t.x);
    let hi=mix(rnd(h+0xd8163841u),rnd(h+0xd8163841u+0x8da6b343u),t.x);
    return mix(lo,hi,t.y);
}
// deck = peak vertical optical depth, height, width, crosswind offset
fn stratus_column(xz:vec2f,deck:vec4f,drift:vec2f)->f32 {
    let p=(xz-drift)/deck.z;
    let axis=vec2f(.9701425,-.242535625);
    var q=vec2f(dot(axis,p),dot(vec2f(-axis.y,axis.x),p)+deck.w/deck.z);
    let warp=stratus_noise(q*.218+vec2f(11.5,-3.3))-.5;
    q.y+=1.43*warp+.235*stratus_noise(q*.89);
    let body=stratus_noise(q*vec2f(.224,1.));
    let middle=stratus_noise(q*vec2f(.666,2.673)+vec2f(2.3,9.84));
    let line=stratus_noise(q*vec2f(1.81,8.123)+vec2f(17.1,-4.2));
    let grain=stratus_noise(q*vec2f(6.24,18.67));
    let density=.56*body+.252*middle+.127*line+.061*grain;
    return deck.x*smoothstep(.397,.728,density);
}
fn stratus_hit(p:vec3f,ray:vec3f,deck:vec4f)->vec2f {
    return p.xz+ray.xz*((deck.y-p.y)/max(ray.y,.008));
}
fn stratus_beam(p:vec3f,ray:vec3f,deck:vec4f,drift:vec2f)->f32 {
    if deck.x<=0. || p.y>=deck.y || ray.y<=0. {return 1.;}
    let xz=stratus_hit(p,ray,deck);
    // At grazing incidence the long path samples the mean of many
    // columns. Avoid a singular moving shadow at the horizon.
    let depth=mix(deck.x*.32,stratus_column(xz,deck,drift),smoothstep(.008,.049,ray.y));
    return exp(-depth/max(.008,ray.y));
}

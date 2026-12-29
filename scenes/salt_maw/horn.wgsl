// Four properties of growing horn share the same support. Only the
// circumference wraps. Wrapping s would stamp the same break four times
// down the back. Use the Continuum integer mixer on all four corners.
fn horn_stock(turn:f32,row:f32,count:u32)->vec4f {
    let p=vec2f(fract(turn)*f32(count),row);
    let x=u32(p.x)%count;
    let y=bitcast<u32>(i32(floor(row)));
    let next=(x+1u)%count;
    var h=vec4u(x,next,x,next)+vec4u(y,y,y+1u,y+1u)*count+vec4u(count*0x9e3779b9u);
    h=(h^(h>>vec4u(16u)))*0x7feb352du;
    h=(h^(h>>vec4u(15u)))*0x846ca68bu;
    h^=h>>vec4u(16u);
    let f=fract(p);
    let w=f*f*(3.-2.*f);
    let lo=mix(unpack4x8unorm(h.x),unpack4x8unorm(h.y),w.x);
    let hi=mix(unpack4x8unorm(h.z),unpack4x8unorm(h.w),w.x);
    return 2.*mix(lo,hi,w.y)-1.;
}

// One continuous chart crosses the leading edge. q.x is length around
// the undeformed neck. q.y increases towards the nose, then into the
// mouth. Four independent properties share the same growth history.
// x = outward height in units of shell relief, y = free edge,
// z = sheltered base, w = thickness of a bundle on the wet side.
fn mantle_layers(q:vec2f)->vec4f {
    let turn=q.x/49.152;
    let u=q.y;
    let grain=horn_stock(turn+.0034*u,u*.126,8u);
    let flex=horn_stock(turn+.007*grain.x+.007*u,u*.373+.23*grain.w,17u);
    let s=u+.53*grain.z+.22*flex.x;
    let run=turn+.0077*grain.y+.003*flex.w;
    let bed=horn_stock(run+.0043*s,s*.52+.17*flex.z,24u);
    let scar=horn_stock(run-.0021*s+.0023*bed.z,s*.31+.12*bed.x,44u);

    // Axial cracks branch as the crown grows over a softer bed. The
    // two fields have different winding and share a curl, no tile line.
    let break_at=bed.x+.37*scar.z+.24*flex.y;
    let mantle=smoothstep(-.29,.19,break_at);
    let shelf=smoothstep(-.14,.27,break_at);
    let toe=4.*shelf*(1.-shelf);
    let loss=smoothstep(-.49,.28,flex.y+.31*grain.x+.14*scar.x);
    let keratin=(.78+.68*loss)*(.72*mantle+.36*toe-.41)
                   +.33*bed.w+.21*scar.x+.15*flex.w;
    // Deepen an interrupted axial seam near the lip. Each end of the
    // groove tapers away before the next one begins.
    let lock=scar.y+.33*bed.x-.21*grain.z;
    let throat=smoothstep(-.77,.31,scar.w+.48*flex.z);
    let crack=throat*exp(-10.*lock*lock);
    let split=saturate(.38+.58*bed.y+.23*scar.y+.21*grain.x);
    let roll=.36*bed.x+.41*scar.x+.24*grain.w-.82*crack+.14;
    let muscle=.29*bed.z+.17*scar.x+.82*(split-.39)-.24*crack;
    let rim=smoothstep(6.36,9.37,u);
    let wet=smoothstep(10.08,13.25,u);
    let lift=mix(mix(keratin,roll,rim),muscle,wet);
    let recess=mix((1.-mantle)*(.56+.44*loss),crack,rim);
    return vec4f(clamp(lift,-1.,1.),mix(toe,split,rim),recess,split);
}

// Half-width grows from the pin to the hem. Use the same material coordinate
// for fluting and edge distance so the gold piping stays sewn to the cloth.
fn gathered_train(p:vec3f,top:f32,pin:f32,width:vec2f,trail:f32,sweep:f32,
                  depth:f32,lift:f32)->vec2f {
    let t=clamp(1.-p.y/top,0.,1.);
    let fan=t*(.68+.32*t);
    let w=mix(width.x,width.y,fan);
    let x=p.x-pin-sweep*fan+.048*sin(5.2*t)*t;
    let u=clamp(x/w,-1.,1.);
    let phase=12.2*u+1.37*sin(4.3*t+2.2*u)+.48*cos(5.8*u+t);
    let ripple=.76*cos(phase)+.24*sin(1.94*phase+.51);
    let wave=depth*(.35+.65*fan)*ripple;
    // Cloth hangs close at the waist, then turns out as its weight settles.
    let fall=trail*(.46*t+.54*t*t*t*t);
    let z=-.211-fall+(.157+.115*t)*u*u+wave;
    let hem=.012+lift*(.62*u*u+.29*u+.046)+.013*(1.+ripple);
    // Roll the fabric under at the ground, rounding the visible gold edge.
    let turn=.036*(1.-smoothstep(0.,.088,p.y-hem));
    let edge=min(w-abs(x),p.y-hem);
    let panel=max(max(-edge,p.y-top),.57*abs(p.z-z-turn)-.007)-.007;
    return vec2f(panel,select(2.,3.,edge<.014));
}

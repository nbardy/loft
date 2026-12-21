// Exact circular displacement between consecutive parallel-transport frames.
// Apply any independent axial twist only to the frame saved for the caller.
fn burrow_step(last:BurrowStation,delta:vec2f,q:f32)->BurrowStation {
    var p=last.origin.xyz;
    var axis=last.axis.xyz;
    var side=last.across.xyz;
    let angle=length(delta);
    let normal=(delta.x*side+delta.y*cross(side,axis))/max(angle,.0000001);
    let a=.5*angle;
    let sinc=select(sin(a)/max(a,.0000001),1.-a*a/6.,a<.001);
    p+=.25*sinc*(cos(a)*axis+sin(a)*normal);
    let rotated=cos(angle)*normal-sin(angle)*axis;
    side+=dot(side,normal)*(rotated-normal);
    axis=normalize(cos(angle)*axis+sin(angle)*normal);
    side=normalize(side-dot(side,axis)*axis);
    return BurrowStation(vec4f(p,q),vec4f(axis,delta.x*4.),vec4f(side,delta.y*4.));
}

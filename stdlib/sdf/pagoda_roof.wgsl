// Four hip slopes in folded plan. Return shell distance and distance to
// the raised fascia or hip rib, in the same units as the half span.
fn pagoda_roof(p:vec3f,span:f32,rise:f32,turn:f32)->vec2f {
    let v=abs(p.xz);
    let r=max(v.x,v.y);
    let along=min(v.x,v.y);
    let u=saturate(r/span);
    let s=saturate(along/span);
    let pitch=rise*(1.-u)*(1.-.58*u);
    let tip=turn*s*s*s;
    let y=(p.y-pitch-tip)*.72;
    let edge=r-span;
    let roof=max(abs(y)-.0038,edge)-.0013;
    let fascia=length(vec2f(edge,y))-.0056;
    let rib=max(length(vec2f(.7071*(r-along),y-.003))-.0035,edge);
    return vec2f(roof,min(fascia,rib));
}

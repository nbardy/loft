// Relief in a local board frame. XY is the front, Z points out of the face.
// A narrow bevel leaves a readable lip in grazing light.
fn panelCut(p:vec3f,halfSize:vec2f,depth:f32)->f32 {
    let edge=abs(p.xy)-halfSize+.016;
    let shape=length(max(edge,vec2f(0)))+min(max(edge.x,edge.y),0.)-.016;
    return max(-depth-p.z,(shape-.68*clamp(p.z+depth,0.,depth))*.81);
}

// Fold one petal sector out of eight around the central boss.
fn lotusRelief(p:vec3f,r:f32,lift:f32)->f32 {
    let q=p/r;
    let a=atan2(q.y,q.x);
    let t=a-.78539816*round(a*1.27323954);
    let radial=length(q.xy);
    let petal=vec2f(radial*cos(t)-.585,radial*sin(t));
    let leaf=length(vec3f(petal*vec2f(.54,1.),q.z-.036*lift))-.181;
    let boss=length(vec3f(q.xy*.83,q.z-.087*lift))-.26;
    let wire=length(vec2f(radial-.957,q.z))-.049;
    return r*min(min(leaf,boss),wire);
}

fn column_at(i:u32,tick:u32,x:f32)->f32 {
    let j=240u*tick;
    return mix(Tension[j+i],Tension[j+(i+1u)%240u],x);
}
fn rest_on_bank(p:Node,t:f32)->Node {
    if leaping() || t<=6.75 || t>=10.67 || p.uv.y<= -7. || {{SAG}}()<=0. {return p;}
    let u=240.*fract(p.uv.x/TAU);
    let i=u32(u)%240u;
    let x=fract(u);
    let v=t*24.-156.;
    let tick=u32(v);
    let y=fract(v);
    let a=column_at(i,tick-1u,x);
    let b=column_at(i,tick,x);
    let c=column_at(i,tick+1u,x);
    let d=column_at(i,tick+2u,x);
    let shift=mix(b,c,smoothstep(0.,1.,y))+.5*y*(1.-y)*mix(c-a,d-b,y);
    return Node(p.pos+vec4f(0,lever(p.uv.y)*shift,0,0),p.uv);
}

const BITE=vec2f(-31.5,1.1);
fn sand_base(xz:vec2f)->f32 {
    let lee=xz.y+.22*xz.x+5.5*sin(.064*xz.x)+5.*grain3(vec3f(xz*.045,2.8));
    let far=smoothstep(16.,72.,length(xz));
    let swell=sin(.148*lee)+.34*sin(.296*lee-.65)+.12*sin(.444*lee-1.2);
    let dune_line=grain3(vec3f(xz*vec2f(.032,.058),5.1))-.5;
    return .17+(.36+far*2.6)*swell+(.7+4.5*far)*dune_line+.18*grain3(vec3f(xz*.34,2.));
}
// The ballistic carrier and footprint use the same directional clusters.
// Drag relaxes the wind-relative speed with a 1.6 second time constant.
fn wind_time(age:f32)->f32 {return age-1.6*(1.-exp(-age/1.6));}
fn sector(a:f32)->f32 {return .5+.5*sin(8.*a+2.*sin(5.*a));}
fn returning(xz:vec2f,climate:vec4f,late:f32)->f32 {
    let d=xz-climate.xy*wind_time(mix(2.,3.2,late));
    let a=atan2(d.y,d.x+.000001);
    let plume=sector(a);
    let flight=2.*(7.5+10.*plume)/9.81;
    let dr=(length(d)-6.25-climate.z*6.75*flight)/(2.1+1.15*flight);
    let fringe=.7+.6*grain3(vec3f(d*.25,2.6));
    return (.18+.82*mix(1.-plume,plume,late))*exp(-.5*dr*dr)*fringe;
}
fn sand_weights(xz:vec2f,climate:vec4f)->vec4f {
    let q=vec2f(xz.x+.18*xz.y,xz.y)/vec2f(6.5,5.25);
    let up=exp(-.5*dot(q,q))*(.73+.47*grain3(vec3f(xz*.13,0)));
    let b=xz-BITE;
    let angle=atan2(b.y,b.x+.000001);
    let opening=1.+climate.w*(.225*sin(3.*angle+.45)+.094*cos(7.*angle));
    let axis=vec2f(b.x-.25*b.y,b.y)/vec2f(5.,3.61);
    let bite=exp(-.5*dot(axis,axis)/(opening*opening));
    return vec4f(up,returning(xz,climate,0.),returning(xz,climate,1.),bite);
}

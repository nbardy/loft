// Control net ordered [v][u]. Adjacent equally parameterized patches attain
// C2 (hence G2 at regular points) when their shared edge and first two forward
// differences agree. Convert four successive uniform spline rows to Bernstein
// controls, then advance the window by one row for exactly that construction.
alias CarPatch = array<array<vec3f,4>,4>;
fn car_span(a:vec3f,b:vec3f,c:vec3f,d:vec3f)->array<vec3f,4>{
    return array<vec3f,4>((a+4.*b+c)/6.,(2.*b+c)/3.,(b+2.*c)/3.,(b+4.*c+d)/6.);
}
fn car_bernstein(t:f32)->vec4f {
    let s=1.-t;
    return vec4f(s*s*s,3.*s*s*t,3.*s*t*t,t*t*t);
}
struct BezierRow { p0:vec3f, p1:vec3f, p2:vec3f, p3:vec3f }
alias loft_type_BezierRow=BezierRow;
fn car_row(r:array<vec3f,4>)->BezierRow { return BezierRow(r[0],r[1],r[2],r[3]); }
fn car_curve(row:BezierRow,w:vec4f)->vec3f { return w.x*row.p0+w.y*row.p1+w.z*row.p2+w.w*row.p3; }
const car_tau=6.283185307;
fn car_tire(angle:f32,section:f32,radius:f32,rim:f32,half_width:f32)->vec3f {
    let p=vec2f(cos(section*car_tau),sin(section*car_tau));
    let q=sign(p)*pow(abs(p),vec2f(.61));
    let r=mix(rim,radius,.5+.5*q.x);
    return vec3f(r*vec2f(cos(angle),sin(angle)),half_width*q.y);
}
// A swept blade has a broad root, waisted shank and an eight-sided beveled edge.
fn car_spoke(index:f32,count:f32,t:f32,section:f32,radius:f32)->vec3f {
    let a=car_tau*index/count+.21*t*t;
    let axis=vec2f(cos(a),sin(a));
    let p=section*car_tau;
    let bevel=sign(vec2f(cos(p),sin(p)))*pow(abs(vec2f(cos(p),sin(p))),vec2f(.43));
    let width=.035+.060*(1.-t)*(1.-t)+.026*t*t*t;
    return radius*vec3f(axis*mix(.18,.98,t)+vec2f(-axis.y,axis.x)*width*bevel.x,
                         .13+.12*t*t+.044*bevel.y);
}
// Annular hat, two rotor faces and cylindrical edge, closed in meridian order.
fn car_rotor(angle:f32,section:f32,radius:f32,half_width:f32)->vec3f {
    let profile=array<vec2f,5>(vec2f(.28,1),vec2f(1,1),vec2f(1,-1),vec2f(.28,-1),vec2f(.28,1));
    let s=clamp(section,0.,1.)*4.;
    let i=min(3u,u32(s));
    let q=mix(profile[i],profile[i+1u],s-f32(i));
    return vec3f(q.x*radius*vec2f(cos(angle),sin(angle)),half_width*q.y);
}

// Shape operations and surface response shared by still and moving field shots.
// Origin-centered outer bound shared by the camera and secondary rays.
// Zero leaves transport unbounded for callers without a declared sphere.
var<private> fieldRadius:f32;
// A camera with a tight escape bound can spend the saved work on
// unresolved film rays. Zero keeps the original walk budget.
var<private> filmExtraSteps:i32;
fn rot(p:vec2f,a:f32)->vec2f {return p*cos(a)+vec2f(-p.y,p.x)*sin(a);}
fn sq(x:f32)->f32 {return x*x;}
fn soft(a:f32,b:f32,k:f32)->f32 {
    let t=max(k-abs(a-b),0.)/k;
    return min(a,b)-k*t*t*t/6.;
}
fn carve(a:f32,b:f32,k:f32)->f32 {return -soft(-a,b,k);}
fn oval(p:vec3f,r:vec3f)->f32 {
    let q=p/r;
    let k=length(q);
    return (k-1.)*k/max(length(q/r),.0001);
}
fn rail(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let m=b-a;
    let u=clamp(dot(p-a,m)/dot(m,m),0.,1.);
    return length(p-a-u*m)-mix(r,s,u);
}
fn rect3(p:vec3f,r:vec3f,c:f32)->f32 {
    let d=abs(p)-r+c;
    return length(max(d,vec3f(0)))+min(0.,max(d.x,max(d.y,d.z)))-c;
}
fn nearPart(a:vec2f,d:f32,id:f32)->vec2f {return select(a,vec2f(d,id),d<a.x);}
struct Coat { color:vec3f, n:vec3f, rough:f32, metal:f32, glow:vec3f }
// Broad sources widen the GGX lobe. The reflected sky stands in for distant geometry.
fn direct(c:Coat,v:vec3f,l:vec3f,width:f32)->vec3f {
    let h=normalize(l+v);
    let nv=max(.01,dot(c.n,v));
    let nl=saturate(dot(c.n,l));
    let nh=saturate(dot(c.n,h));
    let a2=min(1.,sq(sq(c.rough))+width*width);
    let d=a2/sq(1.+(a2-1.)*nh*nh);
    let k=.5*sqrt(a2);
    let g=.25/max(.001,mix(nv,1.,k)*mix(nl,1.,k));
    let f=mix(vec3f(.038),c.color,c.metal);
    let fres=mix(f,vec3f(1),pow(1.-saturate(dot(v,h)),5.));
    return nl*(c.color*(1.-c.metal)*(1.-fres)+fres*d*g);
}

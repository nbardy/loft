// A two-sided lamina in metres. t follows the midrib, x crosses its two wings.
// Sample the midrib column and every tooth station when tessellating.
struct LeafPoint { p:vec3f, n:vec3f }
alias loft_type_LeafPoint=LeafPoint;
fn cambered_leaf(root:vec3f,axis:vec3f,wing:vec3f,length_m:f32,width_m:f32,
                 droop:f32,roll:f32,teeth:f32,uv:vec2f)->LeafPoint {
    let t=uv.y;let x=2.*uv.x-1.;let ax=normalize(axis);
    let side=normalize(wing-ax*dot(wing,ax));let up=normalize(cross(ax,side));
    let phase=roll*(t-.20);
    let across=cos(phase)*side+sin(phase)*up;
    let crown=cos(phase)*up-sin(phase)*side;
    let rim=1.-teeth*(.5+.5*cos(25.13274*t))*abs(x);
    let span=width_m*pow(max(.00004,sin(3.141593*pow(t,.83))),.81);
    let ridge=.26*(1.-abs(x))-.19*x*x;
    let q=root+length_m*(ax*t+vec3f(0,-droop*t*t,0))+
          span*(x*across*rim+crown*ridge+ax*(.11*x*x+.14*(1.-rim)));
    let along=normalize(ax-vec3f(0,2.*droop*t,0));
    let slope=-.26*sign(x)-.38*x;
    return LeafPoint(q,normalize(cross(along,across+crown*slope)));
}

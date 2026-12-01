struct ShrubCane { root:vec3f, arch:f32, heading:vec3f, leaf_length:f32, seed:u32 }
struct ShrubPoint { p:vec3f, normal:vec3f, age:f32 }
alias loft_type_ShrubCane=ShrubCane;
alias loft_type_ShrubPoint=ShrubPoint;
fn shrub_random(key:u32)->f32 {
    var x=key*747796405u+2891336453u;
    x=((x>>((x>>28u)+4u))^x)*277803737u;
    return f32(((x>>22u)^x)>>8u)/16777216.;
}
fn shrub_spine(c:ShrubCane,t:f32)->vec3f {
    return c.root+t*c.heading+vec3f(0,4.*c.arch*t*(1.-t),0);
}
fn shrub_axis(c:ShrubCane,fork:u32)->ShrubCane {
    if fork==0u {return c;}
    let k=c.seed+131u*fork;
    let t=(f32(fork)-.60+.3*shrub_random(k))/8.3;
    let up=vec3f(0,1,0);
    let tangent=normalize(c.heading+up*(4.*c.arch*(1.-2.*t)));
    let side=normalize(cross(tangent,select(up,vec3f(1,0,0),abs(tangent.y)>.98)));
    let hand=select(-1.,1.,(fork&1u)==0u);
    let reach=length(c.heading)*(.21+.19*shrub_random(k+1u))*(1.-.46*t);
    return ShrubCane(shrub_spine(c,t),reach*(.08+.11*shrub_random(k+3u)),
        reach*normalize(tangent*.51+hand*side+up*(.13+.85*shrub_random(k+2u))),
        c.leaf_length,k);
}
fn shrub_surface(cane:ShrubCane,fork:u32,organ:u32,uv:vec2f)->ShrubPoint {
    let c=shrub_axis(cane,fork);
    let t=select((f32(organ)-.60)/7.1,uv.y,organ==0u);
    let origin=shrub_spine(c,t);
    let up=vec3f(0,1,0);
    let axis=normalize(c.heading+up*(4.*c.arch*(1.-2.*t)));
    let across=normalize(cross(axis,select(up,vec3f(1,0,0),abs(axis.y)>.98)));
    let key=c.seed+29u*organ;
    let age=shrub_random(key+11u);
    if organ==0u {
        let a=6.2831853*uv.x;
        let normal=across*cos(a)+cross(axis,across)*sin(a);
        let radius=length(c.heading)*select(.008,.010,fork!=0u)*mix(1.,.07,t);
        return ShrubPoint(origin+radius*normal,normal,age);
    }
    let hand=select(-1.,1.,(organ&1u)!=0u);
    let along=normalize(.42*axis+hand*across+up*(.51-age*.95));
    let tilt=(shrub_random(key+1u)-.5)*1.28;
    let side=normalize(cross(up,along)*cos(tilt)+cross(along,normalize(cross(up,along)))*sin(tilt));
    let normal=normalize(cross(along,side));
    let s=uv.y; let u=2.*uv.x-1.;
    let l=c.leaf_length*(.67+.64*age);
    let width=.34*l*pow(max(0.,sin(3.14159265*pow(s,.85))),.86);
    let p=origin+l*(along*s-up*.22*s*s)+width*(side*u+normal*(.18*(1.-abs(u))-.13*u*u));
    return ShrubPoint(p,normalize(normal+side*(.22*u)+along*.34*s),age);
}

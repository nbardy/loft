struct Frond { root:vec3f, arch:f32, heading:vec3f, width:f32, side:vec3f, age:f32 }
struct FrondPoint { p:vec3f,normal:vec3f,n_macro:vec3f,uv:vec2f }
alias loft_type_Frond=Frond;
alias loft_type_FrondPoint=FrondPoint;
fn fr_rachis(f:Frond,t:f32)->vec3f {
    return f.root+t*f.heading+vec3f(0,(4.*t*(1.-t)*f.arch-.25*length(f.heading)*f.age*t*t),0);
}
fn fr_tangent(f:Frond,t:f32)->vec3f {
    return normalize(f.heading+vec3f(0,4.*(1.-2.*t)*f.arch-.5*length(f.heading)*f.age*t,0));
}
fn frond_card(f:Frond,part:u32,pairs:u32,cedar:bool,uv:vec2f,shell:vec3f,transfer:f32)->FrondPoint {
    let u=2.*uv.x-1.; let t=uv.y;
    var p:vec3f; var across=f.side; var d:vec3f;
    if part==0u {
        d=fr_tangent(f,t); across=normalize(across-d*dot(d,across));
        p=fr_rachis(f,t)+across*u*(.024*f.width*(1.-.85*t));
    } else {
        let k=(part-1u)/2u; let hand=select(-1.,1.,(part&1u)!=0u);
        let at=.10+.87*(f32(k)+.27+.27*hand)/f32(pairs);
        d=fr_tangent(f,at); let s=normalize(across-dot(across,d)*d)*hand;
        let reach=f.width*pow(max(.001,sin(3.141593*pow(at,.78))),.73)*(1.14-.60*at);
        let run=normalize(s+d*(.25+.54*at));
        across=normalize(d-run*dot(run,d));
        let face=normalize(cross(across,run))*hand;
        let w=select(.48,.68,cedar)*length(f.heading)/f32(pairs);
        let width=w*pow(max(0.,sin(3.141593*pow(max(t,.00001),.67))),.85);
        let down=vec3f(0,-1,0)*reach*select(.13,.56,cedar);
        p=fr_rachis(f,at)+run*reach*t + down*t*t
           +across*(width*u+reach*.15*t*t)+face*width*.38*(1.-abs(u));
        d=normalize(run*reach+2.*t*(down+.15*reach*across));
    }
    var n=normalize(cross(across,d)); if n.y<0. {n=-n;}
    n=normalize(n+.20*u*across);
    let proxy=normalize(shell);
    return FrondPoint(p,n,normalize(mix(n,proxy,clamp(transfer,0.,.95))),vec2f(u,t));
}

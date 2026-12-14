// Shared between the indirect live draw and the field renderer. The facet
// scale follows the coal, while heat changes its temperature and gas jet.
fn coalRadius(zoom:f32,id:f32,scale:f32)->f32 {
    return clamp(.0037*zoom*(.68+.7*fract(.75487766*id)),1.35*scale,4.25*scale);
}
fn coalAxis(centerPx:vec2f,id:f32,t:f32)->vec2f {
    let d=normalize(centerPx+vec2f(.00001,0));
    let slope=.91*(fract(id*.56984)-.5)+.16*sin(8.*t+id);
    return normalize(d+slope*vec2f(-d.y,d.x));
}
fn coalColor(q:vec2f,r:f32,energy:f32,id:f32,t:f32)->vec3f {
    if energy<=0. {return vec3f(0.);}
    let seed=fract(.618034*id);
    let age=t*(2.9+1.8*seed)+13.*seed;
    let beat=fract(age);
    let bend=sin(6.283185*beat);
    let flicker=.84+.16*bend;
    let heat=sqrt(energy)*flicker;
    let chip=abs(q.x*.72-.07)+abs(q.y+.27*q.x)+.17*abs(q.y-.42*q.x);
    let axis=abs(q.y+.15*q.x-.085);
    let facet=saturate(.5+(1.-chip)*r);
    let crack=saturate(.5+(.16-axis)*r)*facet;
    let dist2=dot(q,q);
    let body=(.58+.68*heat)*facet+.66*crack;
    let lobe=1./(1.+.58*dist2);
    var red=body+.49*lobe*lobe+.10*max(0.,lobe-.014);
    var gold=(.08+.52*heat)*facet+.68*crack;
    var white=.16*crack;
    if q.x>0. && energy>.014 {
        // Curl the hot tongue. The two fragments peel off its sides and
        // continue past the flame tips with independent flight times.
        let u=q.x/(1.7+heat*(3.7+2.9*seed));
        if u<1. {
            let gas=abs(q.y-u*(.74*bend+.27*sin(10.*u-12.57*beat)));
            let tongue=saturate(.5+((1.-u)*.68-gas)*r)*(1.-u*u);
            red+=tongue*1.31;
            gold+=tongue*(.14+.29*heat)*(1.-u);
        }
        for(var k=0u;k<2u;k++) {
            let a=fract(age+f32(k)*.47);
            let side=select(-1.,1.,k==1u);
            let v=q.y-side*q.x*(.13+.24*seed+.17*a);
            let d=abs(q.x-(1.2+8.9*a))*.34+abs(v);
            let shard=saturate(.56+(.27-d)*r)*(1.-a*a);
            red+=1.45*shard;
            gold+=.58*shard;
            white+=.10*shard;
        }
    }
    return vec3f(red*heat*1.55,gold*heat*heat,white*energy);
}
// Four radial bands of actual emission illuminate the recessed windings.
fn intakeTint(rgb:vec3f,row:f32,sector:f32,rings:vec4f)->vec3f {
    let u=min(2.999,max(0.,row*.0118-.13));
    let k=u32(u);
    let heat=mix(rings[k],rings[k+1u],fract(u));
    let f=heat*(.8+.35*sector)+.12*sector;
    return rgb*vec3f(.55+1.63*f,.56+.41*f,.62+.07*f)
        +vec3f(.096,.013,.001)*f;
}

// A rain-dark cloister, in metres. The wick's visible radiance and the lamp's
// point intensity are separate scene inputs. Cage, louvers and masonry cast
// actual shadow rays. id zero terminates a ray at its caller's distance limit.
const scene_far = 18.0;
const scene_majorant = 0.38;
const scene_scatter_albedo = vec3f(0.86,0.90,0.94);
const scene_light_count = 1u;
const LAMP = vec3f(-0.69,0,0);
fn scene_light(index: u32) -> CinemaLight {
    return CinemaLight(LAMP+vec3f(0,0.92,0),vec3f(4.9,1.65,0.32));
}
fn scene_extinction(p: vec3f) -> f32 {
    let curl = 0.5+0.5*sin(1.8*p.x-0.6*p.z+1.1*sin(1.4*p.y+0.8*p.z));
    let layer = exp(-0.71*max(0.0,p.y));
    // Mist blowing across the threshold leaves clear air deep in the arcade.
    let bank = exp(-0.86*abs(p.z+0.3*sin(1.7*p.x)-0.12*p.x));
    return scene_majorant*(0.026+0.974*bank*layer*(0.45+0.55*curl));
}
fn scene_sky(d: vec3f) -> vec3f {
    return mix(vec3f(.0015,.005,.013),vec3f(.031,.081,.17),smoothstep(-.15,.93,d.y));
}

fn ellipsoid(o: vec3f, d: vec3f, c: vec3f, r: vec3f, id: u32, h: ptr<function,CinemaHit>) {
    let q = (o-c)/r; let v = d/r;
    let a = dot(v,v); let b = dot(q,v);
    let disc = b*b-a*(dot(q,q)-1);
    if disc<=0 { return; }
    let root = sqrt(disc);
    var t = (-b-root)/a;
    if t<0.0001 { t=(-b+root)/a; }
    if t>0.0001 && t<(*h).t { *h=CinemaHit(t,normalize((q+t*v)/r),id); }
}

// Clip against the eight tapered side planes and two caps. Radii are
// apothems. Keep the exit face as well for rays starting inside a solid.
fn octagon(o: vec3f, d: vec3f, y0: f32, y1: f32, r0: f32, r1: f32, id: u32, h: ptr<function,CinemaHit>) {
    let k=(r1-r0)/(y1-y0);
    var lo=-1e6; var hi=(*h).t; var entry=vec3f(0); var exit_n=vec3f(0);
    let dirs = array<vec2f,8>(vec2f(.92388,.38268),vec2f(.38268,.92388),
        vec2f(-.38268,.92388),vec2f(-.92388,.38268),vec2f(-.92388,-.38268),
        vec2f(-.38268,-.92388),vec2f(.38268,-.92388),vec2f(.92388,-.38268));
    for (var j=0; j<10; j++) {
        var n=vec3f(0,-1,0); var offset=-y0;
        if j<8 { let v=dirs[j]; n=vec3f(v.x,-k,v.y); offset=r0-k*y0; }
        if j==9 { n=vec3f(0,1,0); offset=y1; }
        let den=dot(n,d); let num=offset-dot(n,o);
        if abs(den)<1e-7 { if num<0 { return; } continue; }
        let t=num/den;
        if den<0 && t>lo { lo=t; entry=n; }
        if den>0 && t<hi { hi=t; exit_n=n; }
        if hi<max(lo,0.0001) { return; }
    }
    if lo>0.0001 && lo<(*h).t { *h=CinemaHit(lo,normalize(entry),id); }
    else if hi>0.0001 && hi<(*h).t { *h=CinemaHit(hi,normalize(exit_n),id); }
}

fn rod(o: vec3f, d: vec3f, a: vec3f, b: vec3f, r: f32, id: u32, h: ptr<function,CinemaHit>) {
    let axis=normalize(b-a); let q=o-a;
    let m=q-axis*dot(q,axis); let v=d-axis*dot(d,axis);
    let aa=dot(v,v); let bb=dot(m,v);
    let disc=bb*bb-aa*(dot(m,m)-r*r);
    if aa<1e-8 || disc<=0 { return; }
    let t=(-bb-sqrt(disc))/aa;
    let s=dot(q+d*t,axis);
    if t>0.0001 && t<(*h).t && s>=0 && s<=length(b-a) {
        *h=CinemaHit(t,normalize(m+t*v),id);
    }
}

fn lantern(o: vec3f, d: vec3f, shadow: bool, h: ptr<function,CinemaHit>) {
    // All the metalwork fits in this box. Most camera and bounce rays skip it.
    let inv=1/select(vec3f(1e-12),d,abs(d)>vec3f(1e-12));
    let a=(vec3f(-.61,0,-.61)-o)*inv; let b=(vec3f(.61,2.12,.61)-o)*inv;
    let near=min(a,b); let far=max(a,b);
    if max(0.0,max(near.x,max(near.y,near.z)))>min((*h).t,min(far.x,min(far.y,far.z))) { return; }

    // A basalt foot carries a spun bronze reservoir and an inset wick.
    octagon(o,d,0,.065,.47,.47,3u,h);
    octagon(o,d,.065,.26,.45,.40,3u,h);
    octagon(o,d,.26,.30,.43,.43,5u,h);
    octagon(o,d,.30,.36,.35,.26,2u,h);
    octagon(o,d,.36,.53,.26,.34,2u,h);
    octagon(o,d,.53,.57,.35,.35,5u,h);
    octagon(o,d,.57,.63,.34,.29,2u,h);
    octagon(o,d,.63,.69,.15,.105,5u,h);
    octagon(o,d,.69,.78,.090,.085,2u,h);

    // Flared staves leave real apertures between the oil cup and its hood.
    let legs=array<vec2f,6>(vec2f(.866,.5),vec2f(0,1),vec2f(-.866,.5),
                              vec2f(-.866,-.5),vec2f(0,-1),vec2f(.866,-.5));
    for (var j=0; j<6; j++) {
        let v=legs[j];
        let foot=vec3f(v.x*.276,.58,v.y*.276);
        let crown=vec3f(v.x*.405,1.43,v.y*.405);
        rod(o,d,foot,crown,.017,2u,h);
        ellipsoid(o,d,crown,vec3f(.033,.035,.033),5u,h);
    }
    // Two perforated side shutters project the flame through three slots.
    // Their folded brass lips cast the same shadows on stone and in the mist.
    for (var side=-1; side<=1; side+=2) {
        if abs(d.x)<1e-7 { break; }
        let t=(f32(side)*.24-o.x)/d.x;
        if t<=.0001 || t>=(*h).t { continue; }
        let p=o+t*d;
        if abs(p.z)>.235 || p.y<.615 || p.y>1.405 { continue; }
        let y=p.y+.10*p.z;
        let gap=min(abs(y-.775),min(abs(y-.935),abs(y-1.125)));
        if gap<.030 && abs(p.z)<.217 { continue; }
        let rim=gap<.039 || abs(p.z)>.224;
        *h=CinemaHit(t,vec3f(f32(side),0,0),select(2u,5u,rim));
    }
    octagon(o,d,1.385,1.425,.435,.452,2u,h);
    octagon(o,d,1.425,1.449,.456,.456,5u,h);
    octagon(o,d,1.449,1.50,.447,.335,2u,h);
    octagon(o,d,1.50,1.59,.332,.30,2u,h);
    octagon(o,d,1.59,1.625,.376,.37,5u,h);
    octagon(o,d,1.625,1.795,.37,.105,2u,h);
    octagon(o,d,1.795,1.84,.11,.084,5u,h);
    ellipsoid(o,d,vec3f(0,1.85,0),vec3f(.077,.061,.077),2u,h);
    // Bent wire pendant, modelled with short brass segments.
    for (var j=0; j<12; j++) {
        let t=f32(j)*0.523598776; let s=t+0.523598776;
        let v=vec3f(.086,.105,.022);
        let center=vec3f(0,1.973,0);
        rod(o,d,center+v*vec3f(cos(t),sin(t),cos(t)),center+v*vec3f(cos(s),sin(s),cos(s)),.012,5u,h);
    }
    if !shadow {
        ellipsoid(o,d,vec3f(.006,.906,0),vec3f(.061,.144,.054),4u,h);
        ellipsoid(o,d,vec3f(.027,1.010,-.005),vec3f(.034,.115,.031),4u,h);
    }
}

fn scene_hit(o: vec3f,d: vec3f,limit: f32,shadow: bool) -> CinemaHit {
    var hit=CinemaHit(limit,vec3f(0),0u);
    if d.y < -1e-6 {
        let t=-o.y/d.y;
        if t>.0001 && t<hit.t { hit=CinemaHit(t,vec3f(0,1,0),1u); }
    }
    lantern(o-LAMP,d,shadow,&hit);
    // Two ranks of pointed arches frame the dark ambulatory. Their spring
    // lines, voussoirs and piers share the same world-space intersections.
    for (var row=0; row<2; row++) {
        let z=-4.5-3.0*f32(row);
        if abs(d.z)<1e-6 { break; }
        let t=(z-o.z)/d.z;
        if t<=.0001 || t>=hit.t { continue; }
        let p=o+t*d;
        let x=abs(fract((p.x+0.36+0.12*p.z)/2.75+.5)*2.75-1.375);
        let height=max(0.0,p.y-1.18);
        let arch=length(vec2f(x+.24,height))-1.10;
        if arch<0 || p.y>3.48 { continue; }
        var id=6u;
        if arch<.12 || abs(p.y-1.18)<.055 || p.y<.18 { id=7u; }
        hit=CinemaHit(t,vec3f(0,0,select(-1.0,1.0,d.z<0)),id);
    }
    if !shadow {
        // Small self-luminous lamps down the cloister make optical bokeh.
        for (var j=0; j<5; j++) {
            let x=-5.0+2.18*f32(j);
            let c=vec3f(x,1.12+.09*cos(f32(j)*3.4),-5.2-.32*f32(j));
            ellipsoid(o,d,c,vec3f(.034,.055,.034),8u,&hit);
            ellipsoid(o,d,c+vec3f(.18,.38,-.7),vec3f(.019),8u,&hit);
        }
    }
    return hit;
}
fn scene_material(id: u32,p: vec3f) -> CinemaMaterial {
    let grain=sin(53*p.x+31*p.y+11*p.z)*sin(37*p.z-17*p.y+9*p.x);
    switch id {
        case 1u: {
            let row=floor(p.z/.79);
            let uv=vec2f(p.x/1.48+row*.38,p.z/.79);
            let edge=min(fract(uv),1-fract(uv))*vec2f(1.48,.79);
            let joint=smoothstep(.002,.019,min(edge.x,edge.y));
            let damp=.5+.5*sin(3.7*p.z+2*sin(2*p.x+1.4*p.z));
            let tile=0.85+0.15*sin(dot(floor(uv),vec2f(54.31,19.77)));
            return CinemaMaterial(vec3f(.040,.054,.068)*(0.5+0.5*joint)*tile*(1+.06*grain),
                vec3f(.025+.085*joint),mix(.48,.13+.16*damp,joint),vec3f(0));
        }
        case 2u: {
            let patina=smoothstep(.3,1.0,sin(11*p.y+sin(p.z*19))*cos(14*p.x+3*p.z));
            return CinemaMaterial(mix(vec3f(.07,.038,.015),vec3f(.031,.064,.059),patina),
                mix(vec3f(.62,.36,.14),vec3f(.12,.14,.13),patina),.28+.15*patina,vec3f(0));
        }
        case 3u: { return CinemaMaterial(vec3f(.083,.093,.099)*(1+.14*grain),vec3f(.046),.40,vec3f(0)); }
        case 4u: { return CinemaMaterial(vec3f(0),vec3f(0),.15,vec3f(26,9.1,1.3)); }
        case 5u: { return CinemaMaterial(vec3f(.036,.021,.01),vec3f(.83,.54,.22),.18,vec3f(0)); }
        case 6u,7u: {
            let mortar=select(1.0,.56,fract(p.y*3.55)<.029);
            let stone=select(vec3f(.047,.060,.085),vec3f(.079,.095,.122),id==7u);
            return CinemaMaterial(stone*mortar,vec3f(.039),.72,vec3f(0));
        }
        case 8u: { return CinemaMaterial(vec3f(0),vec3f(0),.15,vec3f(4.6,1.55,.38)); }
        default: { return CinemaMaterial(vec3f(0),vec3f(0),1,vec3f(0)); }
    }
}

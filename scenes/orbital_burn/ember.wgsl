// The live chamber and field renderer share the same coal. The incandescent
// surface stays compact. Only the hot spot and gas move across its silhouette.
fn coalRadius(zoom:f32,id:f32,scale:f32)->f32 {
    return clamp(.0045*zoom*(.68+.7*fract(.75487766*id)),1.55*scale,4.8*scale);
}
fn coalAxis(id:f32,t:f32)->vec2f {
    let a=6.283185*fract(id*.56984)+.43*sin(4.3*t+id);
    return vec2f(cos(a),sin(a));
}
fn combustion(id:f32,t:f32,energy:f32)->vec4f {
    let seed=fract(.618034*id);
    let flutter=sin((10.+8.*seed)*t+31.*seed);
    let bend=sin((6.+5.*seed)*t+19.*seed);
    return vec4f(seed,flutter,bend,sqrt(energy)*(.91+.09*flutter));
}
fn coalColor(q:vec2f,r:f32,jet:vec4f,inside:bool)->vec3f {
    let d2=dot(q,q);
    if d2>=25. || jet.w<=0. {return vec3f(0.);}
    let heat=jet.w;
    // Perturb the limb separately from the off-centre molten core. A single
    // pixel of coverage at the limb survives both magnification and motion.
    let warp=.12*jet.z*q.x*q.y+(.13*jet.x-.065)*(q.x*q.x-q.y*q.y);
    let cover=saturate(.5+.5*r*(1.-d2-warp));
    let hot=q-vec2f(.19+.11*jet.y,.24*jet.z);
    let point=max(0.,1.-1.32*dot(hot,hot));
    let bead=cover*point*point;
    let gas=q-vec2f(.35+.44*jet.x+.16*jet.y,.45*jet.z);
    let lobe=1./(1.+dot(gas,gas)*.68);
    let halo=(.55*lobe*lobe+.13*max(0.,lobe-.08))*select(1.,.61,inside);
    let pin=select(0.,bead*point*point*heat,inside);
    let edge=1.-d2/25.;
    let veil=select(0.,heat*edge*edge/(1.+.4*d2),inside);
    let red=heat*((.57+.61*heat)*cover+.97*bead+halo+.35*veil);
    let gold=heat*heat*((.11+.25*heat)*cover+.87*bead+.24*halo+1.36*pin+.32*veil);
    let white=heat*heat*heat*(.036*cover+.52*bead+1.65*pin+.07*veil);
    return vec3f(red,gold,white);
}

// The 128 × 64 light grid follows the same polar coordinates as the
// 2048 × 512 material. Wrap across the seam and clamp the final row.
const lightOffset=1048576u;
fn lightCells(x:f32,y:f32)->vec2u {
    let row=lightOffset+128u*min(u32(y/8.),62u);
    let i=u32(x/16.);
    return row+(vec2u(i,i+1u)&vec2u(127u));
}
fn intakeTint(metal:vec4f,x:f32,y:f32,cells:vec4u)->vec3f {
    let u=fract(x/16.);
    let d=mix(mix(unpack2x16unorm(cells.x),unpack2x16unorm(cells.y),u),
              mix(unpack2x16unorm(cells.z),unpack2x16unorm(cells.w),u),fract(min(y/8.,62.9999)));
    // Only the body scatters. Polishing a facet changes its glossy return.
    let fire=d.x*(.125+1.3*metal.g);
    let shine=d.y*(.39+1.93*metal.r);
    return (vec3f(2.,2.,4.)+vec3f(3.,4.,6.)*metal.g)/255.+
        vec3f(1.,.115,.048)*fire+vec3f(1.,.53,.14)*shine;
}

// The contact is hottest at the point of impact. Heat diffuses along the
// pane while one small droplet crosses the surface and cools in flight.
fn strikeSize(zoom:f32,scale:f32)->f32 {
    return clamp(.020*zoom,2.4*scale,11.*scale);
}
fn glassColor(q:vec2f,r:f32,age:f32,id:f32)->vec3f {
    let t=age*2.;
    let seed=fract(.618034*id);
    let drift=fract(.75487766*id)-.5;
    let fade=(1.-t)*(1.-t);
    let p=vec2f(q.x*1.64+q.y*drift*.47,q.y*.85)/(1.+.55*t);
    let pool=1./(1.+4.*dot(p,p));
    let haze=p-vec2f(.34,drift*1.52);
    let spill=1./(1.+dot(haze,haze)*1.8);
    let glow=(vec3f(1.24,.61,.17)*pool*pool+vec3f(.53,.106,.014)*spill*spill)
             *fade*(.64+.56*seed);
    let head=t*(2.7+3.6*seed);
    let b=q-vec2f(head,head*drift*(.6+.84*t));
    let d2=dot(b,b);
    let size=.09+.08*seed;
    let bead=saturate(.5+r*(size-sqrt(d2)))+.28/(1.+28.*d2);
    return glow+vec3f(1.48,.94-.62*t,.34-.31*t)*bead*(1.-t);
}

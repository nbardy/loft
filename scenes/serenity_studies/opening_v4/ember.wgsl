// Opening v4 (Pass 2) fork of ../../orbital_burn/ember.wgsl.
// Velvety midnight-obsidian base floor, temperature-graded warm amber-copper
// local contact pools, luminous anodized-obsidian Fresnel bevel streaks, and
// richer 3D molten coal/contact bloom.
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
    let warp=.12*jet.z*q.x*q.y+(.13*jet.x-.065)*(q.x*q.x-q.y*q.y);
    let cover=saturate(.5+.5*r*(1.-d2-warp));
    let dome=sqrt(max(0.,1.-min(1.,d2)));
    let hot=q-vec2f(.18+.10*jet.y,.22*jet.z);
    let point=max(0.,1.-1.35*dot(hot,hot));
    let bead=cover*point*point*(.55+.65*dome);
    let gas=q-vec2f(.32+.42*jet.x+.15*jet.y,.42*jet.z);
    let lobe=1./(1.+dot(gas,gas)*.56);
    let innerHalo=(.74*lobe*lobe+.18*max(0.,lobe-.06))*select(1.,.76,inside);
    let outerHalo=exp(-d2*.15)*select(.24,.32,inside)*heat;
    let pin=select(0.,bead*point*point*heat*1.2,inside);
    let edge=1.-d2/25.;
    let veil=select(0.,heat*edge*edge/(1.+.32*d2),inside);
    let red=heat*((.48+.72*heat)*cover*(.45+.65*dome)+1.08*bead+innerHalo+outerHalo+.44*veil);
    let gold=heat*heat*((.10+.26*heat)*cover*(.45+.65*dome)+.92*bead+.32*innerHalo+.32*outerHalo+1.45*pin+.36*veil);
    let white=heat*heat*heat*(.035*cover+.55*bead+1.82*pin+.09*veil);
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
    // Velvety dark obsidian floor with cool midnight-slate undertone so quiet
    // passages stay richly dark and contrast cleanly against molten copper light.
    let obsidian=(vec3f(1.8,2.1,3.8)+vec3f(3.0,3.8,6.0)*metal.g+vec3f(3.2,3.8,5.6)*metal.r)/255.;

    // Diffuse local contact irradiance: scorched copper at pool fringes,
    // heating to rich molten amber-orange directly under an active flash.
    let fire=d.x*(.11+1.48*metal.g+.30*metal.r);
    let diffHue=mix(vec3f(.96,.20,.048),vec3f(1.,.46,.12),saturate(d.x*1.35));

    // Anodized-obsidian Fresnel glossy streak: machined bevels, wire ridges,
    // collar shoes and swept vanes (metal.r) catch luminous copper-gold glints.
    let shine=d.y*(.26+2.35*metal.r);
    let specHue=mix(vec3f(1.,.44,.12),vec3f(1.,.80,.44),saturate(d.y*1.25));

    return obsidian+diffHue*fire+specHue*shine;
}

// The contact is hottest at the point of impact. Heat diffuses along the
// pane while one small droplet crosses the surface and cools in flight.
fn strikeSize(zoom:f32,scale:f32)->f32 {
    return clamp(.024*zoom,2.8*scale,13.*scale);
}
fn glassColor(q:vec2f,r:f32,age:f32,id:f32)->vec3f {
    let t=age*2.;
    let seed=fract(.618034*id);
    let drift=fract(.75487766*id)-.5;
    let fade=(1.-t)*(1.-t);
    let p=vec2f(q.x*1.45+q.y*drift*.44,q.y*.82)/(1.+.52*t);
    let pool=1./(1.+3.0*dot(p,p));
    let haze=p-vec2f(.30,drift*1.40);
    let spill=1./(1.+dot(haze,haze)*1.3);
    let broad=exp(-dot(p,p)*.34);
    let glow=(vec3f(1.48,.74,.22)*pool*pool
             +vec3f(.72,.19,.034)*spill*spill
             +vec3f(.34,.08,.013)*broad)
             *fade*(.68+.52*seed);
    let head=t*(2.7+3.6*seed);
    let b=q-vec2f(head,head*drift*(.6+.84*t));
    let d2=dot(b,b);
    let size=.11+.09*seed;
    let bead=saturate(.5+r*(size-sqrt(d2)))+.40/(1.+22.*d2);
    return glow+vec3f(1.65,1.04-.65*t,.44-.38*t)*bead*(1.-t);
}

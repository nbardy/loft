// Baseline sky pass = camera/sky.wgsl (the sky appears at gates().x) + planet/planet-sky.wgsl (the study module,
// planetVariant, planetChart). Selectors are Lens rows, not tables: row 15 = stars variant, row 16 = planet variant.
{{VIEW}}
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
const STARS_ROW = 15u;
{{SKY}}
{{STUDY}}
{{HANGAR}}
@fragment fn background(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    planetVariant=u32(Lens[16].x);
    planetChart=0.;
    let uv=(pos.xy/dims-.5)*vec2f(2.,-2.);
    let q=(uv - ({{SIGN}})*vec2f(.5,.25)/dims)*extent;
    let ray=normalize(forwardAxis+rightAxis*q.x+upAxis*q.y);
    let sky=orbitSky(ray,0.);
    if channel!=0 || (flying && instant<gates().x) {return vec4f(0.,0.,0.,1.);}
    if hangar {return vec4f(hangarSky(ray,0.),1.);}
    let jet=Lens[10].x;
    var c=sky;
    if jet>0. { c+=jet*(plume(ray,-1.214)+plume(ray,1.214)); }
    return vec4f(c,1.);
}

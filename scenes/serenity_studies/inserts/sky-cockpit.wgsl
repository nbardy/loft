// The insert graph's sky pass: the film's own view (its gates are fixed numbers), the baseline's sky and planet.
// Rows 11-17 are the insert controls; row 18 = stars variant, row 19 = planet variant.
{{VIEW}}
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
const STARS_ROW = 18u;
// Inserts study fork: the sky turns about the hull y axis by Lens[29].x (the ship's heading for the shot).
{{SKY}}
{{STUDY}}
{{HANGAR}}
@fragment fn background(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    // Inserts: the end scene's sky is gated on film time (it crosses over
    // from the original between 13.2 and 15.8 s). This shot runs on the
    // film's clock before that, so it draws the sky at Lens[29].y instead.
    if Lens[29].y>0. {instant=Lens[29].y;}
    planetVariant=u32(Lens[19].x);
    planetChart=0.;
    let uv=(pos.xy/dims-.5)*vec2f(2.,-2.);
    let q=(uv - ({{SIGN}})*vec2f(.5,.25)/dims)*extent;
    let ray0=normalize(forwardAxis+rightAxis*q.x+upAxis*q.y);
    let h=Lens[29].x;
    let ray=vec3f(cos(h)*ray0.x+sin(h)*ray0.z,ray0.y,-sin(h)*ray0.x+cos(h)*ray0.z);
    let sky=orbitSky(ray,0.);
    if channel!=0 || (flying && instant<4.) {return vec4f(0.,0.,0.,1.);}
    if hangar {return vec4f(hangarSky(ray,0.),1.);}
    let jet=Lens[10].x;
    var c=sky;
    if jet>0. { c+=jet*(plume(ray,-1.214)+plume(ray,1.214)); }
    return vec4f(c,1.);
}

// The insert graph's sky pass: the film's own view (its gates are fixed numbers), the baseline's sky and planet.
// Rows 11-17 are the insert controls; row 18 = stars variant, row 19 = planet variant.
{{VIEW}}
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
const STARS_ROW = 18u;
{{SKY}}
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
    let h=Lens[29].x;
    let pitch=Lens[29].z;
    let altitude=Lens[29].w;
    var attitude=mat3x3f(cos(h),0.,-sin(h), 0.,1.,0., sin(h),0.,cos(h));
    if altitude>0. {
        // The cockpit looks downrange (+Z) from the suborbital point.
        // The apparent radius follows the tangent triangle at this altitude.
        let r=AIR_R/(AIR_R+altitude);
        planetCos=sqrt(1.-r*r);
        let tilt=mat3x3f(1.,0.,0., 0.,cos(pitch),sin(pitch), 0.,-sin(pitch),cos(pitch));
        attitude=psOrbitFrame()*tilt*attitude;
    }
    // Starlight projects its catalogue back through these axes. Turning only
    // the ray gave negative pixel solid angles and black stars on the left.
    forwardAxis=attitude*forwardAxis;
    rightAxis=attitude*rightAxis;
    upAxis=attitude*upAxis;
    let ray=normalize(forwardAxis+rightAxis*q.x+upAxis*q.y);
    // Keep the exterior at flight exposure under the brighter console grade.
    let sky=orbitSky(ray,0.)*select(1.,.82,altitude>0.);
    if channel!=0 || (flying && instant<4.) {return vec4f(0.,0.,0.,1.);}
    if hangar {return vec4f(hangarSky(ray,0.),1.);}
    let jet=Lens[10].x;
    var c=sky;
    if jet>0. { c+=jet*(plume(ray,-1.214)+plume(ray,1.214)); }
    return vec4f(c,1.);
}

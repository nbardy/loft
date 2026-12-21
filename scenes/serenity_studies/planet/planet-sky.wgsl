{{VIEW}}
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
{{SKY}}
{{STUDY}}
// Study selector written by study.cjs: x = variant id, y > 0 hides the jet plume.
@group(1) @binding(3) var<storage,read> Planet:array<vec4f>;
{{HANGAR}}
// The bare studies get their own orbital camera. Leave the flight lens,
// all earlier studies and the orthographic chart exactly as authored.
fn orbitalPortrait() {
    let axes = psOrbitFrame();
    let giant = planetVariant==37u || planetVariant==42u || planetVariant==44u;
    let radius = select(6371./6791.,1./4.15,giant);
    planetCos = sqrt(1.-radius*radius);
    var pitch = acos(radius)+.165;
    var bank = .092;
    var halfHeight = .32;
    switch planetVariant {
        // A long lens resolves the molecular and aerosol layers at sunset.
        case 36u: { pitch=acos(radius)-.001; bank=.154; halfHeight=.054; }
        case 37u,42u,44u: { pitch=1.57; bank=-.009; halfHeight=.205; }
        case 38u,41u: { pitch=acos(radius)+.246; bank=.18; }
        // Include both the oxygen chord and the foreground watershed.
        case 43u: { pitch=acos(radius)+.219; bank=.127; halfHeight=.355; }
        default: {}
    }
    let side = -axes[0];
    let top = cos(pitch)*axes[1]+sin(pitch)*axes[2];
    forwardAxis = cos(pitch)*axes[2]-sin(pitch)*axes[1];
    rightAxis = cos(bank)*side+sin(bank)*top;
    upAxis = cos(bank)*top-sin(bank)*side;
    extent = halfHeight*vec2f(dims.x/dims.y,1.);
}
@fragment fn background(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    planetVariant=u32(Planet[0].x);
    planetChart=Planet[0].z;
    let portrait = Planet[0].y>0. && planetChart==0.;
    if portrait && planetVariant>=35u { orbitalPortrait(); }
    let uv=(pos.xy/dims-.5)*vec2f(2.,-2.);
    let q=(uv - ({{SIGN}})*vec2f(.5,.25)/dims)*extent;
    let ray=normalize(forwardAxis+rightAxis*q.x+upAxis*q.y);
    // The derivative of a jittered ray over a quad has a different support
    // from a single stratum. Compute the pixel cone before splitting the rays.
    let pixel=.39*length(fwidth(ray));
    psResolveTops = portrait && planetVariant>=40u && planetVariant<=44u;
    let count=select(1u,4u,psResolveTops);
    var sky=vec3f(0.);
    for (var i=0u; i<count; i++) {
        var direction=ray;
        if psResolveTops {
            // Mirrored by the second exposure. Eight distinct positions on
            // each axis integrate the near-edge-on ring and foreshortened coast.
            let offsets=array<vec2f,4>(vec2f(1.,-3.),vec2f(3.,7.),vec2f(5.,1.),vec2f(7.,-5.));
            let s=(uv+({{SIGN}})*offsets[i]/(8.*dims))*extent;
            direction=normalize(forwardAxis+rightAxis*s.x+upAxis*s.y);
        }
        sky+=studyPlanet(direction,pixel*select(1.,.46,psResolveTops));
    }
    sky/=f32(count);
    if channel!=0 || (flying && instant<4.) {return vec4f(0.,0.,0.,1.);}
    if hangar {return vec4f(hangarSky(ray,0.),1.);}
    let jet=Lens[10].x;
    var c=sky;
    if jet>0. && Planet[0].y==0. { c+=jet*(plume(ray,-1.214)+plume(ray,1.214)); }
    return vec4f(c,1.);
}

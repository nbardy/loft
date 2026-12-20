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
    let giant = planetVariant==37u;
    let radius = select(6371./6791.,1./4.15,giant);
    planetCos = sqrt(1.-radius*radius);
    var pitch = acos(radius)+.165;
    var bank = .092;
    var halfHeight = .32;
    switch planetVariant {
        // A long lens resolves the molecular and aerosol layers at sunset.
        case 36u: { pitch=acos(radius)-.001; bank=.154; halfHeight=.054; }
        case 37u: { pitch=1.57; bank=-.009; halfHeight=.205; }
        case 38u: { pitch=acos(radius)+.246; bank=.18; }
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
    if Planet[0].y>0. && planetVariant>=35u && planetChart==0. { orbitalPortrait(); }
    let uv=(pos.xy/dims-.5)*vec2f(2.,-2.);
    let q=(uv - ({{SIGN}})*vec2f(.5,.25)/dims)*extent;
    let ray=normalize(forwardAxis+rightAxis*q.x+upAxis*q.y);
    let sky=orbitSky(ray,0.);
    if channel!=0 || (flying && instant<4.) {return vec4f(0.,0.,0.,1.);}
    if hangar {return vec4f(hangarSky(ray,0.),1.);}
    let jet=Lens[10].x;
    var c=sky;
    if jet>0. && Planet[0].y==0. { c+=jet*(plume(ray,-1.214)+plume(ray,1.214)); }
    return vec4f(c,1.);
}

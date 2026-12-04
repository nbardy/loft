// Gnomonic rectangular emitters retain straight corners in a mirror. Project
// a roughness-dependent angular filter onto each aperture edge.
fn card(d: vec3f,aim: vec3f,extent: vec2f,blur: f32) -> f32 {
    let axis = normalize(aim);
    let t = normalize(cross(vec3f(0,1,0),axis));
    let facing = dot(d,axis);
    if facing<=.05 { return 0.; }
    let uv = vec2f(dot(d,t),dot(d,cross(axis,t)))/facing;
    let soft = vec2f(.013+blur);
    let mask = (1.-smoothstep(extent-soft,extent+soft,abs(uv)));
    return mask.x*mask.y/(1.+3.*blur)*(1.-.22*saturate(length(uv/extent)*.7));
}
struct SheetCard { axis: vec3f, extent: vec2f, radiance: vec3f }
fn sheet_card(index: u32,rake: bool,hand: bool) -> SheetCard {
    if rake {
        if index==0u { return SheetCard(vec3f(-.92,.29,.17),vec2f(.21,.52),vec3f(15.,12.8,10.)); }
        return SheetCard(vec3f(.80,.57,-.48),vec2f(.17,.55),vec3f(3.8,5.1,6.7));
    }
    switch index {
        case 0u: { return SheetCard(vec3f(-.55,.76,.67),vec2f(.51,.34),vec3f(14.,14.4,14.5)); }
        case 1u: { return SheetCard(vec3f(.69,.26,.79),vec2f(.26,.69),select(1.,.22,hand)*vec3f(2.8,3.1,3.4)); }
        default: { return SheetCard(vec3f(.35,.84,-.73),vec2f(.17,.54),vec3f(6.8,6.5,6.0)); }
    }
}
fn sheet_fill(d: vec3f,rake: bool) -> vec3f {
    return select(1.,.57,rake)*mix(vec3f(.033,.037,.040),vec3f(.61,.64,.67),smoothstep(-.45,.95,d.y));
}
fn studio_light(d: vec3f,r: f32,rake: bool,hand: bool) -> vec3f {
    var light = sheet_fill(d,rake);
    for (var i=0u;i<select(3u,2u,rake);i++) {
        let box = sheet_card(i,rake,hand);
        light += box.radiance*card(d,box.axis,box.extent,r*r*1.75);
    }
    return light;
}
fn display(c: vec3f) -> vec3f {
    return clamp(c*(2.51*c+vec3f(.03))/(c*(2.43*c+vec3f(.59))+vec3f(.14)),vec3f(0),vec3f(1));
}
fn background(uv: vec2f) -> vec3f {
    return vec3f(.205,.211,.218)*(.82+.29*uv.y-.16*length(uv));
}

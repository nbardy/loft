// Metres, +Z aft, lip at zero. Mirror the render's -Z station axis.
// Bulb and collar from serenity_studies/engine/shape.js. The opaque face
// hides the bore, so model a converging seat and a parabolic expansion
// inside the .093 m lip. p0 and p1 are throat and exit radii in metres.
fn scene_air(p: vec3f, p0: f32, p1: f32) -> vec2f {
    let t = 2.252 + p.z;
    let r = length(p.xy);
    let u = saturate((t - 1.354) / .845);
    let glass = .433 - u * (.075 + .264 * u);
    let collar = mix(.150, .093, saturate((t - 2.096) / .148));
    let jacket = max(glass + .018 * (1. - smoothstep(2.127, 2.199, t)), collar);
    let seat = mix(.143, p0, saturate((t - 2.127) / .054));
    let flare = saturate((t - 2.181) / .071);
    let bore = select(glass, seat + (p1 - p0) * flare * flare, t > 2.127);
    let chamber = max(1.354 - t, .46 * (r - bore));
    // Back plate continues into the hull. Exterior air can wrap around
    // the skirt but cannot short-circuit the plate at the upstream end.
    let outside = min(-p.z, .72 * (jacket - r));
    return vec2f(min(chamber, outside), 1.);
}

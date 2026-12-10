// 3D Volcanic Magma Conduit, Flared Crater Throat & Basalt Caldera Rim SDF.
// Coordinates in metres (6–10 m caldera domain):
// Gas-slug shocks & magma bubble pops inject at the conduit throat and diffract
// physically over the crater rim and off asymmetric caldera canyon walls!
fn duct(p: vec3f, a: vec3f, b: vec3f, r0: f32, r1: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - (a + t * ab)) - mix(r0, r1, t);
}

fn scene_air(world: vec3f, vent_scale: f32, rim_height: f32) -> vec2f {
    let scale = 12.0;
    let p = world / scale;
    // Basalt mountain cone rising from -z toward +z sky
    let r_xy = length(p.xy);
    let cone_wall = p.z - (0.04 + 0.14 * rim_height - 0.55 * r_xy);
    // Deep magma conduit flaring into conical crater bowl
    let conduit = duct(p, vec3f(0.0, 0.0, -0.22), vec3f(0.0, 0.0, -0.04), 0.040 * vent_scale, 0.058 * vent_scale);
    let crater = duct(p, vec3f(0.0, 0.0, -0.05), vec3f(0.0, 0.0, 0.16), 0.058 * vent_scale, 0.155);
    // Asymmetric caldera cliff wall on +x/-y to create natural early canyon reflections
    let cliff = -(p.x - 0.155 - 0.025 * sin(p.y * 18.0));
    let open_air = max(-cone_wall, -cliff);
    // Negative = air, positive = solid basalt rock
    return vec2f(scale * min(open_air, min(conduit, crater)), 1.0);
}

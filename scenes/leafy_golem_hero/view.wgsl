// The w components of right, up and forward carry aperture, focus distance and half gate.
struct LensRow {
    eye: vec4f, right: vec4f, up: vec4f, forward: vec4f,
    limits: u32, casters: u32, pad0: u32, pad1: u32,
}
@group(1) @binding(0) var<storage, read> Lens: array<LensRow>;

const NEAR = 0.1;
const FAR = 220.0;
const UP = vec3f(0, 0, 1);
const LAMP = vec3f(.824, -1.416, 1.495);
const KEY = vec3f(-2.80, -4.25, 5.76);
const MOON = vec3f(.79006, .30316, .53282);
const KEY_AIM = vec3f(.29, -1.92, 2.99);

fn perspective(p: vec3f, half_gate: f32, near: f32, far: f32) -> vec4f {
    let scale = far / (far - near);
    return vec4f(p.xy / half_gate, scale * (p.z - near), p.z);
}

fn camera_clip(p: vec3f) -> vec4f {
    let lens = Lens[0];
    let d = p - lens.eye.xyz;
    return perspective(vec3f(dot(d, lens.right.xyz), dot(d, lens.up.xyz), dot(d, lens.forward.xyz)),
                       max(lens.forward.w, .001), NEAR, FAR);
}

fn key_clip(p: vec3f) -> vec4f {
    let forward = normalize(KEY_AIM - KEY);
    let right = normalize(cross(forward, UP));
    let up = cross(right, forward);
    let d = p - KEY;
    return perspective(vec3f(dot(d, right), dot(d, up), dot(d, forward)), .95, .12, 19.);
}

fn moon_clip(p: vec3f) -> vec4f {
    let right = normalize(cross(-MOON, UP));
    let up = cross(MOON, right);
    let d = p - vec3f(0, 0, 1.3);
    return vec4f(dot(d, right) / 4.8, dot(d, up) / 4.8, .5 - dot(d, MOON) / 26., 1);
}

fn sky_color(d: vec3f, clouds: f32) -> vec3f {
    let height = smoothstep(-.06, .29, d.z);
    let opening = smoothstep(.28, .67, clouds);
    return mix(vec3f(.033, .077, .098), vec3f(.008, .017, .039), height) * (.69 + 1.06 * opening)
        + vec3f(.024, .042, .052) * opening * opening;
}

fn sq(x: f32) -> f32 { return x * x; }

fn lantern_bays(d: vec3f) -> f32 {
    let xy = d.xy / max(length(d.xy), .001);
    let x = dot(xy, vec2f(.98877, .14944));
    let y = dot(xy, vec2f(-.14944, .98877));
    let cosine = x * (4. * x * x - 3.);
    let opening = saturate(1. - 2. * cosine * cosine);
    let rise = .12 + .14 * y * (3. - 4. * y * y);
    let band = exp(-sq((d.z - rise) / .104)) + .27 * exp(-sq((d.z + .16) / .082));
    return .20 + 14.1 * (1. - .78 * smoothstep(.90, .996, -y)) * opening * opening * opening * band;
}

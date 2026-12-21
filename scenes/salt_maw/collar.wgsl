// Three channels per lattice point, so a corrugated sheet and its two
// scales of entrained dust cost 24 hashes together.
fn collar_hash(cell: vec3f) -> vec3f {
    var h = fract(cell * vec3f(.1031, .1030, .0973));
    h += vec3f(dot(h, h.yxz + vec3f(33.33)));
    return 2. * fract((h.xxy + h.yxx) * h.zyx) - vec3f(1.);
}

fn collar_noise(x: vec3f) -> vec3f {
    let i = floor(x);
    let f = fract(x);
    let u = f * f * (vec3f(3.) - 2. * f);
    let a = mix(collar_hash(i), collar_hash(i + vec3f(1,0,0)), u.x);
    let b = mix(collar_hash(i + vec3f(0,1,0)), collar_hash(i + vec3f(1,1,0)), u.x);
    let c = mix(collar_hash(i + vec3f(0,0,1)), collar_hash(i + vec3f(1,0,1)), u.x);
    let d = mix(collar_hash(i + vec3f(0,1,1)), collar_hash(i + vec3f(1,1,1)), u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

fn collar_wake(p: vec3f, t: f32) -> vec4f {
    // Along and normal to the cone generator. Travel of 1.4 along z
    // covers 1.4 * sqrt(1 + .43^2) along the sloping sheet.
    let r = length(p.xy);
    let radial = p.xy / max(r, .001);
    let side = vec2f(-radial.y, radial.x);
    let z = clamp(p.z, 0., 7.);
    let s = .91867 * (p.z + .43 * (r - 1.)) - 1.524 * t;
    let n = .91867 * (r - 1. - .43 * p.z);
    let drift = .096 * z + .16 * sin(.72 * s);
    let u = cos(drift) * radial + sin(drift) * side;
    let heave = collar_noise(vec3f(1.93 * u, .52 * s) + vec3f(3.8, 2.1, 5.6));
    let tilt = sin(dot(u, vec2f(3.7, -2.2)) + .66 * s + heave.y);
    let along = s + .92 * heave.x + .33 * tilt;
    let lift = (.17 + .033 * z) * heave.y + .085 * tilt;

    // Inverse differential rotation. Its support ends before the nearest
    // center changes at +/- .78, so neither the map nor its slope jumps.
    let q = vec2f(1.56 * (fract(along / 1.56 + .5) - .5), n - lift);
    let radius = .45 + .034 * z;
    let d2 = dot(q, q) / (radius * radius);
    let k = max(0., 1. - d2);
    let turn = (1.78 + 1.06 * z + .75 * heave.z) * k * k * k;
    let delta = (cos(turn) - 1.) * q + sin(turn) * vec2f(q.y, -q.x);
    let rolled = vec2f(s, n - lift) + delta;

    // Use the unwound sheet to carry small fractures around the eye.
    let dust = vec3f(u * (1.72 + rolled.y), rolled.x);
    let eddy = collar_noise(2.16 * dust + .38 * heave);
    let fray = collar_noise(5.24 * dust + .68 * eddy);
    let displace = delta + vec2f(.057 * eddy.x, .058 * fray.y - lift);
    let dr = .91867 * (.43 * displace.x + displace.y);
    let dz = .91867 * (displace.x - .43 * displace.y);
    let xy = radial * dr + side * (.12 * eddy.z + .04 * fray.x);

    let lip = (rolled.y - .11 + .09 * fray.x) / (.18 + .036 * z);
    let fold = .42 * exp(-lip * lip) - .15 - .51 * (1. - smoothstep(.0, .13, d2));
    let mass = .84 * heave.z + .91 * eddy.y + .56 * fray.z + fold;
    let density = .08 + 2.62 * smoothstep(-.38, .76, mass);
    let weight = smoothstep(0., .34, r);
    return vec4f(p + weight * vec3f(xy, dz), mix(1., density, weight));
}

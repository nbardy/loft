/* The aperture measure integrates to 1. Order is inner band then outer band,
   each with azimuth widths pi/2, 3pi/4, 3pi/4, starting at -pi/4.
   Every pair is stored once. The transient table holds pi times the binned
   BRDF, one 21-vector per material and method. RGB values are linear. */

struct Frame {
    view_proj: mat4x4f,
    inv_view_proj: mat4x4f,
    eye: vec4f,
    sun: vec4f,
    size: vec4u,
    cold: vec4u,
    light_vp: mat4x4f,
}

@group(0) @binding(0) var<uniform> frame: Frame;
@group(0) @binding(2) var<storage, read> loft_params: array<vec4f>;
@group(1) @binding(0) var<storage, read> Angular: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> TransferOut: array<vec4f>;

const W = array<f32, 6>(0.09375, 0.140625, 0.140625, 0.15625, 0.234375, 0.234375);
const PAYLOAD: array<u32, 228> = array<u32, 228>(
    0x22ac1ddbu, 0x214c235bu, 0x205c2523u, 0x21ee2419u, 0x20dd2277u, 0x21a01fa2u,
    0x205d1d86u, 0x224c20dbu, 0x23bd1f23u, 0x22781e67u, 0x21272264u, 0x2164229cu,
    0x21ac21f1u, 0x1d1c21c8u, 0x206f20adu, 0x238020cdu, 0x1eb322a9u, 0x20fa1dffu,
    0x1ebb1e54u, 0x1f602636u, 0x2d291e84u, 0x17d81fdbu, 0x253622b4u, 0x29030c7cu,
    0x208b2417u, 0x2b7f20d4u, 0x24332362u, 0x25c21d93u, 0x1f061ea0u, 0x1ef32ce7u,
    0x219b20a3u, 0x271018c6u, 0x10f027f9u, 0x256e19ffu, 0x0cbf24a7u, 0x294c2ab9u,
    0x24d3210eu, 0x1eab2120u, 0x172026d6u, 0x25b623feu, 0x1f862808u, 0x2880207eu,
    0x2687250cu, 0x24e225feu, 0x207e2315u, 0x30fc33efu, 0x33863379u, 0x341630ecu,
    0x33153060u, 0x0a983268u, 0x0be60a89u, 0x0c5d0c6au, 0x0c6d0cedu, 0x0dee106eu,
    0x0e070c42u, 0x1052106cu, 0x10e6100bu, 0x28b0291fu, 0x1a472024u, 0x206b2430u,
    0x09aa07dau, 0x1ed12411u, 0x20b01ed8u, 0x11d51c02u, 0x159002fau, 0x1f0f1b0du,
    0x010d225eu, 0x10b113afu, 0x1e90276bu, 0x0ef1033au, 0x1cbd1825u, 0x0e90064bu,
    0x18071c8eu, 0x18581255u, 0x167609fau, 0x235f21e0u, 0x21772490u, 0x2486205bu,
    0x21e617dbu, 0x0fe42012u, 0x226d24f4u, 0x15801e19u, 0x22f92077u, 0x25691118u,
    0x18f41e9au, 0x24a21d79u, 0x1e891884u, 0x194f1865u, 0x18361edbu, 0x250418b2u,
    0x252921fau, 0x260a20cdu, 0x1f502975u, 0x224019b3u, 0x17ac1df8u, 0x20a02897u,
    0x23722268u, 0x27242493u, 0x28772380u, 0x2b5928a1u, 0x2ab02b4au, 0x2e372e5eu,
    0x306e35a1u, 0x2e033026u, 0x32142b91u, 0x30222f26u, 0x0e5e3680u, 0x0c9a0ef8u,
    0x11f41181u, 0x114b1161u, 0x14af1254u, 0x147d11d5u, 0x16b511fau, 0x1a661800u,
    0x1f084041u, 0x2ddc1d62u, 0x2ba3238au, 0x23cc293bu, 0x1aa0263fu, 0x28f7288eu,
    0x2700274fu, 0x000e259fu, 0x242718dbu, 0x262c12bdu, 0x226523bcu, 0x20200d66u,
    0x0bbf1ac2u, 0x2f1929c9u, 0x29932445u, 0x2a8b1732u, 0x2ed61620u, 0x2c521c1bu,
    0x2ad722d6u, 0x157c2509u, 0x1b682913u, 0x2551277cu, 0x230429e1u, 0x26751557u,
    0x1ac21d06u, 0x21941d85u, 0x203c1a87u, 0x1bd41222u, 0x1262154eu, 0x16a4217cu,
    0x247d24e2u, 0x28601d4fu, 0x204d28d0u, 0x1a041300u, 0x16d823c4u, 0x28171ef6u,
    0x23ce10fcu, 0x16aa2687u, 0x2c8c2a91u, 0x24ea260bu, 0x2daf1974u, 0x1f632c75u,
    0x1bef140fu, 0x177924f0u, 0x2ccb2259u, 0x4772488du, 0x2e4d324cu, 0x335e3836u,
    0x386e37d9u, 0x02f7348bu, 0x07d200dau, 0x01c006c9u, 0x06ce0386u, 0x06a1086bu,
    0x072201a1u, 0x10990c0du, 0x101d04ddu, 0x0e38180cu, 0x14441044u, 0x1897148fu,
    0x148e1243u, 0x19af118du, 0x153d1492u, 0x102c1895u, 0x16af0ebcu, 0x11ae1106u,
    0x121015a2u, 0x18081153u, 0x1d381a71u, 0x1a4f1948u, 0x110e1064u, 0x1880120eu,
    0x14a317dbu, 0x17181663u, 0x109f19f1u, 0x1e721e47u, 0x20a32033u, 0x21491c1eu,
    0x22621f53u, 0x20182084u, 0x1e4324b3u, 0x1dac1d22u, 0x22ea1c1bu, 0x19f22080u,
    0x2234240du, 0x294324c7u, 0x28832020u, 0x20b81b80u, 0x16412075u, 0x23342475u,
    0x20901ee2u, 0x1f5523b6u, 0x28ac1e95u, 0x24aa2034u, 0x1bb5259du, 0x29e1272fu,
    0x214d1ec7u, 0x23401db9u, 0x18e225feu, 0x24972034u, 0x20f52138u, 0x200029dcu,
    0x2cac2ae2u, 0x30e329f6u, 0x2df82c12u, 0x2c9530a2u, 0x19fa2f37u, 0x1cd11a01u,
    0x1ef81f1au, 0x1e451ca5u, 0x214e21a8u, 0x21581eceu, 0x21c9215eu, 0x247221f2u
);

fn coefficient(m: u32, h: u32) -> f32 {
    /* Loft's offline target does not enable SHADER_FLOAT16_IN_FLOAT32.
       The baker only emits finite nonnegative halves. Preserve subnormals. */
    let word = PAYLOAD[57u * m + h / 2u];
    let bits = (word >> (16u * (h % 2u))) & 65535u;
    if bits < 1024u { return f32(bits) * 0.000000059604644775390625; }
    return bitcast<f32>((bits << 13u) + 0x38000000u);
}

fn mode() -> u32 {
    return u32(clamp(loft_params[7].x + 0.5, 0.0, 2.0));
}

fn paint(m: u32, i: u32) -> vec3f {
    let rim = array(vec3f(0.93, 0.52, 0.33), vec3f(0.87, 0.38, 0.22),
                    vec3f(0.57, 0.68, 0.31), vec3f(0.97, 0.56, 0.19))[m];
    let deep = array(vec3f(0.24, 0.035, 0.015), vec3f(0.115, 0.018, 0.012),
                     vec3f(0.025, 0.044, 0.026), vec3f(0.055, 0.16, 0.12))[m];
    let dyed = mix(rim, deep, saturate(loft_params[5].x));
    return mix(dyed, rim, smoothstep(0.12, 0.90, f32(i) * 0.125));
}

/* Four independent materials, three wavelengths per invocation. Only
   the symmetric upper triangle crosses the compute to fragment boundary. */
@compute @workgroup_size(4)
fn solve_ports(@builtin(global_invocation_id) gid: vec3u) {
    let m = gid.x;
    let variant = mode();
    var l: array<array<vec3f, 9>, 9>;
    var u: array<array<vec3f, 6>, 9>;
    var zsum: array<f32, 6>;
    var diag: array<f32, 6>;
    var area = 0.0;
    var mean = vec3f(0.0);
    for (var i = 0u; i < 9u; i++) {
        let a = coefficient(m, 90u + i);
        let rho = paint(m, i);
        area += a;
        mean += a * rho;
        l[i][i] = a * (vec3f(1.0) - rho) / rho;
        for (var j = 0u; j < 6u; j++) {
            let z = coefficient(m, 36u + 6u * i + j);
            zsum[j] += z;
            l[i][i] += vec3f(z);
            u[i][j] = vec3f(z);
        }
    }
    var total = 0.0;
    for (var i = 0u; i < 6u; i++) {
        total += zsum[i];
        diag[i] = W[i] - zsum[i];
    }
    mean /= area;
    let blind_denom = vec3f(total) + area * (vec3f(1.0) - mean) / mean;
    var d = 99u;
    for (var i = 0u; i < 6u; i++) {
        for (var j = i + 1u; j < 6u; j++) {
            let t = coefficient(m, d);
            diag[i] -= t;
            diag[j] -= t;
            d++;
        }
    }

    if variant != 0u {
        /* Self exchange cancels. Build degree + escape + absorption
           directly to avoid subtraction of nearly equal rounded areas. */
        var edge = 0u;
        for (var i = 0u; i < 9u; i++) {
            for (var j = i + 1u; j < 9u; j++) {
                let q = vec3f(coefficient(m, edge));
                l[j][i] = -q;
                l[i][i] += q;
                l[j][j] += q;
                edge++;
            }
        }
        for (var i = 0u; i < 9u; i++) {
            for (var j = 0u; j < i; j++) {
                var c = l[i][j];
                for (var k = 0u; k < j; k++) { c -= l[i][k] * l[j][k]; }
                l[i][j] = c / l[j][j];
            }
            var pivot = l[i][i];
            for (var k = 0u; k < i; k++) { pivot -= l[i][k] * l[i][k]; }
            l[i][i] = sqrt(pivot);
            for (var j = 0u; j < 6u; j++) {
                var c = u[i][j];
                for (var k = 0u; k < i; k++) { c -= l[i][k] * u[k][j]; }
                u[i][j] = c / l[i][i];
            }
        }
    }
    d = 99u;
    var idx = 21u * m;
    for (var i = 0u; i < 6u; i++) {
        for (var j = i; j < 6u; j++) {
            var t = diag[i];
            if i != j {
                t = coefficient(m, d);
                d++;
            }
            let measure = W[i] * W[j];
            if variant != 2u {
                let blind = vec3f(t) + vec3f(zsum[i] * zsum[j]) / blind_denom;
                TransferOut[idx] = vec4f(blind / measure, 1.0);
            }
            if variant != 0u {
                var s = vec3f(t);
                for (var k = 0u; k < 9u; k++) { s += u[k][i] * u[k][j]; }
                TransferOut[84u + idx] = vec4f(s / measure, 1.0);
            }
            idx++;
        }
    }
}

/* A direction points away from the surface. Raw mode addresses the exact
   bins. In soft mode sample a positive footprint in the projected disk,
   normalized for the unequal solid angles, on both sides of the BRDF. */
fn footprint(p: vec2f) -> array<f32, 6> {
    var q: array<f32, 6>;
    if loft_params[6].x >= 0.5 {
        /* Half-open azimuth intervals with the pole assigned to sector 0. */
        var a = select(2u, 1u, p.y > 0.0);
        if (p.x > p.y && p.y >= -p.x) || dot(p, p) == 0.0 { a = 0u; }
        q[a + select(0u, 3u, dot(p, p) >= 0.375)] = 1.0;
        return q;
    }
    let dir = array(vec2f(1.0, 0.0), vec2f(-0.38268343, 0.92387953),
                    vec2f(-0.38268343, -0.92387953));
    var sum = 0.0;
    for (var i = 0u; i < 6u; i++) {
        let delta = p - dir[i % 3u] * select(0.408248, 0.8217, i >= 3u);
        let r = 1.0 + 6.0 * dot(delta, delta);
        q[i] = W[i] / (r * r * r);
        sum += q[i];
    }
    for (var i = 0u; i < 6u; i++) { q[i] /= sum; }
    return q;
}

fn transfer(base: u32, light: vec2f, view: vec2f, incidence: f32) -> vec3f {
    let a = footprint(light);
    let b = footprint(view);
    var rgb = vec3f(0.0);
    var idx = base;
    let key = incidence * vec3f(1.33, 1.20, 1.07);
    let fill = vec3f(0.103, 0.136, 0.186);
    for (var i = 0u; i < 6u; i++) {
        for (var j = i; j < 6u; j++) {
            var factor = b[i] * (a[j] * key + W[j] * fill);
            if i != j { factor += b[j] * (a[i] * key + W[i] * fill); }
            rgb += factor * Angular[idx].rgb;
            idx++;
        }
    }
    return rgb;
}

/* Macro relief is an independent presentation layer. It does not enter
   the solve. Each pair shares a continuous field across the center line. */
fn hash(p: vec2i) -> vec2f {
    let b = bitcast<vec2u>(p);
    var h = b.x * 0x7feb352du + b.y * 0x846ca68bu + 0x9e3779b9u;
    h = (h ^ (h >> 16u)) * 0x85ebca6bu;
    h = (h ^ (h >> 13u)) * 0xc2b2ae35u;
    h ^= h >> 16u;
    return vec2f(f32(h & 65535u), f32(h >> 16u)) / 65536.0;
}

/* Value and local gradient in lattice units. */
fn grain(p: vec2f) -> vec3f {
    let id = vec2i(floor(p));
    let s = fract(p);
    let t = s * s * (3.0 - 2.0 * s);
    let a = hash(id).x;
    let b = hash(id + vec2i(1, 0)).x;
    let c = hash(id + vec2i(0, 1)).x;
    let d = hash(id + vec2i(1, 1)).x;
    let slope = vec2f(mix(b - a, d - c, t.y), mix(c - a, d - b, t.x));
    return vec3f(mix(mix(a, b, t.x), mix(c, d, t.x), t.y) - 0.5, 6.0 * s * (1.0 - s) * slope);
}

struct Cell {
    first: vec2f,
    second: vec2f,
    seed: f32,
}

fn nearest(p: vec2f) -> Cell {
    let id = vec2i(floor(p));
    var cell = Cell(vec2f(4.0), vec2f(4.0), 0.0);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let ij = vec2i(x, y);
            let jitter = hash(id + ij);
            let v = fract(p) - vec2f(ij) - (0.5 + 0.79 * (jitter - 0.5));
            if dot(v, v) < dot(cell.first, cell.first) {
                cell.second = cell.first;
                cell.first = v;
                cell.seed = jitter.x;
            } else if dot(v, v) < dot(cell.second, cell.second) {
                cell.second = v;
            }
        }
    }
    return cell;
}

struct Finish {
    slope: vec2f,
    occlusion: f32,
    alpha: f32,
}

fn pores(p: vec2f) -> Finish {
    let q = p * vec2f(15.0, 13.0);
    let cell = nearest(q);
    let v = cell.first * vec2f(1.30, 1.0);
    let r2 = dot(v, v);
    let pit = exp(-(19.0 + 38.0 * cell.seed) * r2);
    let lip = exp(-9.0 * r2);
    return Finish(v * (7.0 * pit - 0.85 * lip), 1.0 - 0.62 * pit, 0.205 - 0.07 * lip);
}

fn wrinkles(p: vec2f) -> Finish {
    let drift = grain(p * vec2f(3.0, 5.0));
    let y = p.y + 0.14 * p.x + 0.07 * sin(5.0 * p.x - 1.2 * p.y);
    let theta = 24.0 * y + 4.2 * drift.x;
    let tang = vec2f(0.14, 1.0) + 0.07 * cos(5.0 * p.x - 1.2 * p.y) * vec2f(5.0, -1.2);
    let normal = tang + (4.2 / 24.0) * vec2f(3.0, 5.0) * drift.yz;
    let main = exp(3.1 * (cos(theta) - 1.0));
    let fork = 2.0 * theta + 4.4 * sin(p.x * 4.1 + p.y * 3.7);
    let thread = exp(4.0 * (cos(fork) - 1.0));
    let slope = 1.96 * main * sin(theta) * normal
              + 0.94 * thread * sin(fork) * (normal + 0.35 * cos(p.x * 4.1 + p.y * 3.7) * vec2f(1.0, 0.9));
    return Finish(slope, (1.0 - 0.71 * main) * (1.0 - 0.22 * thread), 0.185 + 0.15 * main);
}

fn hide(p: vec2f) -> Finish {
    let cell = nearest(p * vec2f(7.5, 5.8));
    let a = cell.first;
    let b = cell.second;
    let n = (b - a) / max(0.01, length(b - a));
    let d = 0.5 * dot(a + b, n);
    let crack = exp(-91.0 * d * d);
    let fine = pores(p * 1.58);
    return Finish(24.0 * d * crack * n - 0.64 * a + 0.62 * fine.slope,
                  (1.0 - 0.73 * crack) * fine.occlusion, 0.17 + 0.11 * cell.seed);
}

fn bronze(p: vec2f) -> Finish {
    let cell = nearest(p * 5.2);
    let v = cell.first;
    let r2 = dot(v, v);
    let dent = exp(-4.7 * r2);
    let slope = v * (1.32 * dent + 0.20 + 0.25 * cell.seed);
    let scratch = grain(p * vec2f(31.0, 112.0));
    return Finish(slope + 0.031 * scratch.yz, 0.92 + 0.08 * cell.seed, 0.113 + 0.059 * dent);
}

fn finish(m: u32, p: vec2f) -> Finish {
    switch m {
        case 0u: { return pores(p); }
        case 1u: { return wrinkles(p); }
        case 2u: { return hide(p); }
        default: { return bronze(p); }
    }
}

/* Common ridge coating under the same key and a narrow cool strip.
   Only transfer() switches between the two transport models. */
fn ridge(n: vec3f, l: vec3f, alpha: f32, f0: vec3f) -> vec3f {
    let h = normalize(l + vec3f(0.0, 0.0, 1.0));
    let nl = saturate(dot(n, l));
    let nv = n.z;
    let nh = saturate(dot(n, h));
    let a2 = alpha * alpha;
    let d = 1.0 + (a2 - 1.0) * nh * nh;
    let vis = 0.5 / max(0.0001, nl * sqrt(a2 + (1.0 - a2) * nv * nv)
                                + nv * sqrt(a2 + (1.0 - a2) * nl * nl));
    let x = 1.0 - h.z;
    let fresnel = mix(f0, vec3f(1.0), x * x * x * x * x);
    return fresnel * (nl * vis * a2 / (d * d));
}

fn illuminate(m: u32, base: u32, p: vec2f, dome: vec2f, bevel: f32) -> vec3f {
    let coarse = grain(3.8 * p);
    let uneven = grain(9.4 * p + 0.8 * coarse.yz);
    let detail = grain(45.0 * p + uneven.yz);
    let q = p + 0.037 * coarse.yz + 0.009 * uneven.yz;
    let f = finish(m, q);
    let slope = f.slope + 0.092 * uneven.yz + 0.065 * detail.yz;
    let n = normalize(vec3f(dome - (1.0 - bevel) * slope, 1.0));
    let phi = loft_params[3].x * 0.01745329252;
    let elev = loft_params[4].x * 0.01745329252;
    let key = vec3f(cos(phi) * cos(elev), sin(phi) * cos(elev), sin(elev));

    /* Shortest rotation from +Z to the normal. Tangent conventions are
       shared by the projected key and the orthographic viewing direction. */
    let projected = key.xy - n.xy * (key.z + dot(n.xy, key.xy) / (1.0 + n.z));
    let response = transfer(base, projected, -n.xy, saturate(dot(n, key)));
    let ox = 1.0 + 0.14 * coarse.x + 0.12 * uneven.x + 0.072 * detail.x;
    let f0 = select(vec3f(0.042), vec3f(0.83, 0.48, 0.19), m == 3u);
    let strip = normalize(vec3f(0.91, 0.23, -0.26));
    let spec = ridge(n, key, f.alpha, f0) * vec3f(1.33, 1.20, 1.07)
             + ridge(n, strip, f.alpha + 0.06, f0) * vec3f(0.52, 0.67, 0.86);
    let cover = select(0.15, 0.23, m == 3u);
    let linear = mix(ox * response, spec, cover) * f.occlusion;
    return linear * 1.52 / (1.0 + linear * 1.52);
}

/* Six-row bitmap type. The native swapchain performs the sRGB transfer. */
const LABELS = array<u32, 67>(
    /* SKIN PORES */
    0x3c10ba0fu, 0x232a7251u, 0x3e42109fu, 0x2319d731u, 0x0u, 0x210f463eu, 0x1d18c62eu, 0x232f463eu, 0x3f087a1fu, 0x3c10ba0fu,
    /* DEEP WRINKLES */
    0x3d18c63eu, 0x3f087a1fu, 0x3f087a1fu, 0x210f463eu, 0x0u, 0x23bac631u, 0x232f463eu, 0x3e42109fu, 0x2319d731u, 0x232a7251u, 0x3f084210u, 0x3f087a1fu, 0x3c10ba0fu,
    /* ORC HIDE */
    0x1d18c62eu, 0x232f463eu, 0x1f08420fu, 0x0u, 0x2318fe31u, 0x3e42109fu, 0x3d18c63eu, 0x3f087a1fu,
    /* HAMMERED BRONZE */
    0x2318fe31u, 0x231fc62eu, 0x2318d771u, 0x2318d771u, 0x3f087a1fu, 0x232f463eu, 0x3f087a1fu, 0x3d18c63eu, 0x0u, 0x3d18fa3eu, 0x232f463eu, 0x1d18c62eu, 0x2319d731u, 0x3f04105fu, 0x3f087a1fu,
    /* BLIND */
    0x3d18fa3eu, 0x3f084210u, 0x3e42109fu, 0x2319d731u, 0x3d18c63eu,
    /* CERTIFIED  228 B */
    0x1f08420fu, 0x3f087a1fu, 0x232f463eu, 0x842109fu, 0x3e42109fu, 0x21087a1fu, 0x3e42109fu, 0x3f087a1fu, 0x3d18c63eu, 0x0u, 0x0u, 0x3e83062eu, 0x3e83062eu, 0x1d18ba2eu, 0x0u, 0x3d18fa3eu
);
const START = array<u32, 6>(0u, 10u, 23u, 31u, 46u, 51u);
const COUNT = array<u32, 6>(10u, 13u, 8u, 15u, 5u, 16u);

fn glyph(p: vec2f, line: u32, pitch: f32) -> bool {
    let advance = 7u * COUNT[line];
    let uv = floor(p / pitch + vec2f(0.5 * f32(advance - 2u), 3.0));
    if uv.x < 0.0 || uv.x >= f32(advance) || uv.y < 0.0 || uv.y >= 6.0 { return false; }
    let xy = vec2u(uv);
    let x = xy.x % 7u;
    if x >= 5u { return false; }
    let word = LABELS[START[line] + xy.x / 7u];
    return ((word >> (5u * xy.y + 4u - x)) & 1u) != 0u;
}

@vertex
fn quad(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn sample_plate(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let tile = 0.5 * vec2f(frame.size.xy);
    let ij = min(floor(pos.xy / tile), vec2f(1.0));
    let m = u32(ij.x + 2.0 * ij.y);
    let p = pos.xy - (ij + 0.5) * tile;
    let s = min(tile.x, tile.y);
    let size = 0.5 * tile - s * vec2f(0.044, 0.107);
    let radius = 0.048 * s;
    let q = abs(p) - size + radius;
    let corner = max(q, vec2f(0.0));
    let dist = length(corner) + min(max(q.x, q.y), 0.0) - radius;
    let side = mode();
    let right = side == 2u || (side == 1u && p.x >= 0.0);
    let paper = vec3f(0.010, 0.014, 0.019);

    if dist > 0.6 {
        let header = 0.5 * tile.y - 0.0535 * s;
        let upper = p.y < 0.0;
        let available = select(0.46, 0.9, upper || side != 1u) * tile.x;
        let pitch = max(1.0, floor(min(available / 110.0, 0.5 + s * select(0.0038, 0.0052, upper))));
        let line = select(select(4u, 5u, right), m, upper);
        let center = select(select(-0.25, 0.25, right) * tile.x, 0.0, upper || side != 1u);
        let offset = p - vec2f(center, select(header, -header, upper));
        if glyph(offset, line, pitch) {
            let label = select(vec3f(0.52, 0.51, 0.46), vec3f(0.29, 0.79, 0.72), right);
            return vec4f(select(label, vec3f(0.84, 0.85, 0.82), upper), 1.0);
        }
        let shadow = smoothstep(0.0, 0.028 * s, dist);
        return vec4f(paper * (0.44 + 0.56 * shadow), 1.0);
    }

    let xy = p * vec2f(1.0, -1.0);
    let uv = xy / size;
    var outward = select(vec2f(0.0, 1.0), vec2f(1.0, 0.0), q.x > q.y);
    if dot(corner, corner) > 0.00001 { outward = normalize(corner); }
    let bevel = 1.0 - smoothstep(0.0, 0.022 * s, -dist);
    let dome = uv * (0.49 + 0.19 * dot(uv, uv)) + 2.2 * bevel * sign(xy) * outward;
    let base = 21u * m + select(0u, 84u, right);
    var rgb = illuminate(m, base, xy * (2.0 / s), dome, bevel);
    if side == 1u {
        let rule = 1.0 - smoothstep(0.14, 1.15, abs(p.x));
        rgb = mix(rgb, vec3f(0.87, 0.85, 0.74), 0.76 * rule);
    }
    return vec4f(mix(rgb, paper, smoothstep(-0.6, 0.6, dist)), 1.0);
}

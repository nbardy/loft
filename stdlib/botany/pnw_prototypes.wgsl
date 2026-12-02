// Local geometry extracted from North Shore v5. Requires rnd(), LeafPoint,
// cambered_leaf(), and the forest_litter.wgsl samplers.
const PNW_UP = vec3f(0, 1, 0);
const PNW_PI = 3.14159265;
const PNW_TAU = 6.2831853;

fn pnw_fern_spine(seed: u32, t: f32) -> vec3f {
    let sweep = (rnd(seed) - .5) * .17;
    // A seeded age spans upright young fronds through drooping mature tips.
    let age = rnd(seed + 401u);
    let ds = t / 8.;
    let load = 1.7 + 4. * age;
    var theta = 1.40 - .72 * age;
    var reach = vec2f(0);
    for (var i = 0u; i < 8u; i++) {
        let u = (f32(i) + .5) * ds;
        let bend = -load * (1. - u) * (1. - u) * max(.35, cos(theta));
        let a = theta + .5 * bend * ds;
        reach += ds * vec2f(cos(a), sin(a));
        theta += bend * ds;
    }
    return vec3f(.44 * sweep * sin(PNW_PI * t), reach.y, reach.x);
}

fn pnw_tube_point(centre: vec3f, tangent: vec3f, radius: f32, u: f32) -> LeafPoint {
    let across = normalize(cross(tangent, vec3f(1, 0, 0)));
    let angle = PNW_TAU * u;
    let n = cos(angle) * cross(across, tangent) + sin(angle) * across;
    return LeafPoint(centre + radius * n, n);
}

fn pnw_fern_rachis(seed: u32, uv: vec2f) -> LeafPoint {
    let t = uv.y;
    let centre = pnw_fern_spine(seed, t);
    let tangent = normalize(pnw_fern_spine(seed, min(1., t + .001)) -
                            pnw_fern_spine(seed, max(0., t - .001)));
    return pnw_tube_point(centre, tangent, .0044 * (1. - .94 * t), uv.x);
}

fn pnw_fern_pinna(seed: u32, k: u32, uv: vec2f) -> LeafPoint {
    let hand = select(-1., 1., (k & 1u) == 0u);
    let t = (f32(k / 2u) + .46 + .31 * hand + .25 * rnd(seed + k)) / 18. * .87 + .061;
    let root = pnw_fern_spine(seed, t);
    let stalk = normalize(pnw_fern_spine(seed, t + .003) - root);
    let across = normalize(cross(PNW_UP, stalk));
    let crown = cross(stalk, across);
    let roll = .28 + .56 * sin(3.4 * t + 6. * rnd(seed + 582u));
    let wing_axis = across * cos(roll) + crown * sin(roll);
    let axis = normalize(hand * wing_axis + stalk * (.46 + .50 * t) +
                         crown * (.22 * rnd(seed + 31u * k) - .14));
    let wing = normalize(cross(crown, axis) + crown * (rnd(seed + 71u * k) - .5) * .78);
    let spread = pow(max(.0001, sin(PNW_PI * pow(t, .72))), .58) * (1. - .35 * t);
    let len = (.128 + .054 * rnd(seed + 551u)) * (.86 + .25 * rnd(seed + k * 107u)) * spread;
    return cambered_leaf(root, axis, wing, len, len * (.130 + .043 * rnd(seed + k * 53u)),
                         .16 + .22 * rnd(seed + k + 16u), (rnd(seed + 11u * k) - .5) * 1.40, .31, uv);
}

fn pnw_woody_spine(seed: u32, t: f32, sag: f32) -> vec3f {
    let sweep = (rnd(seed) - .5) * .17;
    let phase = PNW_TAU * rnd(seed + 11u);
    return vec3f(sweep * sin(PNW_PI * t) + .021 * t * sin(6. * t + phase),
                 (.13 + .12 * rnd(seed + 9u)) * sin(PNW_PI * t) - sag * t * t, t);
}

fn pnw_woody_stem(seed: u32, k: u32, uv: vec2f, sag: f32, radius: f32) -> LeafPoint {
    let t = (f32(k / 3u) + uv.y) / 8.;
    let centre = pnw_woody_spine(seed, t, sag);
    let tangent = normalize(pnw_woody_spine(seed, t + .001, sag) - centre);
    return pnw_tube_point(centre, tangent, radius * (1. - .94 * t), (f32(k % 3u) + uv.x) / 3.);
}

fn pnw_alder_joint(seed: u32, arm: u32, t: f32) -> vec3f {
    let hand = select(-1., 1., (arm & 1u) == 0u);
    let at = .13 + .142 * f32(arm / 2u) + .032 * rnd(seed + arm);
    let reach = (.26 + .14 * sin(PNW_PI * at)) * (1. - .48 * at) * (.85 + .28 * rnd(seed + arm * 41u));
    return pnw_woody_spine(seed, at, .17) +
        vec3f(hand * reach * t, .028 * sin(PNW_PI * t) + (.12 * rnd(seed + arm * 13u) - .073) * t,
              (.115 + .11 * (1. - at)) * t);
}

fn pnw_alder_shoot(seed: u32, slot: u32, uv: vec2f) -> LeafPoint {
    if slot >= 480u {
        return pnw_woody_stem(seed, slot - 480u, uv, .17, .011);
    }
    let arm = slot / 40u;
    let part = slot % 40u;
    if part < 4u {
        let t = (f32(part) + uv.y) * .25;
        let p = pnw_alder_joint(seed, arm, t) + vec3f(0, 0, (uv.x - .5) * .009 * (1. - .85 * t));
        return LeafPoint(p, PNW_UP);
    }
    let leaf = (part - 4u) / 9u;
    let cell = (part - 4u) % 9u;
    let chart = (vec2f(f32(cell % 3u), f32(cell / 3u)) + uv) / 3.;
    let t = .24 + .245 * f32(leaf);
    let base = pnw_alder_joint(seed, arm, t);
    let ax = normalize(pnw_alder_joint(seed, arm, t + .01) - base);
    let side = normalize(cross(PNW_UP, ax));
    let hand = select(-1., 1., ((arm + leaf) & 1u) == 0u);
    let dir = normalize(.83 * ax + side * hand * select(.77, .13, leaf == 3u) +
                        PNW_UP * (rnd(seed + arm * 4u + leaf) - .6) * .72);
    let wing = normalize(cross(PNW_UP, dir) + PNW_UP * (rnd(seed + arm * 19u + leaf) - .50));
    let len = .10 + .081 * rnd(seed + arm * 53u + leaf * 17u);
    return cambered_leaf(base, dir, wing, len, len * .30, .21,
                         (rnd(seed + arm + leaf) - .5) * 1.32, .088, chart);
}

fn pnw_cedar_arm(seed: u32, branch: u32, t: f32) -> vec3f {
    let hand = select(-1., 1., (branch & 1u) == 0u);
    let s = .06 + .087 * f32(branch / 2u) + .024 * rnd(seed + branch);
    let base = pnw_woody_spine(seed, s, .34);
    let reach = (.16 + .31 * sin(PNW_PI * pow(s, .76))) * (1. - .39 * s) * (.85 + .31 * rnd(seed + 7u * branch));
    let bend = .09 + .17 * rnd(seed + 951u + branch);
    return base + vec3f(hand * reach * (t - .13 * t * t), -.045 * t - bend * t * t, .055 * t + .14 * t * t);
}

fn pnw_cedar_bough(seed: u32, k: u32, uv: vec2f) -> LeafPoint {
    if k >= 440u {
        return pnw_woody_stem(seed, k - 440u, uv, .34, .006);
    }
    let branch = k / 22u;
    let part = k % 22u;
    if part < 2u {
        let t = (f32(part) + uv.y) * .5;
        let p = pnw_cedar_arm(seed, branch, t) + vec3f(0, 0, (uv.x - .5) * .013 * (1. - .8 * t));
        return LeafPoint(p, PNW_UP);
    }
    let scale = part - 2u;
    let s = .045 + .094 * f32(scale / 2u) + .029 * f32(scale & 1u);
    let base = pnw_cedar_arm(seed, branch, s);
    let axis = normalize(pnw_cedar_arm(seed, branch, s + .01) - base);
    let side = normalize(cross(PNW_UP, axis));
    let hand = select(-1., 1., (scale & 1u) != 0u);
    let dir = normalize(.61 * axis + side * hand - .11 * PNW_UP);
    let len = (.039 + .063 * (1. - s)) * (.81 + .35 * rnd(k + seed));
    let tip = base + len * (dir - .18 * PNW_UP);
    let mid = mix(base, tip, .48);
    let wing = normalize(cross(PNW_UP, dir)) * len * .15;
    // Interpolate the two triangles of the scale along the shared base-tip diagonal.
    let diagonal = min(uv.x, uv.y);
    let across = uv.x - uv.y;
    let edge = select(mid - wing, mid + wing, across >= 0.);
    let p = base + diagonal * (tip - base) + abs(across) * (edge - base);
    return LeafPoint(p, normalize(PNW_UP + wing * (2. * uv.x - 1.) * 9. - .3 * dir));
}

fn pnw_moss_seed(family: u32, seed: u32) -> u32 {
    return seed ^ (family * 0x9e3779b9u);
}

fn pnw_moss_quad_count(family: u32, seed: u32) -> u32 {
    return 9u * (16u + u32(14. * rnd(pnw_moss_seed(family, seed) + 11u)));
}

fn pnw_moss_colony(family: u32, seed: u32, k: u32, uv: vec2f) -> LeafPoint {
    return open_air_moss_tuft(pnw_moss_seed(family, seed), k / 9u, k % 9u, uv);
}

fn pnw_sorrel(seed: u32, k: u32, uv: vec2f) -> LeafPoint {
    let stalk = k / 51u;
    let part = k % 51u;
    let a = 2.399963 * f32(stalk) + .41 * rnd(stalk + seed);
    let radial = vec3f(cos(a), 0, sin(a));
    let run = .022 + .046 * rnd(seed + stalk * 47u);
    let height = .031 + .054 * rnd(seed + stalk * 23u);
    let head = radial * run + PNW_UP * height;
    if part < 3u {
        let angle = (f32(part) + uv.x) * PNW_TAU / 3.;
        let n = vec3f(cos(angle), 0, sin(angle));
        return LeafPoint(uv.y * head + n * mix(.0011, .00052, uv.y), n);
    }
    let cell = (part - 3u) % 16u;
    let az = a + (PNW_TAU / 3.) * f32((part - 3u) / 16u);
    let chart = (vec2f(f32(cell % 4u), f32(cell / 4u)) + uv) / 4.;
    let leaf = wood_sorrel_leaflet(.018 + .014 * rnd(seed + stalk * 19u), chart);
    let rot = mat3x3f(vec3f(cos(az), 0, -sin(az)), PNW_UP, vec3f(sin(az), 0, cos(az)));
    return LeafPoint(head + rot * leaf.p, rot * leaf.n);
}

const PNW_LITTER_QUADS = array<u32, 5>(6u, 6u, 255u, 200u, 12u);

fn pnw_litter_quad_count(kind: u32) -> u32 {
    if kind >= 5u { return 0u; }
    return PNW_LITTER_QUADS[kind];
}

fn pnw_fallen_wood(length_m: f32, radius_m: f32, k: u32, uv: vec2f) -> LeafPoint {
    let chart = (vec2f(f32(k % 3u), f32(k / 3u)) + uv) / vec2f(3, 2);
    return fallen_twig_needle(length_m, radius_m, .17, chart);
}

fn pnw_fallen_bark(seed: u32, k: u32, uv: vec2f) -> LeafPoint {
    let chart = (vec2f(f32(k % 2u), f32(k / 2u)) + uv) / vec2f(2, 6);
    let s = peeling_bark_ribbon(.28, .011, .028, seed, chart);
    // Rotate the vertical bark chart onto the forest floor.
    return LeafPoint(vec3f(-s.p.x, s.p.z, s.p.y), vec3f(-s.n.x, s.n.z, s.n.y));
}

fn pnw_litter_element(kind: u32, seed: u32, k: u32, uv: vec2f) -> LeafPoint {
    switch kind {
        case 0u: { return pnw_fallen_wood(.19, .0039, k, uv); } // Twig
        case 1u: { return pnw_fallen_wood(.064, .0011, k, uv); } // Needle
        case 2u: { return pnw_sorrel(seed, k, uv); }
        case 3u: { return shed_cedar_fan(.15, seed, k, uv); }
        case 4u: { return pnw_fallen_bark(seed, k, uv); }
        default: { return LeafPoint(vec3f(0), vec3f(0)); }
    }
}

struct PnwBounds { lo: vec3f, hi: vec3f }
alias loft_type_PnwBounds = PnwBounds;

fn pnw_quad_bounds(a: vec3f, b: vec3f, c: vec3f, d: vec3f) -> PnwBounds {
    let pad = vec3f(.00002);
    return PnwBounds(min(min(a, b), min(c, d)) - pad, max(max(a, b), max(c, d)) + pad);
}

fn pnw_blas_union(a: PnwBounds, b: PnwBounds) -> PnwBounds {
    return PnwBounds(min(a.lo, b.lo), max(a.hi, b.hi));
}

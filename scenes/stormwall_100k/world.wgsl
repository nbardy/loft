// SPDX-License-Identifier: Apache-2.0
// STORMWALL's static world in one full-screen pass: storm sky and the bolt, the
// mud floor and its stream, the cliffs, the 640 m wall with towers and keep, the
// culvert and (from 9.0 s) the breach, and the three command beacons. It is the
// first writer of CrowdHdr and CrowdDepth each frame, so the crowd and the
// masonry chunks depth-test against it.
{{ROWS}}
{{FIELD}}
{{CORE}}
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{OBS_TYPE}}
{{GRANITE_STUDY}}
{{GRANITE_OBS}}
{{GLINT}}

const GRID_W: u32 = {{GRID_W}}u;
const GRID_H: u32 = {{GRID_H}}u;
// Low 16 bits count soldiers in a 2 m cell, high 16 count their torches.
@group(1) @binding(0) var<storage, read> CrowdCells: array<u32>;
@group(1) @binding(1) var<storage, read> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(2) var<storage, read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }
{{GRANITE}}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}

fn sw_cell(c: vec2i) -> vec2f {
    if c.x < 0 || c.y < 0 || c.x >= i32(GRID_W) || c.y >= i32(GRID_H) { return vec2f(0); }
    let word = CrowdCells[u32(c.y) * GRID_W + u32(c.x)];
    return vec2f(f32(word & 0xffffu), f32(word >> 16u));
}
// Soldiers and torches per cell, bilinear between cell centres.
fn sw_cells(p: vec2f) -> vec2f {
    let g = (p - vec2f(-320.0, -720.0)) / 2.0 - 0.5;
    let c = vec2i(floor(g));
    let f = g - floor(g);
    return mix(mix(sw_cell(c), sw_cell(c + vec2i(1, 0)), f.x),
               mix(sw_cell(c + vec2i(0, 1)), sw_cell(c + vec2i(1, 1)), f.x), f.y);
}
// The share of blast light that reaches the ground past the soldiers standing toward it.
fn sw_crowd_shadow(p: vec2f, t: f32) -> f32 {
    let light = sw_blast_pos(t);
    let toward = light.xz - p;
    let r = length(toward);
    let dir = toward / max(r, 1.0);
    let rise = light.y / max(r, 1.0);
    var bodies = 0.0;
    for (var k = 0; k < 8; k++) {
        let s = 1.0 + 2.0 * f32(k);
        if s * rise > CROWD_HEIGHT || s > r { break; }
        bodies += sw_cells(p + dir * s).x;
    }
    return exp(-0.30 * bodies);
}

fn sd_box(p: vec3f, c: vec3f, h: vec3f) -> f32 {
    let q = abs(p - c) - h;
    return length(max(q, vec3f(0))) + min(max(q.x, max(q.y, q.z)), 0.0);
}
// The wall, its battlements, seven towers, the keep, the culvert and the breach.
fn sw_fortress(p: vec3f, t: f32) -> f32 {
    // The wall runs into the cliffs, which lean back from |x| = 322 at the floor to 358 at the parapet.
    var d = sd_box(p, vec3f(0, 30, 9), vec3f(362, 30, 9));
    // Merlons 2.4 m wide every 4 m along both edges of the wall-walk.
    let merlon = max(abs(p.y - 61.0) - 1.0, abs(fract(p.x / 4.0) - 0.5) * 4.0 - 1.2);
    d = min(d, max(merlon, min(abs(p.z - 0.6), abs(p.z - 17.4)) - 0.6));
    let q = vec3f(p.x - 100.0 * clamp(round(p.x / 100.0), -3.0, 3.0), p.y, p.z);
    d = min(d, sd_box(q, vec3f(0, 45, 8), vec3f(11, 45, 14)));
    d = min(d, sd_box(q, vec3f(0, 89.5, 8), vec3f(12.2, 1.5, 15.2)));
    d = min(d, sd_box(p, vec3f(-10, 70, 120), vec3f(80, 70, 30)));
    d = min(d, sd_box(vec3f(abs(p.x + 10.0), p.y, p.z), vec3f(62, 80, 120), vec3f(14, 80, 22)));
    // The culvert, 6 m wide and 5 m high, where the stream leaves the wall.
    d = max(d, -sd_box(p, vec3f(60, 2, 9), vec3f(3, 3, 12)));
    if t >= SW_BLAST_T {
        // A ragged V: 22 m at the base, 32 m at the parapet.
        let ragged = 3.0 * (crowd_noise3(p * 0.22) - 0.5) + 1.4 * (crowd_noise3(p * 0.9) - 0.5);
        let gap = abs(p.x - 60.0) - mix(11.0, 16.0, saturate(p.y / 60.0)) - ragged;
        d = max(d, -max(gap, max(p.z - 19.0, -1.0 - p.z)));
    }
    return d;
}
fn sw_fortress_normal(p: vec3f, t: f32) -> vec3f {
    let e = vec2f(0.03, -0.03);
    return normalize(e.xyy * sw_fortress(p + e.xyy, t) + e.yyx * sw_fortress(p + e.yyx, t)
                   + e.yxy * sw_fortress(p + e.yxy, t) + e.xxx * sw_fortress(p + e.xxx, t));
}

fn sw_ray_sphere(ro: vec3f, rd: vec3f, c: vec3f, r: f32) -> f32 {
    let oc = ro - c;
    let b = dot(oc, rd);
    let h = b * b - dot(oc, oc) + r * r;
    if h < 0.0 { return -1.0; }
    return -b - sqrt(h);
}

// Storm cloud over the soft sky, lit from behind by the bolt, and the bolt itself.
fn sw_sky(ro: vec3f, rd: vec3f, t: f32) -> vec3f {
    var c = sw_sky_soft(rd, t);
    let bolt = sw_lightning(t);
    if rd.y > 0.0 {
        let uv = rd.xz / (rd.y + 0.12);
        let cloud = smoothstep(0.35, 0.75, 0.7 * crowd_fbm2(uv * 1.3 + vec2f(0.02 * t, 0.0)) + 0.3 * crowd_fbm2(uv * 3.1 + 7.0));
        c *= mix(1.25, 0.45, cloud);
        c += vec3f(2.5, 3.0, 3.6) * bolt * (1.0 - cloud) * saturate(dot(rd, SW_BOLT_DIR));
    }
    if bolt > 0.25 && rd.z > 0.05 {
        // A jagged stroke with one fork, 420 m beyond the wall.
        let h = ro + rd * ((420.0 - ro.z) / rd.z);
        if h.y > 55.0 && h.y < 520.0 {
            let x = -150.0 + 0.118 * (520.0 - h.y) + 36.0 * (crowd_noise1(h.y / 38.0) - 0.5) + 10.0 * (crowd_noise1(h.y / 9.0) - 0.5);
            var gap = abs(h.x - x);
            if h.y > 150.0 && h.y < 300.0 {
                let fork = -150.0 + 0.118 * 220.0 + 36.0 * (crowd_noise1(300.0 / 38.0) - 0.5) + 10.0 * (crowd_noise1(300.0 / 9.0) - 0.5)
                         + 0.42 * (300.0 - h.y) + 14.0 * (crowd_noise1(h.y / 17.0 + 5.0) - 0.5);
                gap = min(gap, 1.6 * abs(h.x - fork));
            }
            c += vec3f(14.0, 16.0, 20.0) * bolt * crowd_sq(1.1 / (gap + 1.1));
        }
    }
    return c;
}

struct WorldFrag { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }

@fragment fn world(@builtin(position) px: vec4f) -> WorldFrag {
    let V = crowd_view();
    let t = crowd_time();
    let ro = V.eye;
    let rd = normalize(crowd_ray_ndc(V, crowd_ndc(px.xy)));
    var best = 1e9;
    var kind = 0;   // 0 sky, 1 ground, 2 cliff, 3 fortress, 4 beacon pole, 5 beacon lamp
    var n = vec3f(0, 1, 0);
    var beacon = 0;

    if rd.y < -1e-5 { best = -ro.y / rd.y; kind = 1; }
    // Valley sides: craggy displaced storm canyon cliffs (eliminates razor-straight geometric ramp edges).
    for (var side = -1.0; side <= 1.0; side += 2.0) {
        let denom = side * rd.x - 0.58 * rd.y;
        let tc0 = -(side * ro.x - 318.0 - 0.58 * ro.y) / denom;
        if denom > 1e-5 && tc0 > 0.0 && tc0 < best {
            let p0 = ro + rd * tc0;
            let crag = 28.0 * (crowd_fbm2(vec2f(p0.z * 0.012, p0.y * 0.025) + side * 4.7) - 0.45)
                     + 12.0 * (crowd_fbm2(vec2f(p0.z * 0.038, p0.y * 0.065) - side * 2.1) - 0.5);
            let tc = -(side * ro.x - (324.0 + crag) - 0.58 * ro.y) / denom;
            let ph = ro + rd * tc;
            let ridge_top = 150.0 + 95.0 * crowd_fbm2(vec2f(ph.z * 0.008 + side * 3.1, 1.7));
            if tc > 0.0 && tc < best && ph.y >= 0.0 && ph.y < ridge_top {
                best = tc; kind = 2;
                let slope_n = vec3f(-side, 0.58, 0.22 * (crowd_noise2(ph.zy * 0.05) - 0.5));
                n = normalize(slope_n);
            }
        }
    }
    // The fortress lies in one box. March only the ray's span inside it.
    let inv = 1.0 / select(rd, vec3f(1e-6), abs(rd) < vec3f(1e-6));
    let ta = (vec3f(-364.0, -1.0, -7.5) - ro) * inv;
    let tb = (vec3f(364.0, 165.0, 152.0) - ro) * inv;
    let lo = min(ta, tb);
    let hi = max(ta, tb);
    var s = max(max(max(lo.x, lo.y), lo.z), 0.0);
    let s_end = min(min(min(hi.x, hi.y), hi.z), best);
    for (var i = 0; i < 96 && s < s_end; i++) {
        let d = sw_fortress(ro + rd * s, t);
        if d < 0.004 + 0.0012 * s { best = s; kind = 3; break; }
        // The ragged breach is not a unit-gradient field, so steps are shortened.
        s += d * 0.6;
    }
    for (var i = 0; i < 3; i++) {
        let lamp = sw_light(i, t).pos;
        let tl = sw_ray_sphere(ro, rd, lamp, 0.7);
        if tl > 0.0 && tl < best { best = tl; kind = 5; beacon = i; }
        // The pole: a vertical cylinder of radius 0.12 m.
        let oc = ro.xz - lamp.xz;
        let a = dot(rd.xz, rd.xz);
        let b = dot(oc, rd.xz);
        let h = b * b - a * (dot(oc, oc) - 0.0144);
        if h > 0.0 && a > 1e-8 {
            let tp = (-b - sqrt(h)) / a;
            let y = ro.y + rd.y * tp;
            if tp > 0.0 && tp < best && y > 0.0 && y < lamp.y { best = tp; kind = 4; n = normalize(vec3f(oc.x + rd.x * tp, 0.0, oc.y + rd.z * tp)); }
        }
    }

    if kind == 0 { return WorldFrag(vec4f(sw_sky(ro, rd, t), 1.0), 0.9999999); }
    let p = ro + rd * best;
    var surf = CrowdSurface(p, n, -rd, vec3f(0.1), 0.8, 0.0, vec3f(0), 1.0, 0.0, 1.0, 0u);
    if kind == 1 {
        let st = sw_stream(p.xz);
        let water = (1.0 - smoothstep(2.1, 2.8, abs(st.x))) * f32(st.y > -1.0);
        let cells = sw_cells(p.xz);
        let patchy = crowd_fbm2(p.xz * 0.35);
        let puddle = smoothstep(0.55, 0.70, crowd_fbm2(p.xz * 0.12 + 9.0));
        surf.albedo = mix(vec3f(0.055, 0.045, 0.036), vec3f(0.035, 0.030, 0.026), patchy);
        // Scorched earth before the breach.
        surf.albedo *= 1.0 - 0.6 * f32(t >= SW_BLAST_T) * (1.0 - smoothstep(10.0, 45.0, distance(p.xz, SW_BREACH.xz)));
        surf.rough = mix(0.75, 0.12, puddle);
        // Rain-pocked mud, and ripples running down the stream.
        var tilt = 0.10 * (vec2f(crowd_noise2(p.xz * 2.3), crowd_noise2(p.xz * 2.3 + 31.0)) - 0.5);
        if water > 0.0 {
            surf.albedo = mix(surf.albedo, vec3f(0.012, 0.014, 0.016), water);
            surf.rough = mix(surf.rough, 0.06, water);
            let flow = st.y - 1.4 * t;
            tilt = mix(tilt, 0.05 * vec2f(sin(3.1 * st.x + 1.7 * sin(0.9 * flow)), sin(2.3 * flow + 2.0 * st.x)), water);
        }
        // Relief finer than a pixel is averaged away, not sampled.
        surf.n = normalize(vec3f(tilt.x, 1.0 + 0.03 * best, tilt.y));
        surf.ao = 1.0 / (1.0 + 0.35 * cells.x);
        surf.torch = saturate(0.5 * cells.y);
        if t >= SW_BLAST_T { surf.blast_vis = sw_crowd_shadow(p.xz, t); }
    } else if kind == 2 {
        // Valley canyon cliffs: genuine multi-scale Continuum Granite (weathered coastal quarry basalt/granite).
        let fp = continuum_fp_from_cone(max(crowd_pixel_m(V, best), 0.004), n, -rd);
        let gs = continuum_granite_surface(p * 0.24, n, vec3f(0.0, -1.0, 0.0), fp, ContinuumStatus[0], {{EXPOSURE}}());
        let strata = crowd_fbm2(vec2f(0.05 * p.z, 0.25 * p.y));
        surf.albedo = gs.albedo * mix(0.28, 0.56, strata);
        surf.rough = clamp(gs.roughness * 0.80, 0.18, 0.92);
        surf.n = normalize(mix(n, gs.normal, 0.85));
    } else if kind == 3 {
        surf.n = sw_fortress_normal(p, t);
        let fp = continuum_fp_from_cone(max(crowd_pixel_m(V, best), 0.003), surf.n, -rd);
        let gs = continuum_granite_surface(p * 0.50, surf.n, vec3f(0.0, -1.0, 0.0), fp, ContinuumStatus[0], {{EXPOSURE}}());
        // Coursed masonry: 2.4 x 1.2 m blocks dressed from Continuum Granite with storm-wet mortar joints.
        let along = select(p.x, p.z, abs(surf.n.x) > 0.7);
        let course = floor(p.y / 1.2);
        let block = vec2f(along / 2.4 + 0.5 * course, p.y / 1.2);
        let joint = min(abs(fract(block.x) - 0.5), abs(fract(block.y) - 0.5));
        let tone = 0.78 + 0.44 * crowd_lattice2(vec2i(floor(block)));
        let mortar = mix(0.32, 1.0, 1.0 - smoothstep(0.42, 0.47, joint));
        surf.albedo = gs.albedo * 0.68 * tone * mortar;
        // Rain-slicked fortress masonry retains Continuum roughness variance.
        surf.rough = clamp(gs.roughness * 0.72, 0.14, 0.88);
        surf.n = normalize(mix(surf.n, gs.normal, 0.78));
        surf.ao = mix(0.5, 1.0, saturate(p.y / 14.0)) * mix(0.75, 1.0, mortar);
        if t >= SW_BLAST_T {
            // The torn faces glow where the charge went off.
            let heat = exp(-sw_blast_age(t) / 1.5) * saturate(1.0 - distance(p, vec3f(60.0, 6.0, 9.0)) / 30.0);
            surf.emissive = vec3f(9.0, 2.6, 0.4) * heat * crowd_noise3(p * 0.7);
        }
    } else if kind == 4 {
        surf.albedo = vec3f(0.03); surf.rough = 0.4; surf.metal = 1.0;
    } else {
        let lamp = sw_light(beacon, t);
        surf.n = normalize(p - lamp.pos);
        surf.albedo = vec3f(0);
        surf.emissive = lamp.power * (0.12 * (0.6 + 0.4 * saturate(dot(surf.n, -rd))));
    }
    var lit = crowd_lit(surf);
    // Deliot-Belcour micro-facet glints on rain-wet fortress granite and storm stream water.
    if (kind == 1 && surf.rough < 0.25) || kind == 3 {
        let basis = continuum_surface_frame(surf.n);
        let ft = transpose(basis);
        let wo = ft * (-rd);
        let foot_m = max(crowd_pixel_m(V, best), 0.002);
        let uv_g = select(vec2f(p.x + p.z, p.y), p.xz, kind == 1);
        let gp = GlintParams(clamp(surf.rough, 0.08, 0.48), select(17.5, 16.0, kind == 1), 0.065, vec3f(0.045));
        let bolt = sw_lightning(t);
        if bolt > 0.01 {
            let wi = ft * SW_BOLT_DIR;
            if wi.z > 0.0 && wo.z > 0.0 {
                lit += vec3f(6.5, 7.6, 9.0) * bolt * sw_wall_light(p, t) * glint_eval(gp, wo, wi, uv_g, foot_m) * wi.z;
            }
        }
        let bpow = sw_blast_power(t);
        if bpow > 0.01 {
            let bpos = sw_blast_pos(t);
            let bd = bpos - p;
            let bd2 = dot(bd, bd);
            let wi = ft * (bd * inverseSqrt(bd2));
            if wi.z > 0.0 && wo.z > 0.0 {
                let brad = sw_blast_color(t) * bpow / (bd2 + 400.0) * surf.blast_vis * sw_blast_reach(p, bpos, t);
                lit += brad * glint_eval(gp, wo, wi, uv_g, foot_m) * wi.z * 0.55;
            }
        }
    }
    return WorldFrag(vec4f(lit, 1.0), min(crowd_depth(V, dot(p - ro, V.fwd)), 0.9999998));
}

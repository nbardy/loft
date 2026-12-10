// SPDX-License-Identifier: Apache-2.0
// The close clash's static world in one full-screen pass: the storm-dusk sky,
// the trampled mud and the stream ford across the seam. It is the first writer
// of CrowdHdr and CrowdDepth each frame. The water is a plane 8 cm up, so it
// hides the feet of whoever wades the ford.
{{ROWS}}
{{FIELD}}
{{GLINT}}

const GRID_W: u32 = {{GRID_W}}u;
const GRID_H: u32 = {{GRID_H}}u;
const CS_WATER_Y: f32 = 0.08;
// Low 16 bits count soldiers in a 2 m cell, high 16 count their torches.
@group(1) @binding(0) var<storage, read> CrowdCells: array<u32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}

fn cs_cell(c: vec2i) -> vec2f {
    if c.x < 0 || c.y < 0 || c.x >= i32(GRID_W) || c.y >= i32(GRID_H) { return vec2f(0); }
    let word = CrowdCells[u32(c.y) * GRID_W + u32(c.x)];
    return vec2f(f32(word & 0xffffu), f32(word >> 16u));
}
// Soldiers and torches per cell, bilinear between cell centres.
fn cs_cells(p: vec2f) -> vec2f {
    let F = crowd_field();
    let g = (p - F.grid_origin) / F.cell - 0.5;
    let c = vec2i(floor(g));
    let f = g - floor(g);
    return mix(mix(cs_cell(c), cs_cell(c + vec2i(1, 0)), f.x),
               mix(cs_cell(c + vec2i(0, 1)), cs_cell(c + vec2i(1, 1)), f.x), f.y);
}
// Signed distance across the stream, which crosses the seam at x = 6.5 heading north-north-east.
fn cs_ford(p: vec2f) -> f32 {
    let along = dot(p - vec2f(6.5, 0.0), vec2f(0.2747, 0.9615));
    return dot(p - vec2f(6.5, 0.0), vec2f(0.9615, -0.2747)) - 0.8 * sin(0.21 * along);
}

// Storm cloud over the soft sky, its underside lit by the dusk.
fn cs_sky(rd: vec3f, t: f32) -> vec3f {
    var c = cs_sky_soft(rd);
    if rd.y > 0.0 {
        let uv = rd.xz / (rd.y + 0.1);
        let cloud = smoothstep(0.3, 0.75, 0.65 * crowd_fbm2(uv * 1.1 + vec2f(0.03 * t, 0.0)) + 0.35 * crowd_fbm2(uv * 3.3 + 7.0));
        c = mix(c, c * vec3f(0.55, 0.5, 0.5) + vec3f(0.06, 0.03, 0.015) * exp(-rd.y * 4.0), cloud);
    }
    return c;
}

struct WorldFrag { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }

@fragment fn world(@builtin(position) px: vec4f) -> WorldFrag {
    let V = crowd_view();
    let t = crowd_time();
    let rd = normalize(crowd_ray_ndc(V, crowd_ndc(px.xy)));
    if rd.y > -1e-5 { return WorldFrag(vec4f(cs_sky(rd, t), 1.0), 0.9999999); }
    var len = -V.eye.y / rd.y;
    var p = V.eye + rd * len;
    let surface = V.eye + rd * ((CS_WATER_Y - V.eye.y) / rd.y);
    let water = abs(cs_ford(surface.xz)) < 2.4;
    if water { p = surface; len = distance(surface, V.eye); }

    let cells = cs_cells(p.xz);
    var s = CrowdSurface(p, vec3f(0, 1, 0), -rd, vec3f(0.05), 0.8, 0.0, vec3f(0), 1.0 / (1.0 + 0.3 * cells.x), saturate(0.5 * cells.y), 1.0, 0u);
    if water {
        // Dark water running south, roughened where the ranks churn it.
        let along = dot(p.xz, vec2f(0.2747, 0.9615)) + 1.1 * t;
        let ripple = 0.04 * vec2f(sin(5.0 * along + 3.0 * crowd_noise2(p.xz * 1.7)), sin(4.1 * along + 2.3 * p.x));
        s.albedo = vec3f(0.012, 0.014, 0.016);
        s.rough = 0.05 + 0.25 * saturate(0.4 * cells.x);
        s.n = normalize(vec3f(ripple.x, 1.0, ripple.y));
    } else {
        // Trampled mud with standing water in the ruts; wetter toward the banks.
        let patchy = crowd_fbm2(p.xz * 0.45);
        let puddle = smoothstep(0.58, 0.68, crowd_fbm2(p.xz * 0.3 + 9.0)) + (1.0 - smoothstep(2.4, 4.5, abs(cs_ford(p.xz))));
        s.albedo = mix(vec3f(0.075, 0.062, 0.048), vec3f(0.045, 0.040, 0.035), patchy) * mix(1.0, 0.6, saturate(puddle));
        s.rough = mix(0.8, 0.15, saturate(puddle));
        // Relief finer than a pixel is averaged away, not sampled.
        let tilt = 0.12 * (vec2f(crowd_noise2(p.xz * 3.1), crowd_noise2(p.xz * 3.1 + 31.0)) - 0.5);
        s.n = normalize(vec3f(tilt.x, 1.0 + 0.03 * len, tilt.y));
    }
    var lit = crowd_lit(s);
    // Deliot-Belcour micro-facet glints on churned stream water and wet mud puddles under the 8 hero torches.
    if water || s.rough < 0.35 {
        let up_v = select(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 0.0, 1.0), abs(s.n.z) < 0.9);
        let t_x = normalize(cross(up_v, s.n));
        let t_y = cross(s.n, t_x);
        let ft = transpose(mat3x3f(t_x, t_y, s.n));
        let wo = ft * (-rd);
        let foot_m = max(crowd_pixel_m(V, len), 0.0015);
        let gp = GlintParams(clamp(s.rough, 0.06, 0.35), select(17.5, 16.5, water), 0.055, vec3f(0.025));
        let uv_w = p.xz + select(vec2f(0.0), vec2f(0.0, 0.35 * t), water);
        for (var i = 0u; i < 8u; i++) {
            let flame = cs_torch(i, t);
            let d = flame.xyz - p;
            let d2 = dot(d, d);
            let wi = ft * (d * inverseSqrt(d2));
            if wi.z > 0.0 && wo.z > 0.0 {
                lit += (CS_FIRE * flame.w / (d2 + 0.6)) * glint_eval(gp, wo, wi, uv_w, foot_m) * wi.z * 0.45;
            }
        }
    }
    return WorldFrag(vec4f(lit, 1.0), min(crowd_depth(V, dot(p - V.eye, V.fwd)), 0.9999998));
}

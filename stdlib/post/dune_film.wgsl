// SPDX-License-Identifier: Apache-2.0
// Reusable Greig Fraser / DNEG Dune 35mm Film-Out Print LUT & Organic Grain helper.
// Operates in display-encoded sRGB [0, 1] space (e.g. post-develop, pre-swapchain):
//   - Monumental restrained desaturation preserving warm ember/amber accents
//   - Gentle print S-curve contrast without crushing shadow detail
//   - Cool-slate shadowed toe (soft filmic lift, never crushed digital black)
//   - Desaturated warm sand-amber highlight rolloff & bone-ivory specular shoulder
//   - Subtle optical vignette + luminance-weighted, spatially clumped 35mm film grain
//
// Parameters:
//   cIn     : display-encoded sRGB color in [0, 1]
//   pos     : fragment pixel coordinates (vec2f)
//   dims    : viewport dimensions in pixels (vec2f)
//   seed    : per-frame deterministic grain seed (u32)
//   ctrl    : vec4f(lutStrength, toeLift, grainStrength, warmHighlight)

fn dune_film_hash(p: vec2u, seed: u32) -> vec3f {
    var v = vec3u(
        p.x * 1664525u + seed * 374761393u,
        p.y * 22695477u + seed * 668265263u,
        (p.x ^ p.y) * 1103515245u + seed
    );
    v ^= v >> vec3u(16u);
    v *= vec3u(0x7feb352du, 0x846ca68bu, 0x27d4eb2du);
    v ^= v >> vec3u(15u);
    v *= vec3u(0x846ca68bu, 0x27d4eb2du, 0x7feb352du);
    v ^= v >> vec3u(16u);
    return vec3f(v >> vec3u(8u)) * (1. / 16777216.);
}

fn dune_film_grain(pos: vec2f, seed: u32) -> vec3f {
    // Spatially clumped 35mm silver-halide emulsion grain (68% fine + 32% half-res clump,
    // 82% monochrome luminance + 18% subtle film dye chroma).
    let fine = dune_film_hash(vec2u(pos), seed) - .5;
    let coarse = dune_film_hash(vec2u(pos * .5), seed + 97u) - .5;
    let g = .68 * fine + .32 * coarse;
    let mono = (g.x + g.y + g.z) * .3333333;
    return mix(vec3f(mono), g, .18);
}

fn dune_film_print(cIn: vec3f, pos: vec2f, dims: vec2f, seed: u32, ctrl: vec4f) -> vec3f {
    let lutStrength = ctrl.x;
    if lutStrength <= 0. { return cIn; }
    let toeLift = ctrl.y;
    let grainGain = ctrl.z;
    let warmHi = ctrl.w;
    var c = saturate(cIn);

    // 1. Monumental restrained color balance: calm cold cyan while keeping warm ember/amber alive.
    let y0 = dot(c, vec3f(.2126, .7152, .0722));
    let warmth = saturate((c.r - c.b) * 2.2);
    c = mix(c, vec3f(y0), mix(.24, .06, warmth));

    // 2. Gentle cinema print S-curve for sculpted midtone authority.
    let sc = c * c * (3. - 2. * c);
    c = mix(c, sc, .16);

    // 3. Cool-slate shadowed toe (soft filmic lift, never crushed digital black).
    let y1 = dot(c, vec3f(.2126, .7152, .0722));
    let toe = exp(-y1 * 8.2);
    let shadowRegion = smoothstep(.34, .02, y1);
    let slateLift = vec3f(.015, .020, .027) * toeLift * toe;
    let slateTint = mix(vec3f(1.), vec3f(.91, .96, 1.04), shadowRegion * toeLift * .55);
    c = c * slateTint + slateLift;

    // 4. Desaturated warm sand-amber highlight rolloff & bone-ivory peak shoulder.
    let y2 = dot(c, vec3f(.2126, .7152, .0722));
    let hi = smoothstep(.28, .95, y2);
    let topHi = smoothstep(.68, 1., y2);
    c *= mix(vec3f(1.), vec3f(1.055, 1.002, .912), hi * warmHi);
    let softCap = 1. - exp(-c * 1.28) / (1. - exp(-1.28));
    c = mix(c, softCap, .16 * hi * warmHi);
    let y3 = dot(c, vec3f(.2126, .7152, .0722));
    c = mix(c, vec3f(y3) * vec3f(1.03, 1., .95), .26 * topHi * warmHi);

    // 5. Subtle cinema optical vignette.
    let uv = pos / dims * 2. - 1.;
    let r2 = dot(uv * vec2f(.85, 1.), uv * vec2f(.85, 1.));
    c *= 1. - .10 * saturate(r2);

    // 6. Luminance-weighted organic 35mm film grain.
    if grainGain > 0. {
        let grainEnv = smoothstep(.02, .18, y3) * (1. - .65 * smoothstep(.62, .96, y3));
        c += dune_film_grain(pos, seed) * (.020 * grainGain * grainEnv);
    }

    return mix(cIn, saturate(c), lutStrength);
}

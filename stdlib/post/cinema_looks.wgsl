// SPDX-License-Identifier: Apache-2.0
// Reusable Cinema Film Print Emulsion LUTs, Linear Optical Halation & Organic Grain.
// Designed for bold, dramatic orbital chiaroscuro with rich, non-muddy color palettes
// (keeping warm ember/copper/brass glow alive against jewel sapphire/indigo/teal shadows).
//
// Operates in decoded linear display light (sRGB -> linear -> print grade -> sRGB)
// so exposure, shadow density, 3x3 print color separation, selective vibrance, and
// optical halation stay crisp and luminous instead of washing out into grey mud.
//
// Look IDs (ctrlA.x):
//   1 = Golden Terminator     (Kodak 2383 golden-hour sunrise print: blazing amber key, royal-indigo toe, warm rose-gold halation)
//   2 = Nocturnal Firefly     (deep velvet midnight-indigo nocturnal print, glowing practical firelight & copper warmth)
//   3 = Teal & Amber Cinema   (bold 3x3 print matrix separating cyan-teal shadows from honey-copper/orange highlights)
//   4 = IMAX 65mm Diamond     (clean neutral-white 65mm print, pitch-rich blacks, maximum hue-safe natural vividness)
//   5 = Kodak Copper-Emerald  (Vision3 500T / 2383 warm burnished copper-brass midtones + deep jade-navy shadows)
//
// Parameters:
//   cDisplay : display-encoded sRGB color in [0, 1] (e.g. post-develop)
//   haloLin  : linear-light local highlight energy for warm 35mm optical halation (vec3f(0.) if unused)
//   pos      : fragment pixel coordinates (vec2f)
//   dims     : viewport dimensions in pixels (vec2f)
//   seed     : per-frame deterministic grain seed (u32)
//   ctrlA    : vec4f(lookId, lutStrength, midLift, grainStrength)
//   ctrlB    : vec4f(exposureBoost, vibrance, halationGain, contrastBoost)

fn cinema_srgb_to_linear(c: vec3f) -> vec3f {
    let s = saturate(c);
    return select(s / 12.92, pow((s + .055) / 1.055, vec3f(2.4)), s > vec3f(.04045));
}

fn cinema_linear_to_srgb(c: vec3f) -> vec3f {
    let lin = max(c, vec3f(0.));
    return select(12.92 * lin, 1.055 * pow(lin, vec3f(1. / 2.4)) - .055, lin >= vec3f(.0031308));
}

fn cinema_film_hash(p: vec2u, seed: u32) -> vec3f {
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

fn cinema_film_grain(pos: vec2f, seed: u32) -> vec3f {
    // 65% fine + 35% half-res silver-halide clump, 84% luminance + 16% subtle dye chroma.
    let fine = cinema_film_hash(vec2u(pos), seed) - .5;
    let coarse = cinema_film_hash(vec2u(pos * .5), seed + 131u) - .5;
    let g = .65 * fine + .35 * coarse;
    let mono = (g.x + g.y + g.z) * .3333333;
    return mix(vec3f(mono), g, .16);
}

fn cinema_luma(c: vec3f) -> f32 {
    return dot(c, vec3f(.2126, .7152, .0722));
}

// Hue-safe selective vibrance in linear light: boosts muted hull patina, blued steel,
// and deep ocean while protecting already-saturated embers & emerald airglow from clipping.
fn cinema_vibrance_linear(c: vec3f, amount: f32) -> vec3f {
    if amount == 0. { return c; }
    let y = cinema_luma(c);
    let hi = max(c.r, max(c.g, c.b));
    let lo = min(c.r, min(c.g, c.b));
    let sat = (hi - lo) / max(hi, 1.e-4);
    let hiGuard = 1. - .58 * smoothstep(.58, 1.25, y);
    let gain = 1. + amount * (1. - sat * .72) * hiGuard;
    return max(vec3f(0.), mix(vec3f(y), c, gain));
}

// Soft photographic shoulder in linear light that preserves highlight hue without hard clipping.
fn cinema_soft_shoulder(c: vec3f, knee: f32) -> vec3f {
    let peak = max(c.r, max(c.g, c.b));
    if peak <= knee { return c; }
    let span = max(1. - knee, 1.e-4);
    let over = (peak - knee) / span;
    let compressed = knee + span * (over / (1. + over));
    let scaled = c * (compressed / max(peak, 1.e-5));
    let y = cinema_luma(scaled);
    let roll = smoothstep(knee, 1., compressed);
    return mix(scaled, vec3f(y) * vec3f(1.018, 1.0, .972), .16 * roll * roll);
}

fn cinema_apply_print_look(
    cDisplay: vec3f,
    haloLin: vec3f,
    pos: vec2f,
    dims: vec2f,
    seed: u32,
    ctrlA: vec4f,
    ctrlB: vec4f
) -> vec3f {
    let lookId = i32(ctrlA.x + .5);
    let lutStrength = saturate(ctrlA.y);
    if lookId <= 0 || lutStrength <= 0. { return cDisplay; }

    let midLift = ctrlA.z;
    let grainGain = ctrlA.w;
    let exposureBoost = ctrlB.x;
    let vibrance = ctrlB.y;
    let halationGain = ctrlB.z;
    let contrastBoost = ctrlB.w;

    var lin = cinema_srgb_to_linear(cDisplay);

    // 1. Exposure trim in physical linear light.
    lin *= exp2(exposureBoost);

    // 2. Open luminous midtones while keeping deep shadow anchor velvet-dark (never grey mud).
    if midLift != 0. {
        let y0 = cinema_luma(lin);
        let midMask = smoothstep(.007, .075, y0) * (1. - .55 * smoothstep(.45, .95, y0));
        lin *= exp2(midLift * midMask);
    }

        // 3. Real 35mm red-amber optical halation from bright speculars, lamps & Firefly bulb.
    if halationGain > 0. {
        var haloColor = vec3f(1.0, .34, .08);
        if lookId == 1 { haloColor = vec3f(1.0, .40, .14); }
        else if lookId == 2 { haloColor = vec3f(1.0, .30, .06); }
        else if lookId == 4 { haloColor = vec3f(1.0, .52, .24); }
        else if lookId == 5 { haloColor = vec3f(1.0, .38, .10); }
        else if lookId == 6 { haloColor = vec3f(1.0, .38, .12); }
        else if lookId == 7 { haloColor = vec3f(1.0, .36, .10); }
        lin += haloLin * haloColor * halationGain;
    }

    // 4. Selective hue-safe vibrance before film print emulsion split-tone.
    lin = cinema_vibrance_linear(lin, vibrance);

    // 5. Look-specific cinema print emulsion color matrix & shadow density.
    let y = cinema_luma(lin);
    let shadowW = smoothstep(.22, .003, y);
    let midW = smoothstep(.012, .12, y) * (1. - smoothstep(.48, .95, y));
    let hiW = smoothstep(.20, .85, y);
    let coolMask = saturate((lin.b - lin.r * .82) / max(y + .025, .025));
    let warmMask = saturate((lin.r - lin.b * .82) / max(y + .025, .025));

    if lookId == 1 {
        // Golden Terminator (Orbital Sunrise Kodak 2383): blazing rose-gold highlights,
        // rich royal-indigo shadow floor, luminous warm midtones, protected deep-blue ocean.
        let toe = vec3f(.0024, .0020, .0085) * exp(-y * 16.);
        let shTint = mix(vec3f(1.), vec3f(.76, .84, 1.32), shadowW * .84);
        let midTint = mix(vec3f(1.), vec3f(1.16, 1.00, .82), midW * (.62 + .30 * warmMask));
        let hiTint = mix(vec3f(1.), vec3f(1.22, 1.03, .76), hiW * .90);
        let oceanGuard = mix(vec3f(1.), vec3f(.86, .98, 1.18), coolMask * midW * .65);
        lin = lin * shTint * midTint * hiTint * oceanGuard + toe;
    } else if lookId == 2 {
        // Nocturnal Firefly (Eclipse Practical-Lit Indigo): deep velvet sapphire-indigo
        // shadows opposing molten amber-orange firefly/lamp glow, high sculptural drama.
        let toe = vec3f(.0012, .0030, .0092) * exp(-y * 17.);
        let shTint = mix(vec3f(1.), vec3f(.68, .88, 1.38), shadowW * .92);
        let warmFire = mix(vec3f(1.), vec3f(1.24, 1.02, .74), (.45 * midW + .85 * hiW) * (.30 + .70 * warmMask));
        let coolSteel = mix(vec3f(1.), vec3f(.82, .96, 1.22), coolMask * (.65 * shadowW + .35 * midW));
        lin = lin * shTint * warmFire * coolSteel + toe;
    } else if lookId == 3 {
        // Teal & Amber Cinema (Bold 3x3 Print Matrix): crisp luminous cyan-teal shadows
        // & steel opposing rich molten copper-amber highlights (zero grey mud).
        let mat3 = mat3x3f(
            vec3f(1.14, -0.05, -0.06),
            vec3f(-0.04, 1.04, 0.04),
            vec3f(-0.08, 0.08, 1.12)
        );
        lin = max(vec3f(0.), mix(lin, mat3 * lin, .68));
        let toe = vec3f(.0008, .0054, .0076) * exp(-y * 17.);
        let shTint = mix(vec3f(1.), vec3f(.62, 1.10, 1.24), shadowW * .90);
        let midTint = mix(vec3f(1.), vec3f(1.14, 1.01, .84), midW * (.42 + .50 * warmMask));
        let hiTint = mix(vec3f(1.), vec3f(1.20, 1.03, .76), hiW * .88);
        lin = lin * shTint * midTint * hiTint + toe;
    } else if lookId == 4 {
        // IMAX 65mm Diamond (Hoytema Pure Orbital Clarity): razor-clean neutral-white
        // highlights, pitch-rich true blacks, zero tint wash, vivid natural jewel color.
        let toe = vec3f(.0006, .0009, .0016) * exp(-y * 28.);
        let shTint = mix(vec3f(1.), vec3f(.94, .98, 1.07), shadowW * .45);
        let hiTint = mix(vec3f(1.), vec3f(1.01, 1.005, 1.00), hiW * .25);
        lin = lin * shTint * hiTint + toe;
    } else if lookId == 5 {
        // Kodak Copper-Emerald (Vision3 500T Heritage): deep jade-navy shadows echoing
        // the O(1S) emerald airglow limb opposing rich burnished copper & brass warmth.
        let toe = vec3f(.0016, .0048, .0056) * exp(-y * 17.);
        let shTint = mix(vec3f(1.), vec3f(.74, 1.08, 1.12), shadowW * .85);
        let copper = mix(vec3f(1.), vec3f(1.22, 1.03, .78), (midW * .78 + hiW * .68) * (.38 + .62 * warmMask));
        let oceanKeep = mix(vec3f(1.), vec3f(.84, 1.04, 1.16), coolMask * .62);
        lin = lin * shTint * copper * oceanKeep + toe;
    } else if lookId == 6 {
        // Clean Kodak 2383 Orbital (De-Golded, Tight Pitch-Rich Space Toe):
        // Neutral-ivory highlights (no heavy yellow cast), crisp deep sapphire-black floor,
        // rich natural copper/amber & sapphire ocean separation.
        let toe = vec3f(.0006, .0012, .0028) * exp(-y * 26.);
        let shTint = mix(vec3f(1.), vec3f(.86, .95, 1.16), shadowW * .64);
        let midTint = mix(vec3f(1.), vec3f(1.03, 1.00, .97), midW * .42);
        let hiTint = mix(vec3f(1.), vec3f(1.05, 1.01, .94), hiW * .55);
        let oceanGuard = mix(vec3f(1.), vec3f(.92, 1.00, 1.10), coolMask * midW * .45);
        lin = lin * shTint * midTint * hiTint * oceanGuard + toe;
    } else {
        // Refined Teal-Copper Print (Tight Ink Floor, Zero Muddy Wash):
        // Subtle 3x3 teal/copper separation with pitch-rich deep space toe.
        let mat3 = mat3x3f(
            vec3f(1.09, -0.03, -0.04),
            vec3f(-0.02, 1.03, 0.02),
            vec3f(-0.05, 0.05, 1.08)
        );
        lin = max(vec3f(0.), mix(lin, mat3 * lin, .52));
        let toe = vec3f(.0005, .0022, .0034) * exp(-y * 25.);
        let shTint = mix(vec3f(1.), vec3f(.78, 1.06, 1.16), shadowW * .72);
        let warmCopper = mix(vec3f(1.), vec3f(1.10, 1.01, .89), (.45 * midW + .65 * hiW) * (.35 + .65 * warmMask));
        lin = lin * shTint * warmCopper + toe;
    }

    // 6. Smooth photographic highlight shoulder (keeps solar bevels & bulb lush, never clipped).
    lin = cinema_soft_shoulder(max(lin, vec3f(0.)), .78);

    // 7. Display-encoded sRGB print S-curve, subtle optical vignette & organic emulsion grain.
    var s = saturate(cinema_linear_to_srgb(lin));

    if contrastBoost > 0. {
        let sy = cinema_luma(s);
        let sc = sy * sy * (3. - 2. * sy);
        let targetY = mix(sy, sc, contrastBoost);
        let ratio = targetY / max(sy, 1.e-4);
        let safeRatio = mix(1., clamp(ratio, .72, 1.32), smoothstep(.012, .09, sy));
        s = saturate(s * safeRatio);
    }

    let uv = pos / dims * 2. - 1.;
    let r2 = dot(uv * vec2f(.82, 1.), uv * vec2f(.82, 1.));
    s *= 1. - .07 * saturate(r2);

    if grainGain > 0. {
        let sy2 = cinema_luma(s);
        let grainEnv = smoothstep(.02, .16, sy2) * (1. - .68 * smoothstep(.62, .96, sy2));
        s += cinema_film_grain(pos, seed) * (.016 * grainGain * grainEnv);
    }

    return mix(cDisplay, saturate(s), lutStrength);
}

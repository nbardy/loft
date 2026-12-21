// SPDX-License-Identifier: Apache-2.0
// Stage A Linear HDR PBR-AOV Grading Library (Pure WGSL include fragment — zero @group/@binding).
//
// Inject into any post/print WGSL shader via the grade_aov template slot so foreground hero assets
// (split Direct / Diffuse / Glossy AOVs) can be shaped in linear scene-referred HDR BEFORE
// bloom, optical halation, display tonemapping, and show print LUTs — without edge halos
// or shifting the background environment.
//
// Exported symbols:
//   - grade_aov_demix_metal_base(rho_d, f0) -> vec4f(base, metal)
//   - grade_aov_fresnel_edge_tint(f0, metal, ndotv, edge_shift) -> vec3f
//   - grade_aov_ship_stage_a(direct, diffuse, glossy, albedo, f0, geo, ctrlA, ctrlB) -> vec3f

// Exact closed-form quadratic de-mixing theorem for Loft's existing AOV pair:
//   rho_d = base * (1 - metal),   f0 = 0.04 * (1 - metal) + base * metal
// Setting A = sum(rho_d), F = sum(f0), k = 0.12, u = 1 - metal gives:
//   k * u^2 - (A + F) * u + A = 0,   disc = (A + F)^2 - 4 * k * A = (B - k * u)^2 >= 0
// Uniquely recovers (base, metal) for every surface with B = sum(base) > 0.12 and
// guards the ultra-dark ambiguous manifold (B <= k, A > 0.01) toward dielectric (u = 1).
fn grade_aov_demix_metal_base(rho_d: vec3f, f0: vec3f) -> vec4f {
    let a_rgb = max(rho_d, vec3f(0.0));
    let f_rgb = max(f0, vec3f(0.0));
    let A = a_rgb.x + a_rgb.y + a_rgb.z;
    let F = f_rgb.x + f_rgb.y + f_rgb.z;
    let k = 0.12;
    let S = A + F;
    let disc = max(0.0, S * S - 4.0 * k * A);
    let u_small = clamp((S - sqrt(disc)) / (2.0 * k), 0.0, 1.0);
    let B = S - k * u_small;
    let is_ambig = (B <= k + 1e-4) && (A > 0.01);
    let u = select(u_small, 1.0, is_ambig);
    let metal = saturate(1.0 - u);
    let base = saturate(a_rgb + f_rgb - vec3f(0.04 * u));
    return vec4f(base, metal);
}

// Gulbrandsen-compatible physical grazing edge-tint Fresnel curve.
// Strictly pinned to clamp(f0, 0, 1) at ndotv = 1 and to vec3f(1.0) at ndotv = 0,
// with peak chromatic dip at ndotv = 1/6 via dip = ndotv * (1 - saturate(ndotv))^5.
// Scaled by saturate(metal) so dielectrics (metal = 0) stay strictly achromatic.
fn grade_aov_fresnel_edge_tint(f0: vec3f, metal: f32, ndotv: f32, edge_shift: vec3f) -> vec3f {
    let mu = saturate(ndotv);
    let one_minus = 1.0 - mu;
    let om2 = one_minus * one_minus;
    let schlick = om2 * om2 * one_minus;
    let dip = mu * schlick;
    let m = saturate(metal);
    let f_clamped = clamp(f0, vec3f(0.0), vec3f(1.0));
    let f_schlick = f_clamped + (vec3f(1.0) - f_clamped) * schlick;
    return clamp(f_schlick - edge_shift * (dip * m), vec3f(0.0), vec3f(1.0));
}

// Stage A linear HDR hero-ship vs background/planet AOV grade.
//
// Controls:
//   ctrlA = vec4f(shipGamma, shipDiffGain, shipSpecGain, bgGain)
//           If shipGamma <= 0.0, returns (direct + diffuse + glossy) bit-identically.
//   ctrlB = vec4f(shipCoolShadow, shipWarmEmitBoost, shipMidPivot, metalEdgeCool)
//           - shipCoolShadow    : cool steel tint in dark hull shadows (0 disables)
//           - shipWarmEmitBoost : warm emissive/firefly boost above pivot (0 disables)
//           - shipMidPivot      : linear luminance contrast pivot (<= 0 defaults to 0.34)
//           - metalEdgeCool     : [0..1] conductor diffuse-bleed guard + cool steel rim shift
fn grade_aov_ship_stage_a(
    direct: vec3f,
    diffuse: vec3f,
    glossy: vec3f,
    albedo: vec3f,
    f0: vec3f,
    geo: vec4f,
    ctrlA: vec4f,
    ctrlB: vec4f
) -> vec3f {
    let shipGamma = ctrlA.x;
    if shipGamma <= 0.0 {
        return direct + diffuse + glossy;
    }

    let shipDiffGain = select(1.0, ctrlA.y, ctrlA.y > 0.0);
    let shipSpecGain = select(1.0, ctrlA.z, ctrlA.z > 0.0);
    let bgGain = select(1.0, ctrlA.w, ctrlA.w > 0.0);
    let coolSh = max(0.0, ctrlB.x);
    let emitBoost = max(0.0, ctrlB.y);
    let pivot = select(0.34, ctrlB.z, ctrlB.z > 0.0);
    let metalEdgeCool = saturate(ctrlB.w);

    let bgScaled = (direct + diffuse + glossy) * bgGain;

    // Exact multi-sample anti-aliased foreground coverage from CinemaGeometry (sky miss = 50.0).
    let shipMask = saturate((49.2 - geo.w) / 14.0) * saturate(length(geo.xyz) * 2.2);
    if shipMask <= 0.001 {
        return bgScaled;
    }

    // Recover (base, metal) from existing albedo/F0 AOVs (zero extra buffers).
    let mb = grade_aov_demix_metal_base(albedo, f0);
    let metal = mb.w;

    // Guard pure conductors against neighbor diffuse bleed when metalEdgeCool > 0.
    let dClean = diffuse * mix(1.0, 1.0 - 0.35 * smoothstep(0.82, 0.98, metal), metalEdgeCool);

    // Split lobe scaling: shape diffuse hull bounce independently of metallic/clearcoat glints.
    let dGraded = dClean * shipDiffGain;
    let gGraded = glossy * shipSpecGain;

    // Pivot-anchored linear power contrast in dark/mid-dark regions; protects hot emitters above pivot.
    let linHull = direct + dGraded + gGraded;
    let y = max(0.0, dot(linHull, vec3f(0.2126, 0.7152, 0.0722)));
    let darkRegion = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
    let rel = max(y, 1.0e-4) / pivot;
    let targetY = pivot * pow(rel, shipGamma);
    let scale = clamp(targetY / max(y, 1.0e-4), 0.36, 1.35);
    var graded = linHull * mix(1.0, scale, darkRegion * 0.88 + 0.12);

    // Subtle cool steel shadow density on dark hull metal (avoids warm brown mud in shadows).
    if coolSh > 0.0 {
        let shW = 1.0 - smoothstep(0.02, 0.28, y);
        graded *= mix(vec3f(1.0), vec3f(0.86, 0.95, 1.14), clamp(shW * coolSh, 0.0, 1.0));
    }

    // Optional metallic cool steel rim shift via Gulbrandsen Fresnel edge-tint at peak dip (ndotv = 1/6).
    // Dielectrics (metal = 0) remain strictly unchanged.
    if metalEdgeCool > 0.0 {
        let edgeAmt = metalEdgeCool * smoothstep(0.25, 0.95, metal);
        let fBase = max(f0, vec3f(0.04));
        let fRef = grade_aov_fresnel_edge_tint(fBase, metal, 1.0 / 6.0, vec3f(0.0));
        let fCool = grade_aov_fresnel_edge_tint(
            fBase,
            metal,
            1.0 / 6.0,
            vec3f(1.4, 0.32, -1.6) * metalEdgeCool
        );
        let rimRatio = clamp(fCool / max(fRef, vec3f(0.04)), vec3f(0.78), vec3f(1.22));
        let specRimW = smoothstep(0.03, 0.35, y) * (1.0 - smoothstep(0.95, 2.8, y));
        graded *= mix(vec3f(1.0), rimRatio, specRimW * edgeAmt);
    }

    // Optional warm emissive/firefly pop above pivot on foreground pixels.
    if emitBoost > 0.0 {
        let warmHot = smoothstep(pivot, pivot * 3.5, y) * saturate((graded.r - graded.b) / max(y + 0.05, 0.05));
        graded *= 1.0 + warmHot * emitBoost;
    }

    return max(vec3f(0.0), mix(bgScaled, graded, shipMask));
}

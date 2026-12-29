// Cook #1, Track B. Diffuse wall exchange per unit extrusion length.
// One template per *shape*, reusable across scale and pigment changes.
// Storage stride 136 B. Low binary16 first, in Cook order:
//   0..27   Q[i,j], i < j in row order (reciprocity)
//  28..59   Z[i,a], four spatial aperture strips per wall group
//  60..67   A[i], group areas. Qii = Ai - sum(Qij, j != i) - sum(Zia).
// The fine-mesh Galerkin certificate R^T H_white^-1 R lives at bake time.
// It bounds compression error. Score half rounding separately against the
// unquantized grouped operator. Every connected component must reach a port.
alias MCT_Basis = array<u32, 34>;

// The portable bundle validator excludes native half packing. Couplings
// and areas are finite and nonnegative. Round to nearest, ties to even,
// including the subnormal-to-normal transition (1024 ticks).
const MCT_UNITS = 16777216.0;
fn mct_half_bits(x: f32) -> u32 {
    if x < 0.00006103515625 { return u32(round(x * MCT_UNITS)); }
    let bits = bitcast<u32>(x);
    let rounded = bits + 0xfffu + ((bits >> 13u) & 1u);
    return (rounded - 0x38000000u) >> 13u;
}

// Decode directly into units of 2^-24. This avoids any rounding while
// accumulating degrees, including very small edges beside large ones.
fn mct_ticks(h: u32) -> u32 {
    if h < 1024u { return h; }
    return (1024u | (h & 1023u)) << ((h >> 10u) - 1u);
}

fn mct_unpack_pair(word: u32) -> vec2f {
    return vec2f(f32(mct_ticks(word & 0xffffu)), f32(mct_ticks(word >> 16u))) / MCT_UNITS;
}

// Hottel crossed strings, edges oriented around a convex profile. Summing
// over contiguous facets telescopes to the four group endpoints. A bent
// group retains the extra arc length as positive internal self-exchange.
fn mct_exchange(a: vec2f, b: vec2f, c: vec2f, d: vec2f) -> f32 {
    return max(0.0, 0.5 * ((distance(a,c) + distance(b,d)) -
                           (distance(a,d) + distance(b,c))));
}

// Bake only. Eight groups of two facets each, from left rim to right rim.
// The reverse-oriented mouth spans x = 1 to 0. Accumulate decoded degrees
// in units of the smallest half (2^-24). An f32 sum can lose a tiny edge
// exactly at a half boundary and leave a negative reconstructed diagonal.
fn mct_pack_profile(wall: array<vec2f, 17>) -> MCT_Basis {
    var basis: MCT_Basis;
    var degree: array<u32, 8>;
    var edge = 0u;
    for (var i = 0u; i < 8u; i++) {
        let a = wall[2u*i];
        let b = wall[2u*i+2u];
        for (var j = i+1u; j < 8u; j++) {
            let q = mct_exchange(a, b, wall[2u*j], wall[2u*j+2u]);
            let bits = mct_half_bits(q);
            basis[edge/2u] |= bits << (16u * (edge % 2u));
            let ticks = mct_ticks(bits);
            degree[i] += ticks;
            degree[j] += ticks;
            edge++;
        }
        for (var p = 0u; p < 4u; p++) {
            let x = 1.0 - 0.25 * f32(p);
            let z = mct_exchange(a, b, vec2f(x,0), vec2f(x-0.25,0));
            let bits = mct_half_bits(z);
            basis[14u + 2u*i + p/2u] |= bits << (16u * (p % 2u));
            degree[i] += mct_ticks(bits);
        }
        // All edges of i have now been seen. Lane 7 projection onto the
        // nearest feasible half area leaves every reciprocal edge intact.
        let mid = wall[2u*i+1u];
        let area = distance(a,mid) + distance(mid,b);
        var bits = mct_half_bits(max(area, f32(degree[i])/MCT_UNITS));
        if mct_ticks(bits) < degree[i] { bits++; }
        basis[30u + i/2u] |= bits << (16u * (i % 2u));
    }
    return basis;
}

// Unit-width parabolic cross section. Builders support depth/width 0..8,
// including the flat limit. The pore is an extruded bowl profile.
fn mct_build_pore_cavity(depth_over_width: f32) -> MCT_Basis {
    let depth = clamp(depth_over_width, 0.0, 8.0);
    var wall: array<vec2f, 17>;
    for (var i = 0u; i <= 16u; i++) {
        let x = f32(i)/16.0;
        wall[i] = vec2f(x, 4.0 * depth * x * (1.0-x));
    }
    return mct_pack_profile(wall);
}

// Mirrored V groove. Resolve the rapidly changing escape near the rim
// with the Cook pilot cuts (0, 4, 16, 32, 64) on each wall.
fn mct_build_crease_cavity(depth_over_width: f32) -> MCT_Basis {
    let depth = clamp(depth_over_width, 0.0, 8.0);
    let cuts = array<f32,5>(0, 0.0625, 0.25, 0.5, 1);
    var wall: array<vec2f, 17>;
    for (var i = 0u; i <= 8u; i++) {
        let t = 0.5 * (cuts[i/2u] + cuts[(i+1u)/2u]);
        wall[i] = vec2f(0.5*t, depth*t);
        wall[16u-i] = vec2f(1.0-0.5*t, depth*t);
    }
    return mct_pack_profile(wall);
}

fn mct_ports(basis: MCT_Basis, i: u32) -> vec4f {
    return vec4f(mct_unpack_pair(basis[14u + 2u*i]),
                 mct_unpack_pair(basis[15u + 2u*i]));
}

// Raw symmetric S = Z^T (diag(A/rho) - Q)^-1 Z for one wavelength.
// Divide row a by sum_i Z[i,a] for fractions of incident power at a.
// Positive Schur elimination sums the Neumann series to all orders. At k
// fold every return to k into 1/Hkk, then route its escape, absorption
// and remaining inter-group paths to each neighbor. No bounce cutoff.
fn mct_transfer(basis: MCT_Basis, rho: array<f32, 8>) -> array<vec4f, 4> {
    var q: array<f32, 28>;
    var z: array<vec4f, 8>;
    var loss: array<f32, 8>;
    var s: array<vec4f, 4>;
    for (var i = 0u; i < 14u; i++) {
        let pair = mct_unpack_pair(basis[i]);
        q[2u*i] = pair.x;
        q[2u*i+1u] = pair.y;
    }
    for (var i = 0u; i < 8u; i++) {
        z[i] = mct_ports(basis, i);
        let area = mct_unpack_pair(basis[30u + i/2u])[i % 2u];
        loss[i] = area * (1.0 - saturate(rho[i]));
    }
    var first = 0u;
    for (var k = 0u; k < 8u; k++) {
        let r = saturate(rho[k]);
        var degree = dot(z[k], vec4f(1));
        for (var j = 0u; j < 7u-k; j++) { degree += q[first+j]; }
        // Store absorption times rho. The pivot stays positive even for
        // exactly black paint and never subtracts self-exchange from area.
        let pivot = loss[k] + r * degree;
        let inv = r / pivot;
        for (var a = 0u; a < 4u; a++) {
            s[a] += (z[k][a] * z[k]) * inv;
        }
        let next = first + (7u-k);
        var edge = next;
        for (var i = k+1u; i < 8u; i++) {
            let link = q[first + (i-k-1u)];
            let via = link * inv;
            z[i] += via * z[k];
            loss[i] += saturate(rho[i]) * link * (loss[k] / pivot);
            for (var j = i+1u; j < 8u; j++) {
                q[edge] += via * q[first + (j-k-1u)];
                edge++;
            }
        }
        first = next;
    }
    return s;
}

// Uniform RGB repaint. Direct illuminates the two center strips, sky the
// outer pair. These are incident radiances over disjoint areas. cavity_depth
// is normalized relief coverage (0 flat, 1 full profile). Mix the *responses*
// as the cavity resolves. Use mct_transfer directly for eight distinct paints.
fn mct_eval_recolorable(basis: MCT_Basis, albedo_rgb: vec3f, direct_in: vec3f,
                        sky_in: vec3f, cavity_depth: f32) -> vec3f {
    var w = vec4f(0);
    for (var i = 0u; i < 8u; i++) { w += mct_ports(basis, i); }
    let inner = w.y + w.z;
    let outer = w.x + w.w;
    // Match the numerator's summation order so unit illumination gives
    // exactly rho even if decoded port widths differ by a rounding unit.
    let area = inner + outer;
    let rho = saturate(albedo_rgb);
    let flat = rho * ((inner*direct_in + outer*sky_in) / area);
    let coverage = saturate(cavity_depth);
    if coverage == 0.0 { return flat; }
    // A neutral repaint has one transfer matrix even under colored light.
    // Keep the two port sums separate until after the solve. The two
    // 64-sample skin curves then need only 2 * 62 interior solves.
    let neutral = all(rho == rho.xxx);
    let channels = select(3u,1u,neutral);
    var center_return = vec3f(0);
    var rim_return = vec3f(0);
    for (var c = 0u; c < channels; c++) {
        // Black absorbs on contact. With white walls every connected
        // path escapes, including paths returning to the incident strip.
        if rho[c] == 0.0 || rho[c] == 1.0 {
            center_return[c] = inner*rho[c];
            rim_return[c] = outer*rho[c];
            continue;
        }
        var paint: array<f32, 8>;
        for (var i = 0u; i < 8u; i++) { paint[i] = rho[c]; }
        let s = mct_transfer(basis, paint);
        let escape = s[0] + s[1] + s[2] + s[3];
        center_return[c] = escape.y+escape.z;
        rim_return[c] = escape.x+escape.w;
    }
    if neutral {
        center_return = center_return.xxx;
        rim_return = rim_return.xxx;
    }
    let reflected = (center_return*direct_in + rim_return*sky_in) / area;
    // Every escaping path survived at least one bounce. Enforce that upper
    // bound at the last ulp under a white furnace, including HDR inputs.
    return min(flat, mix(flat, reflected, coverage));
}

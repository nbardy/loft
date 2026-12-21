// SPDX-License-Identifier: Apache-2.0
// Confidence-driven per-pixel adaptive sampling for multi-wave Cinema path tracers.
// Uses Welford online variance on perceptual radiance (direct + diffuse + glossy)
// stored in a 4-float state vector (n_px, mean_y, m2, converged) so converged
// pixels early-exit trace passes with zero extra storage buffer bindings.
const ADAPTIVE_SKIP_SENTINEL: u32 = 0xffffffffu;

fn adaptive_perceptual_y(rgb: vec3f) -> f32 {
    return max(dot(rgb, vec3f(.2126, .7152, .0722)), .35 * max(rgb.r, max(rgb.g, rgb.b)));
}

// Returns true when this pixel already converged on an earlier wave and should skip tracing.
fn adaptive_should_skip(waveIndex: u32, stepPx: u32, minSpp: f32, prevState: vec4f) -> bool {
    return waveIndex > 0u && stepPx == 1u && minSpp > 0. && prevState.w >= 1.;
}

// Updates per-pixel Welford state (n_px, mean_y, m2, converged).
// Converges once n_px >= minSpp and SEM <= tol * (mean_y + 0.015).
fn adaptive_step(prevState: vec4f, wave: u32, pitch: u32, totalRgb: vec3f, minSpp: f32, tol: f32) -> vec4f {
    let prev = select(prevState, vec4f(0.), wave == 1u);
    let nPx = prev.x + 1.;
    let yTot = adaptive_perceptual_y(totalRgb);
    let delta = yTot - prev.y;
    let meanY = prev.y + delta / nPx;
    let m2 = prev.z + delta * (yTot - meanY);
    var converged = 0.;
    if minSpp > 0. && pitch <= 1u && nPx >= minSpp {
        let varY = m2 / max(1., nPx - 1.);
        let sem = sqrt(max(0., varY / nPx));
        if sem <= tol * (meanY + .015) {
            converged = 1.;
        }
    }
    return vec4f(nPx, meanY, m2, converged);
}

// Piecewise-linear Inferno colormap for diagnostic sample-count heatmaps (invertible to +-0.2 spp).
fn adaptive_inferno(tIn: f32) -> vec3f {
    let t = saturate(tIn);
    let c0 = vec3f(.05, .04, .16);
    let c1 = vec3f(.34, .06, .43);
    let c2 = vec3f(.73, .21, .33);
    let c3 = vec3f(.97, .55, .10);
    let c4 = vec3f(.99, .96, .68);
    if t < .25 { return mix(c0, c1, t * 4.); }
    if t < .50 { return mix(c1, c2, (t - .25) * 4.); }
    if t < .75 { return mix(c2, c3, (t - .50) * 4.); }
    return mix(c3, c4, (t - .75) * 4.);
}

// Blends denoised indirect toward raw on converged high-SPP pixels to preserve micro-grain.
fn adaptive_raw_relax(baseRaw: f32, relaxGain: f32, count: f32) -> f32 {
    return saturate(max(baseRaw, relaxGain * smoothstep(24., 72., count)));
}

// LUT-aware Welford adaptive step: maintains unbiased linear variance (nPx, meanY, m2)
// and applies stop-gradient display Jacobian jEff only in the stopping test.
// Falls back to no early-exit when tolJnd <= 0.0.
fn adaptive_step_lut(prevState: vec4f, wave: u32, pitch: u32, totalRgb: vec3f, minSpp: f32, tolJnd: f32, jEff: f32) -> vec4f {
    let prev = select(prevState, vec4f(0.), wave == 1u);
    let nPx = prev.x + 1.;
    let yTot = adaptive_perceptual_y(totalRgb);
    let delta = yTot - prev.y;
    let meanY = prev.y + delta / nPx;
    let m2 = prev.z + delta * (yTot - meanY);
    var converged = 0.;
    if minSpp > 0. && tolJnd > 0. && pitch <= 1u && nPx >= minSpp {
        let varY = m2 / max(1., nPx - 1.);
        let sem = sqrt(max(0., varY / nPx));
        if max(0., jEff) * sem <= tolJnd {
            converged = 1.;
        }
    }
    return vec4f(nPx, meanY, m2, converged);
}

// Gates denoiser-to-raw relaxation on both sample count and post-LUT display SEM.
// Disables extra relaxation when tolJnd <= 0.0 while preserving baseRaw.
fn adaptive_raw_relax_lut(baseRaw: f32, relaxGain: f32, count: f32, semDisplay: f32, tolJnd: f32) -> f32 {
    var snrOk = 0.0;
    if tolJnd > 0.0 {
        snrOk = 1.0 - smoothstep(0.5 * tolJnd, 2.0 * tolJnd, max(0.0, semDisplay));
    }
    return saturate(max(baseRaw, relaxGain * smoothstep(24., 72., count) * snrOk));
}

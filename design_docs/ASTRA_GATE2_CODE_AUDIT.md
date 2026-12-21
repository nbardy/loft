# Astra · Gate 2 · Optics

**Accept the opt-in library on the measured domain. Keep legacy consumers frozen.** Review base `923e4538`. Apple M4, Metal, shared burst slots. The installed lab CLI ran both post graphs, including the PixelCtx tail. No Rust build or changes to crates, orbital_burn, Serenity sources, stock schedules, material rows, feature bits or legacy bakes. No new template slots. [Reproduction](../scenes/optics_library/README.md).

## Defects closed

- **The old furnace test was an identity.** It formed a mean from 16 entries and integrated those same entries. Any row passed. Its underlying half-vector quadrature also divided by π twice. The uniform 64² legacy DFG missed by 1.198% at roughness .1, μ=.001. [EdgeDfg](../stdlib/materials/edge_dfg.loft) now bakes white GGX **loss** with 2,048 cap samples per texel, 96 angular knots (μ=x³) and 64 quadratic roughness knots. Storage is 48 KiB. Integrate linear loss over [a,b] with weights (b−a)(2a+b,a+2b)/3 once per roughness. This costs 192 loads before caching, then eight per light. Only isotropic compensation is validated.
- **Independent furnace proof.** [Loft](../tools/loft-verify/optics/furnace.wgsl) integrates the actual added BRDF on the baked texture with two Gauss nodes per cell, encoding f32 bits losslessly. The [CPU integral](../tools/loft-verify/optics_numerical_oracle.py) integrates the single scatter in light coordinates, analytically over azimuth and with 65,536 midpoint elevations. Worst total error **0.0005854** over r ∈ {.1,.25,.45,.65,.96875,1} and μ ∈ {.001,.02,.1,.25,.6,1}. At α=1 the independent values are .921363 and .306853 for μ=.02 and 1. No pointwise white bound follows between cells.
- **Dielectric measure.** Independent epsilon clamps on μu|b|² and |b|² broke the weight identity near grazing. Eval now uses the matched directional density times the cancelled correlated Smith weight divided by |wi.z|. VNDF rejection terminates at zero, with separate Dirac masses. Only transmission in radiance transport gets (ηo/ηi)². Smooth normal exit integrates to 2.20 in radiance. Test passivity in importance mode. Delta if both axes are below .001, otherwise floor each at .001. The absolute 1e−5 index snap suppresses even grazing TIR in that interval. At Δn=.0001, f32 reconstruction still costs up to .245% relative PDF error in the probe.
- **Filtering and metals.** Preserve handedness through the Weingarten projection, normalize the zero-length Toksvig fallback to the requested trace, and reopen cones after focus. The 1/12 box covariance, 20× grazing stretch limit and single trace cap are approximations to the core of GGX, whose true variance diverges. Hold footprints fixed for reversals. Sum-of-squares conductor amplitudes and the factored Gulbrandsen quadratic avoid subtraction near the dielectric root. Clamp artist reflectance to .999. The exact no-interface case is n=1,k=0.
- **Pane.** The advertised 32 mm band was 65 mm. The center fallback used entry depth, Beer used incident cosine, channels shared one validity weight and the composite discarded the slab's T. Use refracted distance, the full incoherent series and four independently depth-tested taps per channel. The 16×8 proxy models a local slab. It cannot recover hidden surfaces. Rod on/off at fixed depth changed 58,501 pixels, **zero** outside the projected rod within 1/64 pixel raster tolerance.
- **Wrap.** A seven-pixel blocker exceeded the gather radius. The revised one-pixel fixture exposes the old two-probe skip. Walk every integer major-axis position only after the donor passes. Reject invalid, nearer and distinct intervening depths. Use axial inverse depth for perspective, affine depth for orthographic, and fixed mass including offscreen taps. Standard, reversed and orthographic decoding remain camera-owned. Preserve signed source color and alpha on composition. This is additive art direction. It does not conserve flux or guarantee continuity at visibility changes.

## Scores from shader readback

[The probe](../tools/loft-verify/optics/probe.wgsl) loads the actual WGSL dependencies. [The driver](../tools/loft-verify/optics/gpu.py) reads f32 storage and rgba16f images directly, separately from the Loft render and linkage checks.

| Quantity | Observed |
|---|---|
| 65,536 stratified samples, α=1, 1.5→1, normal | 32,768 nulls, exact |
| 1→1.5, α=(.30,.55), tilted view | R+T .969012, directional integral + null 1.000581, worst of eight signed-cosine bins .000749 absolute error |
| Independent random f64 check | null .5005 ± .0020 SE, importance totals .7431–.9862 over five cases |
| Transmission adjoint | max abs(ηi² fwd − ηo² rev) / max(1,ηo² rev) = 9.73e−7 |
| Sample vs reconstructed PDF, axis exchange | max relative 2.25e−6 and 1.07e−6 |
| Conductor vs f64, artist round trip | 2.72e−7 and 3.01e−7 maximum absolute error |
| Cylinder variance ratio at μ=.1, zero mean Toksvig trace | 100× and .25 |
| N-BK7 from 380 to 780 nm | Sellmeier vs f64 ≤2.60e−7, Cauchy vs Sellmeier ≤.000333 |
| 1 mm parallel pencil, R=.85 m, t=.46 m | back focus .71349–.74764 m, paraxial difference ≤1.75 µm |
| N-SF11, 60° incidence and apex | deviation 79.03°–63.97°, slab offset at μ=.8 and 135 mm thickness 54.94–52.44 mm |
| Two-interface spectral mean | 192 strata vs 65,536, peak signed linear RGB difference 3.08e−6 |
| Reversed infinite perspective, d=.05 and clear | 2 m and sky in the shader decoder. The hardware-depth beauty scenes use forward Z. |
| Beer split, 2.7 m | worst absolute 5.97e−8, absorbing slab maximum R+T .999993 |
| Odd 193² linear fixture | zero on uniform depth step, slope, blocker shadow, far wall and sky. Near step .35553, pinhole neighbour .07831, rod .81921 peak deltas |

The spectral check uses equal-energy illumination with diagonal D65 adaptation. The bench interpolates three RGB anchors and traces a persistent wavelength through disjoint solids, with eight events maximum. The raster frost and quartz core are appearance models. The grazing cone update is paraxial. The wrap guard sees resolved samples along a raster line, with 1% depth grouping. Vis64 ray range is only an approximation to axial z. Mixed coverage, unresolved slopes, off-axis range and tangencies can still produce artifacts.

## Motion and regression scope

At 384×216, translate horizontally by 1/8 pixel over 32 frames. Reuse eight periodic phases by integer translation with cropped borders. Compare linear Rec.709 luminance against eight subpixel strata of the unfiltered shader at each phase, holding the conductor and wrap on. Report RMS of first differences of the error and the summed tube signal relative to reference. In an earlier lighting setup the initial filter reduced RMS from .27481 to .05443 but retained only .837 of tube luminance. The environment attenuation incorrectly counted the filter width again. The final study fixes that and uses .32 covariance strength. With nine columns cropped on each side for the kernel and integer travel, **wrapped temporal RMS fell 73.2%**. Tube luminance was 0.38% above reference. The supersampling is horizontal only. The comparison covers a translating camera, with no claim of general temporal stability.

| Linear quantity | Unfiltered | Filtered |
|---|---:|---:|
| Temporal RMS before wrap | .277149 | .074520 |
| Temporal RMS after wrap | .277102 | .074346 |
| Per-frame pixel RMS after wrap | .193927 | .062294 |
| Tube luminance / reference before wrap | 1.024508 | 1.003833 |
| Total luminance / reference after wrap | 1.002150 | .997786 |

Smoke at 385×217 gave 4/8 passes (fused/unfused). The wrap fixture at 960×540 gave 7/12 including producer, standalone wrap and measurement. Zero-gain fused output exactly matched the legacy graph. Fused vs unfused differed by at most one 8-bit code, including legacy smoke. Separate intermediate half stores preclude a blanket bit-identity claim. Both original Serenity views at 1200×520 matched their archived v4 images byte-for-byte after RGBA decoding.

| Control | SHA-256 of decoded RGBA |
|---|---|
| Bridge wide | `7406d2816b0669472c5f46560a96bb61b91df97a7d82fbe6344a2619eeda3ee2` |
| Through glass | `921be5823c5348bc68eac40a3461c96be04b3183ab697fdbc36b15f1bcef96cd` |
| Smoke fused, identical to primary checkout | `1b95d3ea27d13dd44594d32064a5da78e472c14d8595a37b171b67a14d69dbab` |
| Smoke unfused, identical to primary checkout | `13b868acee05b62c4b3734641249fa5e964ae54973f5ff202ca387e778d5380e` |
| Zero-gain oracle | `8b7e617ac1cb769147f0601f5427d3281ecdee2cd27aed16c0898464c59dcc95` |

No archived full main gate manifest was available. These are scoped regression checks. No exclusive p95 benchmark or image approvals. Strict groups and hole lint passed, as did Loft WGSL validation on all 12 files and both recognizers on all 10 new Loft files. The full static command hit the host's ten-minute limit during corpus grammar checks. Separate whole-stdlib lint passed with legacy warnings.

## Visual proof

The [gallery builder](../tools/loft-verify/optics/publish.py) writes `~/git/loft/out/optics_library/index.html`. Seven comparisons, seven 8× absolute difference views and 17 measurements passed offline Chrome checks at 1440×1000 and 390×844 with zero missing assets. The curtain, A/B controls and 2.5× loupe were exercised on every pair. All differences are computed before WebP encoding. Use the raw scores for radiometry. Film development, grading, and the boundaries between synthetic fields can affect the displayed differences.

The two v4 shots use an isolated copy of the film graph. The column and metal highlights change less than the windscreen. The horizontal tube motion experiment measures the filtering effect independently of the combined metal plate. The separate quartz study uses procedural geometry. Neither the gallery nor the local lossless evidence is tracked by Git.

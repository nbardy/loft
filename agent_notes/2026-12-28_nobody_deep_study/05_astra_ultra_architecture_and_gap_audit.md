# Nobody × Loft | Architecture and gap audit

28 December 2026 · Chief Graphics Architect · Source audit, saved-image inspection and CPU calculations

**Decision. Keep GNM, the subdivided residual and the compact table concept. Replace the lighting and transport contract connecting them.** Put a calibrated rectangle in front of a constant-albedo head first. Make its reflection, the nose penumbra, the corneal window, the line on the tear film and the light reflected from a hair agree. Then fit the face under several such lights. Today we can make each of those cues individually plausible and still have them describe different rooms.

Three results drive that decision.

* At the default Tier portrait scale, **zero pixels can enter the fine dome branch**. Its minimum footprint is 0.308594 mm, past both cutoffs. The lost slope distribution has no corresponding update to the two GGX widths. Turning up dome height here has exactly zero effect.
* Under equal frontal irradiance a controlled sharp-lobe calculation gives **0.19044 vs 0.03090** at the highlight center for Tier's point-with-width approximation vs a nested rectangle of Nobody's key dimensions. At 15° tilt along the long axis it gives **0.00445 vs 0.02029**. This changes the shape read from the forehead even with identical geometry. This isolates the light integral under controlled conditions.
* The two Tier subjects already carry a strong geometry codec. On their saved meshes a circle defined in `400·uv` acquires median forehead aspect ratios **1.346 and 1.288**. A more accurate height decoder alone reproduces that distortion more accurately. Use the surface metric throughout.

**Evidence boundary.** “9.5” and “7.5” are the user's perceptual labels. No paired experiment establishes two points or apportions them to features. The public portraits are different people, cameras, lighting, crops and delivery formats. The author explicitly withholds the Gemini portraits and measurement programs. `alet` means *tool* here, as in a flashlight. Calling the missing inverse pipeline a shipped tool would give Loft a fictional dependency. I separate executable behavior, reported measurements, my numerical probes and proposed targets below. Nothing was rendered, profiled or compiled for this audit.

[Nobody's renderer and measurements](#1-what-makes-nobody-read-as-a-photograph) · [Loft gap and numerical probes](#2-where-loft-loses-the-photograph) · [Transfer decisions](#3-keep--adapt--reject) · [Ranked upgrades](#41-priority-order) · [Archive](#44-compact-means-all-character-specific-bytes) · [Frame budget](#45-m4-metal-at-1024²)

### Source key

All `:n–m` ranges are one-based, inclusive, in the local files. Prefixes below expand literally. The two Git revisions identify the checkouts. Generated Loft evidence is the working copy, including ignored outputs.

| Prefix | Exact path or file |
|---|---|
| N | `/tmp/ediz_nobody_repo` at `285b40c7970913da2d9d978711de83ea645ffe45` |
| S | `/tmp/ediz_nobody_repo/src` |
| L | `/Users/nicholasbardy/git/loft` at `10abad5531d73995113b72e9d00db5f28c69e8c0` |
| T | `L/out/tier_pyramid_v1` |
| V | `L/out/vertical_9_head/03_loft_openpbr_aaa_head` |
| C | `L/out/campaign_5h_hacky_stunning` |
| P | `T/tier3_hair_and_scene/tier_pyramid_compare.wgsl` |
| Schedule | `T/tier3_hair_and_scene/tier_pyramid_compare.loft` |
| D | `T/tier3_optics/tier3_voronoi_skin.wgsl` |
| O | `L/stdlib/materials/openpbr.wgsl` |
| Y | `S/cizici/yuzey.wgsl` |

The author counts 17,679 nonblank, non-comment-only lines in 394 files, including shaders. Some tables occupy single very long lines. Startup is reported at about 25 s on a desktop RTX 4060 Ti and about 4 GB during opening. This is weak evidence for an M4 frame budget. See `N/README.md:85–102,128–142`. Preserve `N/LICENSE:1–21` and the applicable attribution in `N/THIRD_PARTY_NOTICES.md:1–26` for copied code or data. The README credits earlier work at `N/README.md:144–172`. The inventions worth studying here are the selection, calibration, coupling and aggressive corrections of existing techniques.

## 1. What makes Nobody read as a photograph

### 1.1 The measurement pipeline we can actually recover

In the author's vocabulary `fotoğraf`, `portre` and `hedef` normally mean synthetic targets. `gerçek fotoğraf` means a real photograph. One invented man at **8, 24, 58, 90** supplies identity, age and motion. About thirty openly licensed real photos served as perceptual and global brightness, saturation and contrast references. Grids include 104² face color, 48×36 near an eye and 384² relief at 90. A text table can encode a small image. “No image files” says very little about how much of the solution was painted or measured. `N/README.md:85–102,106–126` is unusually candid.

| Evidence | What survives | What cannot be inferred |
|---|---|---|
| `S/huy/kanal.ts:11`, `S/fizik/au.ts:18`, `S/fizik/kivrim.ts:1–4` | Comments report optical flow of 16 expressions against rest, a laugh corner target cut from 14 to 7.5 mm, deviations of roughly 0.2–1.5 mm on 20 points, and expression furrows returned to rest coordinates with about ±1 mm matching. | Flow algorithm, lens fit, occlusion mask, depth source and uncertainty in the implied 3D motion. A 2D flow field alone cannot produce unique millimetres. |
| `S/cizici/studyo.ts:19–24` | The fitting notes describe ten clay views, 400 shadow-tested directions per point plus one bounce, nonnegative least squares, a key constrained by eye reflection, then 20 lamp placements with per-lamp renders. On 4,100 points in three views, L* RMS 8.1→6.3 at exposure 1.85. A separate rim experiment reports 5.7→4.7 on 7,000 points in four angles. | Whether fitted parameters generalize outside this head, camera and reference set. These are comment-level results, with no raw observations here. |
| `S/doku/renkharita.ts:1–3`, `S/doku/renkharita2.ts:1`, `S/doku/oksijenharita.ts:1`, `S/doku/ortaharita.ts:1–3`, `S/doku/deri.ts:132–146` | The stated procedure divides registered portrait response by own-light response, inverts a skin model and stores low/mid-frequency corrections. Later layers explicitly limit residuals, including .014/.026 adjustments, because shadows and bright reflections leak into the estimate. | Solver, regularization, frequency separation and color management of the inverse. An image ratio is biased by additive specular and nonlocal scattering. |
| `S/doku/harita.wgsl:64,246`, `Y:22,197`, `S/cizici/kamera.wgsl:4–7` | Blind feedback describes sand, stuck-on flakes, worm-like relief, wet plastic and a waxy .15–.40 narrow-lobe share. The camera notes compare real C/L .41/.36/.30 to .39/.36/.31 at L* 56/68/77. | A blinded score for this release, a pass rate or universal optimal coefficients. The six-observer remark about relief is a local diagnosis. |

**The actual `alet/`.** `S/alet/kur.ts:22–35` wires environmental interactions. `S/alet/fener/fener.wgsl:8–18` models an 11 mm source, 34° beam, .1225/max(r²,.0004) falloff and golden-angle sampling. `S/alet/ter/liste.ts:1–12` binds stable sweat glands to skin nodes, with .6 lognormal spread and 6 mm spatial modulation, two u32 per entry, capacity 65,536 and a stated .019/60 mm³/s scale. The film changes slopes and reflectance in `Y:97–117,161–166`. This is valuable evidence of consistency under a moving probe. `S/doku/basta.ts:62,83–104` does contain a ridge detector, on the **mesh**. It traces negative principal curvature with nonmaximum suppression, .10/.05 hysteresis, 6 mm minimum length and six smoothing steps. It does not extract the missing image atoms.

### 1.2 The compact inverse model, reconstructed from its forward decoder

The high-value representation is **separable latent cause plus located exception**. A region has a typical blood fraction, melanin, oxygenation, oil, crease direction and scale. A particular valley can still be in one precise place, have one side lifted and have a chromatic correlate. That registration survives movement.

**Spectral forward map.** With λ in nm, 400 through 700 every 10 nm, M melanin fraction, B blood fraction and O₂ oxygenation, `S/cizici/renk.ts:6–33,37–39` evaluates a finite epidermis over a thick dermis. In the notation below H and Hₒ are the tabulated hemoglobin spectra.

```text
Sλ = 2.3 (λ/500)^−1.421                 K₀ = 7.84·10⁷ λ^−3.255
Ke = 1.6 [M·6.6·10¹⁰ λ^−3.33 + (1−M)K₀]
Kd = 1.6 [B·5.356·10^−4 (O₂Hₒ+(1−O₂)H) + (1−B)K₀]
f = 1+Kd/Sλ                              Rs = f−√(f²−1)
a = 1+Ke/Sλ                              q = √(a²−1)
x = .06 q Sλ                             p = a sinh(x)+q cosh(x)
R₁ = sinh(x)/p                           T₁ = q/p
R = R₁ + T₁² Rs/(1−R₁ Rs)                R' = .47 R/(1−.53 R)
```

Integrate R′ through the CIE/D65 weights and normalize to linear RGB. `S/cizici/cizici.ts:101` and `S/cizici/temel.wgsl:38–46` move the 31 wavelengths out of the fragment path into a 64×64×4 lookup over log M [.005,.15], log B [.001,.15], oxygenation [.30,.95]. Blood also changes the diffusion scale. In mm it is `d = sacil · (.36,.128,.096) · (clamp(B,.004,.15)/.02)^(−.13,−.37,−.27)` componentwise. A change in redness now predicts a change in blur. Fitting RGB first and adding arbitrary redness and softness later loses that constraint.

**Slow fields.** `S/doku/ten.ts:24,32–34` reconstructs a 48² two-channel grid by `Pij = code−32 + Pleft + Pup − Pdiag` and exponentiates bilinearly filtered values with factor `4 ln(4)/127`. `S/doku/yasharita.ts:8–16`, `S/doku/yasisik.ts:2–3` and `S/doku/yassapma.ts:2–9` carry 52² absolute and 104² residual signals, 52² shine/grazing/roughness/oil fields and tangent deviations for 8/24 up to about ±.2126. Region settings in `S/doku/parlak.ts:2–18,23–36` include forehead (.8,.3,2,.026) versus cheek (1.8,0,1.7,.022) for shine gain, film, relief and mosaic. These are art direction, including hand corrections.

**Sparse fields.** Counts in `S/doku/ogrenci08.ts:1–2`, `S/doku/ogrenci24.ts:1–2`, `S/doku/ogrenci.ts:1–2` and `S/doku/ogrenci90.ts:1–2`, in that order, are 15,936/17,838, 21,936/18,127, 12,000/17,196 and 20,982/15,059 height/color atoms. Total **139,074**. Counting characters in just `kab` and `renk` gives 210,844 + 248,585 + 233,568 + 224,445 = 917,442 symbols. Even at a fixed six bits each that is **688,082 B** with tile coding, before the other grids. This is a representation cost, not an entropy lower bound. Four ages cannot be charged as one cheap portrait.

At 58, `S/doku/ogrencikur.ts:13–16,34–45` decodes eight six-bit symbols per atom. Two 12-bit centers are `(i+.5)·400/4096` in nominal chart mm, orientation `tπ/64`, transverse σ selected from {.3,.5,.85,1.45}, half-length from {1.3,2.4,4.4,8}. Magnitude is `exp(−4.4622+3.0756p/27)` with phase `2πq/24`. Color uses offsets proportional to `1.0606(p−31,q−31)/31` with strength suppression. The color width codebook is (.28,.45,.8,1.5) mm and its longitudinal scales use aspect codes (2.65,5.5,13,0) times width. The decoder explicitly scales weak short marks. `S/doku/ogrencikur.ts:18` describes an important exception to chart storage. The ear uses 3D samples because its UV stretches 2–5×. The grids include modulo-64 cumulative coding, `a+(b−a)s/63` dequantization and cubic B-spline expansion to 96² × four RGBA layers. Other ages use 64² tile counts with continuation at 63 and six-symbol records plus selective exclusions in `S/doku/yaskatman.ts:37–43`.

For local longitudinal coordinate u divided by half-length and transverse coordinate v divided by filtered σ′, `S/doku/harita.wgsl:170–185,210–212` gives the operative dictionary.

```text
σ′² = σ² + texel²/12                 amplitude multiplier = σ/σ′
W = max(1−u²,0)²                    G = exp(−v²/2)
h = W [ A (G−.5 exp(−v²/8)) + B₁ v G ]
(Δlog M, Δlog B) = W G (c,d)
```

The broad negative Gaussian has twice the width and half the amplitude. The even basis therefore integrates to zero across an infinite strip. The odd basis tilts it without a DC step. Truncation at six filtered widths is approximate. Height is further scaled by .42. `S/doku/deri.ts:221–228` bakes `atomH → ogrH` and `atomR → ogrR` as mipmapped R16F and RG16F. `S/doku/yaskatman.wgsl:13` refers to residual slope power after atoms at .95/.56 scales. That subtraction is the idea to steal. Filling already measured bands again creates noise on noise.


### 1.3 Tissue, the crease graph and the last fraction of a millimetre

**An irregular graph determines who touches whom.** `S/doku/deri.ts:193–197` and `S/doku/uret.wgsl:13–35` generate nodes in shuffled 4×4 phases over repeated sweeps. Earlier proposals are thinned (.12, .25, .5, then full). Hair roots can seed the field. Transform offsets by the positive square root of the metric and resolve them along and across the local tension axis. The squared exclusion distance `x∥²/a + a x⊥²` has unit determinant in this physical frame. It changes directionality without multiplying density. Reject within .78 L in a bounded ±4 neighborhood. A hash-priority thinning step gives pores with `R=min(1.45,1/√(π max(density,.01)))` and a code range .5R–1.5R, despite the wider comment. Diameters span .085–.66 mm.

`S/doku/uret.wgsl:37–48,56–74` approximates the anisotropic Gabriel graph. For candidate edge from 0 to b, reject if a third point e satisfies `eᵀM(e−b)<0`, equivalently lies inside the metric disk with diameter b. The search is bounded (±6, 72 candidates, eight neighbors), so there is no global triangulation guarantee. Packing seven 14-bit edges and four 7-bit pore references uses 126 of 128 bits. A .65/.35 two-Gaussian groove with characteristic widths .045 L and .12 L gives both a core and a shoulder. This avoids identical isotropic stamped dots. Adjacency, follicles and skin folds share a coordinate system.

**Domes are a separate close-up layer.** `S/hucre/kubbe.wgsl:5–21,49–52,94–119,257–269` uses a 27-neighbor soft Voronoi/power field in material space. For scale s=.54 mm, X in mm, jittered sites .08+.84ξ, unit axis e and stretch t, define

```text
x = X/s           d = t^(1/3)        u = d/t          K = dI + (u−d)eeᵀ
qᵢ = K(siteᵢ−x)                      det K = d²u = 1
wᵢ = exp[−5.5 (qᵢ·qᵢ − .55 zᵢ)]      H = 1 + (2.2/5.5) log Σwᵢ
∇X H = (4.4/s) Kᵀ (Σ wᵢ qᵢ)/(Σ wᵢ)
```

That derivative holds for fixed sites, K and unwarped input. A domain warp needs its own Jacobian. A finite 27-site neighborhood is also an approximation under stretch. The gate includes `(1−uzakta) smoothstep(1.2,3.2,log₂(.54/fp))`. Additional warped bands at .40/.10/.03, a .075 mm pore scale and .16 grain affect the response. Before local mixing, the shine multiplier is `(.5+.6 bp^1.5)(.4+1.2 H.z)(1−.8 gz)·1.25(1+.25 ag.w)` for nonnegative dome signal bp, blended site mark H.z, pore gz and oldest-age weight ag.w. Dome tops, pit darkening, color and glints are correlated. Subtracting a softened baked contribution as analytic detail comes in is more important than the particular hash.

**The crucial operation is what happens when the detail disappears.** `S/doku/deri.wgsl:165–170,196–197,249–257,274` distinguishes projected support from the extent used to turn off work. For physical pixel vectors fₓ,fᵧ, the code uses `Sp=.25(fₓfₓᵀ+fᵧfᵧᵀ)`, `fp=2√max(λmin,λmax/64)` and `fpu=2√λmax`. The .25 is a filter convention, three times the per-axis variance of a unit box. Cell gates differ at .21/.25 mm. Gaussian filtering adds covariance and attenuates amplitude by the square root of the determinant ratio. Mip moments yield a term proportional to `.5g² min(1,(2.2 fpu/(2c))²) (M₂−μμᵀ)` with numerical floors.

For one family of grooves the missing per-axis variance is computed explicitly.

```text
sp = tr(Sp)/2                    rᵢ = [sᵢ²/(sᵢ²+sp)]^(3/2)
b = 1.3(a−1)
vc = 21.3 (1+.5 b²) (Dz/L)² [1−kc²(.74 r₁+.26 r₂)]
```

Squaring kc matters because it gates **amplitude**. Pores contribute a separate .0128-scaled term. Long folds inject greater slope variance perpendicular to their direction. Mean darkening includes `[1+(1−.12kc)tr Σ]^(−1/2)`. A tuned `.35(1−.85 film)Σ` plus baseline and periocular terms yields principal widths starting at `√(2 max(λᵢ,.001))`. These are approximations to a filtered distribution, including empirical compensation for sparse steep pits. `Y:197` collapses the two widths to a geometric mean for this skin lobe. Claiming fully anisotropic area-light shading would overstate the implementation.

### 1.4 The studio is a light integral, a visibility estimator and a camera

**Normalization.** `S/cizici/studyo.ts:6–16,26–31,38–41,45–55` defines a target near (0,−.01,.05) m. The active `HEYKEL` settings override some constructor defaults. For x=w/(2d), y=h/(2d), frontal projected solid angle is

```text
F(x,y) = 2 [ x atan(y/√(1+x²))/√(1+x²) + y atan(x/√(1+y²))/√(1+y²) ]
L = E / [.65 F(x,y) + .35 F(.55x,.55y)]
```

This is the sum of two co-centered emitters. The center has full radiance, the outer strip .65. Moving the barn door or changing width need not silently change the calibration. At neutral camera the preset is approximately as follows.

| Emitter | Width × height, distance in m | Azimuth, elevation | E/π | Temperature | Strata |
|---|---|---|---:|---:|---|
| Key | 1.25 × 2.10, 1.30 | −44°, 43° | 1 | 5600 K | 4×4 |
| Fill | 3.60 × 2.40, 1.70 | 87°, 15° | .13 | 5600 K | 4×2 |
| Rim | .30 × 1.40, 1.40 | 129°, 27° | .14 | 5450 K | 2×4 |

The lights partially follow the camera and the rim has a .052 m flag setting. Default framing corresponds to .37 m at 1.5 m with an 85 mm aperture model at f/5 and focus d−.055 m. Camera-follow is an authored portrait rig. Switch it off when testing relighting.

**Linearly transformed cosines.** `S/cizici/ltc.ts:6–24,27–57` fits a transformed clamped cosine to height-correlated GGX. With t=M⁻¹l,

```text
g(l) = max(t.z,0) / (π |det M| ‖t‖⁴)
A = ∫ f₀(l) dω                  S₅ = ∫ f₀(l)(1−v·h)⁵ dω
```

Here f₀ includes the projected cosine and unit Fresnel. The loss sums `|f₀−A g|³/(g+pGGX)` over one sample from each proposal at each point of a 14² grid, divided by 14². The fit takes up to 90 Nelder–Mead iterations and uses a separate 40² grid for amplitudes. The stored inverse is scale-normalized by its yy entry. The runtime reads precomputed data (`S/cizici/cizici.ts:101`). `Y:2,19,119–120,142–156` indexes a 16² texture split into 16×8 inverse-matrix and amplitude halves by `√(1−N·V)` and `clamp(log(α/.05)/log(14),0,1)`. Very smooth corneas fall outside this fit.

After transforming the four corners into the view-aligned lobe frame, normalize, clip against the horizon and integrate. A spherical edge a→b contributes `n·(a×b) acos(a·b)/(2π√(1−(a·b)²))` with winding and limit handled. `S/cizici/temel.wgsl:13–35` uses a rational approximation and horizon closure. Sum both nested quads to get normalized Q. Diffuse uses πQ in the unwarped frame. Specular uses `L Q [F₀ A + (1−F₀)S₅]` per lobe with its own frame and weight.

**The shipping estimator has exceptions.** Key and fill in live use LTC, modulated by hair and a visibility correction approximately `saturate(fv/f + Vhistory − wv/w)`. Here f and fv are unoccluded and occluded specular sample sums, w and wv their diffuse counterparts. The diffuse estimate acts as a control variate. Guard empty sums, early-out invisible lights and skip many fully lit samples. At <.12 mm lash shadows still warrant sampling. For the narrow rear light the author's comment reports 40–60% underestimation in the LTC tail. Live uses fixed **2×5 GGX quadrature** there. Portrait mode integrates sampled visibility and GGX directly. Comparing a settled portrait to a moving live approximation can measure this difference in addition to the quality of the art.

**Separate normals, with one important exception.** `Y:21–28,134–150,176–179,194–197` and `S/cizici/cizici.ts:28`, ignoring explicit place-dependent adjustments, give

```text
nf ≈ n₀ − N                                     k = smoothstep(.08,.24,|nf|)
nP = normalize(N + yn + nf mix(mix(1.6,1.15,film),1,k))
a = .92 √(puruz.x puruz.y)                      y = S.yag smoothstep(.1,.9,oil)
αsharp = a(.92−.27y)                            αbroad = min(a+.16,.7)
p = mix(mix(.34+.30 oil,.8,y),.95,film)        F₀ = .028(.8+.4 oil) parlak
```

`PEGIM=1.6` amplifies a **small resolved departure** on the reflective normal. Deep creases return to gain 1 to avoid white lines. There is also a distinct **mesh curvature** term in `S/cizici/cizim.wgsl:52–57`. Normal derivatives from perspective barycentrics widen both lobes by `α′=√(α²+min(.18,.5(‖dn‖²+‖dm‖²)))`. It covers different power from the material moments. A film fills some microrelief. The grazing response also depends on light/view half-angle. `yn` includes a local cheek correction. Across all ages diffuse and specular can see different relief. **Pure 58 has `ortu = false`** and both specular lobes then use the same reflective frame. Away from 58 the broad frame can suppress fine perturbations and retain selected deep ones. `GNOR=(1.6,.3,1.6,0)`, `GDER=(1,1,1,0)`, `GAGR=(1,1.6,1,2.7)` and `DAGR=(1,.8,1,.3)` are keyed to the four ages. Some sums exceed unity. Diffuse is debited by an approximate directional `1−alb` before later local interventions. There is no general furnace guarantee for the finished picture. Copying 1.6 onto the whole normal would amplify anatomical errors and aliasing.

### 1.5 How to diffuse exactly once

`S/cizici/golge.wgsl:4–14` uses a .3 mm plus 1.5-texel slope-dependent receiver offset and converts the light-depth difference to millimetres. The ear transmission shape includes `(.22,.085,.06) exp[−(.32,.95,1.05) max(1.5,s)]` with a 7→5 mm fade. It estimates a light path, with the usual single-depth ambiguity for disjoint occluders. `S/cizici/gorus.wgsl:9–15` accumulates visibility with motion awareness. `S/cizici/cizici.ts:111` allocates the atlas at 4×5 key tiles. The full 16×1024² + 16×512² depth16 allocation is 4096×5120 or **40 MiB** before any other buffers.

Shadow, cavity and bounce do different jobs. `S/cizici/sekme.wgsl:1–11`, `S/cizici/isin.wgsl:7–26` and `S/cizici/topla.wgsl:5–8` maintain a 16-entry hit ring, updating a cosine-hemisphere direction with .2 mm bias and .4 m reach through a BVH. A hit fetches prior exit radiance by packed UV, a miss sees the room. There is an eye adjustment and a separate escape fraction. This can put warm light from the cheek onto the underside of the nose. Scalar darkening cannot do that. `S/cizici/uvtek.wgsl:5–14` and `S/cizici/uvgecis.wgsl:1–14` handle source, exit, seam and update coverage, including reduced hidden updates.

**One radial profile, seven basis functions.** Normalized Burley has radial density `p(r)=(e^(−r/d)+e^(−r/(3d)))/(4d)` and area density `p(r)/(2πr)`. `Y:5–18,134–151,168–176` interpolates weights in log d between .07,.10,.14,.20,.28,.36,.44 mm, then normalizes. The seven Gaussian σ values are 0,.12,.25,.5,1,2,4 mm. At red d=.36 the weights are (.051,.169,.117,.275,.249,.139,.001)/1.001. Per channel, the core of the calculation with A diffuse reflectance, ignoring separately added transmission, hair and artistic terms, is

```text
Ldiff ≈ (1−alb) cavity/π · [ A Σᵢ₌₀² wᵢ Eᵢ + √A Σᵢ₌₃⁶ wᵢ (Gσᵢ * (√A E)) ]
```

* Fine terms run at the visible surface. `S/cizici/cizim.wgsl:54–58` supplies a coarser normal around .45 mm for small footprints, blended away over .17–.24 mm. `E₀=E(n₀)`, `E₂=E(n₂)`, `E₁=mix(E₀,E₂,.6)/|mix(n₀,n₂,.6)|`. The middle approximation assumes local linearity of irradiance with normal. These are **three local lighting responses**, no screen convolution of finished skin color.
* Broad terms are UV diffusion of premultiplied source and valid mass. `S/cizici/harita.wgsl:8` and `S/cizici/yay.wgsl:1–7` scale the step by `10⁻³ σ/|∂P/∂u|` or its v counterpart. Separable seven-tap weights are .39894 at zero and .24197,.05399,.00443 on each side. Successive **incremental** σ are .5, √.75, √3 and √12 mm because variances add. The first result uses the full chart, broader results use reduced resolutions including a quarter-scale intermediate. Each axis divides by max(filtered validity,10⁻⁴) and re-binarizes validity above .02. Per-axis lengths compensate stretch approximately and cannot remove arbitrary shear.
* A constant white field stays constant in the ideal normalized sum. Fine chromophore marks keep a local factor, broad red light travels around the nose and the specular image escapes diffusion. Applying all seven weights again in a postpass would destroy that separation.

**Time and color complete the illusion.** Trace `S/cizici/cizici.ts:42,79,184,265–275,285–291,310,324–343`, `S/sayfa/kopru.ts:32`, `S/sayfa/kademe.ts:11–16`, `S/sayfa/hafif.ts:32–35` and `S/sayfa/sahne_isci.ts:63,73,179,264`. Full settings include 1024 UV, 512 bounce and 1024 key tiles. Adaptive resolution, checkerboarding, intermittent UV updates and alternating bounce/diffusion matter. The renderer has idle accumulation after ten frames up to 256, while the page passes `birik:false`. Portrait accumulation is a separate path. `S/cizici/taa.wgsl:7–20` uses Halton jitter, motion and YCoCg history controls. Do not assign every frame the cost or quality of every branch.

`S/cizici/kamera.wgsl:3–8,14–16,21–31` mixes .028 bloom before exposure, applies `u(x)=.18(x/.18)^1.35` half per channel and half by luminance, saturation 1.1, toe factor `y/(y+.006)` and a shoulder above .45 with `t=(x−.45)/.55`, `.45+.55t(1+t/41.6)/(1+t)`. It mixes .35 channel and .65 luminance compression, encodes sRGB, sharpens luma at about .9 px and adds correlated grain and dither. These decisions affect black level, perceived texture and highlight hue. Fit optical parameters in linear space with this stage disabled.


### 1.6 Form comes before the skin

**Sculpt → cage → detail.** `S/yontu/adam.ts:6–38` starts with ellipsoids including cranium center (0,41,2) and radii (77.5,90,99) mm and facial volume (0,−30,22)/(62,72,76). `S/yontu/taban.ts:1–4,35–47` adds a symmetric cubic radial field of the form `g + Σ wᵢ[(‖p−cᵢ‖/50)³ + mirrored term] + affine`. `S/yontu/alan.ts:10–33,54–69` carves apertures and the lid region. These constructive operations and fitted offsets do not guarantee a unit distance gradient.

The shipping cage consumes a precomputed, mirrored 58×104×70 field at 4 mm with cubic interpolation (`S/kafes/taban.ts:1–8,15–39`). `S/kafes/kafa.ts:24–26,47–73` keeps seam UVs, masks and feature curves through three rounds of Catmull–Clark, reaching about 165,000 points (`N/README.md:59`). `S/kafes/izdus.ts:17–21,33–65` excludes the mouth fissure and projects the exterior toward the zero set. The Newton displacement is of the form `−f∇f/‖∇f‖²` with up to six steps, 1.5 mm per step, 3 mm total and .004 mm stop criterion. Projection alone would tend to close an intentional gap.

`S/kafes/hedef.ts:1–6,22–33,39–73` allocates XYZ changes to early levels (.20/.15 mm quantization), scalar normal displacements at finer levels (.055/.07 mm) and XYZ exceptions for clearance (.045 in code despite a .03 comment). A further .08 mm scale captures corrections around brow, temple, cheek and chin from lighting. That decomposition is the critical anatomy result. Tangential change moves a landmark and the silhouette. A small normal residual often cannot. The fit also has a risk. Relief inferred from a single shaded image can bake a particular key into the cheek.

**Four examples of ageing.** `S/yas/yas.ts:1–19` blends `X₅₈+ΣwᵢΔXᵢ`, only adjacent weights active. For interval fraction u use `u′=u+b u(1−u)` with b=.12,0,.28, followed by a C¹ ramp with end width .16. The display-to-internal curve even maps 18→16.3. Wrinkle depth keys are (0,.1,1,1.6), sag (0,.08,1,2.2), eye spacing (57.9,63.8,63.8,63.8) mm. `S/doku/yasboya.ts:1–7` spells out a subtler detail. The 58-year bake stays fixed. Other ages have absolute base and mid-level pigment grids, a 1024² detail layer each and separate optical fields. Persistent moles and lip markings are separated from age-specific spots. The man looks older because the shape, folds, pigmentation, lid position, hair and dynamics move together. These four tuples cannot predict a second person's growth.

**Mechanics.** `N/README.md:57–81`, `S/fizik/ag.ts:1–18,52–66`, `S/fizik/kas.ts:1–31` and `S/fizik/kur.ts:52,136–151` describe the 58-year base with 51,855 tetrahedra, attachments and springs, fat/muscle/ear moduli 2.5/6/70 kPa, 23 muscle entries including six pulls, 1/480 s steps and idle coalescing. Write rest shape gradients gᵢ and displacement uᵢ. The passive part of `S/fizik/coz.wgsl:17,68–105` can be read as

```text
F = I + Σ uᵢ ⊗ gᵢ                   J = det F                  λ* = λ+μ
Ψ = μ/2 (‖F‖²−3) + λ*/2 (J−1)² − μ(J−1)
P = μF + [λ*(J−1)−μ] cof F + (η/h)(F−Fprev)
fᵢ = −V₀ P gᵢ
```

P vanishes at rest for a static element. Add fiber, contact, attachment and inertial terms. The rest lattice terminates inward columns on a medial sheet and stitches across thin regions, or uses springs toward bone elsewhere. Graph coloring separates conflicting vertex updates. Eight lanes cooperate per vertex for a local `H δ = f` update. With the other vertices held fixed, `F→F+δ⊗gᵢ` is rank one, hence `det F′ = J + δ·cof(F)gᵢ` exactly. This makes a step limit near J=.1 cheap. It does not prove nonpenetration between distinct surfaces.

`S/fizik/harita.wgsl:7–19` and `S/cizici/ten.wgsl:14` transfer Green strain to the chart. Surface area ratio is `Js=√max(.05,det(I+2E))`. A vascular capacity term is `.15+.85/(1+(pressure_kPa/4.5)²)`, with a target scaling roughly as capacity divided by `√clamp(Js,.4,3)` plus reactive changes. Drainage is around .12 s, refill around .6 s times an age factor, four-neighbor diffusion .5 mm²/s with a .2 step coefficient limit. Compression whitens skin, then relaxes on a different clock from the mesh. A close-up animation obtains more from this shared state than from another octave of static noise.

### 1.7 Eyes and mouth are moving optical boundaries

**Eye.** `S/goz/goz.wgsl:31,39–52,185–196,263–275` blends the 11.6 mm scleral sphere with a corneal conic `(x²+y²+.8s²−15.6s)/15.6`, `s=12.6−z`, over about .25 mm. Analytic roots seed three Newton steps. Refract into index 1.336. The iris coordinate `(r−rp)/(5.9−rp)` stretches as the pupil changes. March roughly 2.86–3.48 mm into the anterior chamber, two coarse steps or 8–15 in close-up below .08 mm, then four bisections. Relief derivatives use `h=max(.012,.5fp)` and a .62 slope factor. The wet outer surface has much smaller α near the cornea (.018 toward .08). One surface reflects a sharply bounded window while another, deeper surface has parallax and pigmentation.

**Where the incoming ray entered matters.** `S/goz/kostik.ts:1–29`, `S/goz/goz.ts:57–58`, `S/goz/goz.wgsl:197–213` precompute 16 incidence angles over 0–88°, exploiting rotational symmetry. At each angle shoot 300² rays from a perpendicular plane spanning ±8.2 mm, trace to a nominal rp=1.65 mm iris and splat flux

```text
ΔΦ = (16.4/300)² (1−F) [1−smoothstep(5.5,6.3,rentry)]
Ecell = filtered ΣΔΦ/(.2 mm)²         x̄entry = filtered Σ(ΔΦ xentry)/filtered ΣΔΦ
```

Bilinear splat followed by a 3×3 tent, 64² cells at each angle, RGBA16F costs **512 KiB shared**. Rotate light azimuth into the lookup frame and rotate the entry point back. Four samples for the key and two for each other light test the lid aperture at that entry. `S/goz/goz.wgsl:58–73` distinguishes the front/back lid test from the separate lash curtain. An averaged entry is imperfect across a hard occluder. `S/goz/goz.wgsl:106–123` also adjusts the reflected key and lash appearance artistically. The iris itself has a view-dependent key correction with `GZ_ONE=.6` and a visibility floor, including `GZ_KISV=.60` under squint (`S/goz/goz.wgsl:31,158,197–207`). A fitted catchlight provides weak evidence for absolute camera calibration.

**Contact.** `S/goz/ek.ts:61,78–82`, `S/goz/kapak.wgsl:78–93` and `S/goz/goz.wgsl:328–333` form a 192×7 quadratic Bézier strip between lid and globe. Width is approximately .30+.25·wetness mm plus age correction, upper ×.7. `S/goz/yama.ts:1–19` and `S/cizici/cizici.ts:238–242` add an adaptive PN patch near the eye with a .18 mm target and blend based on (.115−fp)/.045. The bright tear line breaks because the strip normal, lashes, lid and reflected source all change. Painting a line in iris coordinates cannot yield that behavior through a blink.

**Mouth.** `S/agiz/ek.ts:42,44–68` and `S/agiz/dudak.wgsl:12–24` construct a 256-point lip ring with smooth quadratic contact. `S/agiz/dudakboya.wgsl:14–18` uses a distance falloff `exp[−(d/w)^1.6]` with attenuation shaped like (r,r^1.6,r^1.6). `S/agiz/hazir.wgsl:12–28` estimates aperture area from 32 sections, `A=(2·halfWidth/32)Σ max(yU−yL,0)`, updates the jaw with `R₁R₀ᵀ` and makes three shadow checks per view with a .25 mm small-gap skip. `S/agiz/agiz.wgsl:49–76,189,207–216` separates enamel, saliva and mucosa. A highlight uses α=.074 and F₀=.056 with a .32 reduction in selected regions, adding `min(.12,.4Σ|∂N|²)` to α². Wet tissue reflects the aperture. The dark slit, bright tooth and specular inner rim correspond to the same opening.

### 1.8 Hair occupies the space between lighting and compositing

**Fiber optics and footprint.** `S/kil/kok.ts:1–16` anchors roots barycentrically. `N/README.md:65–69` reports 197,162 hairs. `S/kil/kil.wgsl:37–68,97,105–118` implements a Chiang/d’Eon family with η=1.55, longitudinal roughness .18, tilt .0436 rad, variances v,.25v,4v for R, TT, TRT and a higher-order tail. For Fresnel F and internal angles, `T=exp(−2σa cosγt/cosθt)`, `R=F`, `TT=(1−F)²T`, `TRT=TT·T·F`. White-fiber medulla response has a 64×32×32 table. A grey beard changes scattering as well as absorption.

`S/kil/kapsama.ts:1–14` integrates the square pixel intersected by an infinite strip. For unit screen tangent let c=max(|tₓ|,|tᵧ|), s=min, A=(c+s)/2, B=(c−s)/2. At u=|x| use the signed primitive

```text
F(x) = sign(x) · { u/c                                      if u < B
                   .5−max(A−u,0)²/max(2cs,10⁻⁹)             otherwise }
coverage = F(d+r) − F(d−r)
```

The projection of a square is a trapezoidal density. Its integral gives a linear middle and quadratic corners. End caps and curved segments require further approximations. At a horizontal tangent the result reduces to overlap with a unit interval.

**Actual K=3.** `S/kil/kil.wgsl:228–257,285–298,345–361` slices work to ≤16 px, cascades three inverted-depth/ID keys through atomic maxima and independently sums fixed-point coverage scaled by 4096. The packing over .28 m uses 19 ID + 13 depth bits or 20 ID + one fuzz flag + 11 depth bits. The latter gives about .137 mm depth bins, large relative to a fine strand. `S/kil/kil.ts:23,98–111` budgets six u32 per pixel or **24 MiB** at 1024². An 8×8 resolve merges adjacent pieces of a strand, composites the retained samples front to back and estimates the unseen part.

```text
C ← C + T αᵢ cᵢ                  T ← T (1−αᵢ)
R = max(Σall α − Σretained α, 0)
Ttail ≈ exp(−βR)                  β ≈ 1 → .97
Cfinal = C + T [(1−Ttail) ctail + Ttail Cskin]
```

The tail uses a weighted proxy with further beard/grazing adjustments. It cannot recover a hidden fiber's exact color. The gain is that a pale crossing strand really obscures a dark one at the front.

**Coupling.** `S/cizici/ten.wgsl:3–11` and `Y:140,150–151,158–160,168,190–192` use root tint raised to 1/J and optical depth `τ=map.r/J` with `J=clamp(√det(I+2E),1,4)`. For c=N·L, `e=exp(−1.5τ/max(c,.15))`, direct multiplier `e+(1−e)map.g`, ambient multiplier `k+(1−k)map.g` with `k=exp(−1.55·.785·1.5τ)`. Specular takes a square-root variant. Stretch dilutes the roots without sliding the follicles. Compression saturates by design.

Peach fuzz is partly geometry (up to 24k two-segment fibers, 12–23 μm diameter), partly a layer. `S/kil/kil.wgsl:228–242` and `S/sayfa/kopru.ts:85–86` thin geometry by footprint and silhouette, cutting it beyond about .21 mm. The analytic layer uses `v=√(max(N·V,0)²+.03)`, `τ≈.02`, HG phase `.9(1−g²)/(4π(1+g²−2g cosθ)^(3/2))` with g=.4 and single-scatter factor `c/(c+v)[1−exp(−τ(1/c+1/v))]`. The finite tangent path avoids a white outline. The source fades do not coincide perfectly. Loft should make explicit and analytic optical depths complementary.


## 2. Where Loft loses the photograph

### 2.1 What I see, and what a saved image cannot prove

I inspected `N/docs/ages.jpg` (1600×840, 58 third) and `N/docs/eye.jpg` (1080×720), `T/metal_live/s0_t1_portrait.png`, `T/metal_live/s1_t1_portrait.png`, `T/metal_live/s1_t1_eye.png` and `V/metal/elder_fast.webp`. The first montage has a broken temple-to-cheek sheen, folds that turn around the cheek volume and a changing jaw and hairline. The eye detail shows a window interrupted by lashes, scleral vessels and a discontinuous wet lower rim. In the Tier portraits the upper forehead has a long smooth bright band, the nose makes a sharply bounded shadow and the lower cheeks remain inflated even under aged markings. The warm crescent in the eye survives better than the far eye's window. Some lash spacing and the dark beard edge are exceptionally regular. In the Vertical plate small marks are plentiful, including dark angular ones around the forehead, ear and eye. A photograph of an artifact cannot identify a buffer bug. `V/REPORT.md:14–18` describes a previous 16 KiB fan failure and rebuild, so I would not attribute the current marks to it without a fresh isolation test.

These observations motivate the following source tests. JPEG, crop, accumulation, age mismatches and the difference between an orthographic and a perspective portrait prevent a direct pixel-error comparison. `L/agent_notes/2026-12-28_tier_pyramid_vertical_slice/05_SIDE_BY_SIDE_REPORT.md:4,12–22,32–39,45–54` is the prior claim under audit. Its qualitative diagnosis of wax is useful. The promised score jump, cause of the time spikes, meaning of K and scope of the compact archive need qualification.

### 2.2 The wiring is the first defect

`P:1–6` imports the experiment's own material, optics and hair modules. **Tier does not call OpenPBR.** Improving `O` in isolation changes zero pixels of the Tier comparison. `Schedule:13–53` runs a dirty-subject bake, then key depth, head, additive hair, finish. Two separate 1024² RGBA16F baked targets cost 16 MiB. The material fetch uses bilinear level-zero values (`P:171–187`). A 31-wavelength conversion still runs in `P:252–258` via `T/tier2_tables/tier2_ogrenci.wgsl:125–146`. Baking or table lookup is the obvious place to buy back time.

| Operation | Tier source and behavior | Nobody counterpart | Causal diagnosis |
|---|---|---|---|
| Camera, key, visibility | `P:34–37,48–87,283–292` orthographic, camera-relative key (−.87,.73,.96) normalized, one shadow projection with nine taps, analytic fill and rim | `S/cizici/studyo.ts:6–16,26,38–55`, `Y:142–156` | A PCF edge is determined by the shadow texel and filter. Area-light penumbra changes with receiver/blocker separation and source orientation. The reflected rectangle needs that same source. |
| Surface relief | `P:259–271` adds `domes.xy−fields.slope` in the rotated frame. `D:91–115` modulates AO and roughness using pit and crown | `S/doku/deri.wgsl:165–170,249–257`, `Y:134` | Tier knows the mean tangent departure and drops a complete band at distance. The broad lobe then sees only the mesh. |
| Reflection | `D:120–158` takes `α²=r⁴+.0036`, broad perceptual r=.48–.65 on macro, sharp .22–.36 on micro, narrow fraction .15+.27 oil. Its “LTC” is directional fuzz. `P:273–280` only gives the key an RGB skin highlight | `Y:19,119–120,142–156,197` | A constant α floor of .06 has no rectangle orientation, distance or second window. The broad fraction often dominates a smooth field. |
| Body energy | `D:195–220` uses `1−.028(.8+.4 oil)`, one averaged color response plus transmission and vellus. `P:272` chooses 6.5, 3.1 or 1.75 mm | `Y:135,176`, `S/cizici/golge.wgsl:4–14` | Fixed normal-incidence debit misses directional escape. Constant thickness misses silhouettes, ear folds and backlight. The spec function occurs twice in source, but the first alpha is discarded. RGB spec is added once. A compiler may remove the unused work. |
| Diffusion | `D:161–186,195–218` plus `P:423–449,466–480` | `Y:5–18,150,168–176` | Angular wrap is followed by a second spatial smoothing of already pigmented tissue, including through-light and vellus. The sharp plate is correctly protected. |
| Eyes and mouth | `P:190–225,293–302` hard-coded gaze/centers, iris lookup, flat Lambertian oral components | `S/goz/goz.wgsl:197–213,328–333`, `S/agiz/agiz.wgsl:189,207–216` | Wet interfaces should follow contacts and reflect independently visible sources. |
| Roots and hair | `P:252–280,311–323,338–351,385–420` has root pigment, undercoat, AO and spec attenuation, then additive hair | `S/cizici/ten.wgsl:3–11`, `S/kil/kil.wgsl:285–298,345–361` | A welcome fix for transparent scalp. It cannot give general ordered crossings or the angular self-shadow of a changing hairstyle. |
| Development | `P:457–464,478–480` vignette, .86 exposure and ACES-like fit with .22 desaturation, linear output to swapchain | `S/cizici/kamera.wgsl:3–8,14–31` | A linear swapchain output can be correct given target conversion. Compare after exactly one display encoding. Do not use tone compensation to tune oil. |

### 2.3 Three falsifiable calculations of the wax mechanism

**A. The signal that cannot arrive.** From `P:48–58,262–271` and `D:21–24,91–115`,

```text
f = halfSpan_mm / (512 max(|N·V|,.15))
kdome = 1−smoothstep(.075,.225,f)       kpore = 1−smoothstep(.047,.125,f)
```

| Crop | Minimum f in mm | Dome and pore behavior |
|---|---:|---|
| Portrait | 158/512 = .308594 | Both zero everywhere. The function returns (0,0,1,0), losing its AO and roughness terms too. |
| Eye | 44/512 = .085938 | Dome nearly fully present face-on, fully gone for abs(N·V) ≤ .382. Pores already in transition, gone below .688. |
| Hairline | 58/512 = .113281 | Dome gone below .503, pore gone below .906. |

Tier 2 creases and pigment remain. At portrait distance Nobody also fades expensive cells. The difference is the evolution of the **remaining distribution**. `T/tier2_tables/tier2_manifest.json:893–908` gives subject 0 forehead mean oil .586349, dome height .005914 mm, slope RMS .021244. In `D:141–148` a non-wet unrooted point at that oil has sharp share **.30831**. Feeding the same number into `Y:197` with `S.yag=.5`, no film or age multiplier, gives **.60957**. The parameters are not calibrated equivalents. This comparison identifies a plausible over-weighted smooth lobe. It does not prescribe doubling the sharp contribution before filtering. For scale, a .02124 small-angle RMS amplified by 1.6 becomes about .034 rad, roughly 1.95° of normal variation and about 3.9° of reflected-ray motion near normal incidence. The relevant question is which part of that motion lies below the pixel.

**B. Controlled area integration, CPU only.** Isolate one sharp isotropic lobe, perceptual r=.30, F₀=.028, V=(0,0,1). Put the key on axis at z=1.30 with the above 1.25×2.10 and .55 nested rectangle. Tilt N by β toward the short or long axis. Remove occlusion, fuzz, tone, albedo and motion. Compare unit frontal irradiance. Use the projected GGX of `D:120–128` and `S/cizici/temel.wgsl:48–50`. The gates are unity in this test.

```text
b = r⁴ + .0036 for Tier point, r⁴ for sampled rectangle
u = N·V       w = max(0,N·L)       h = normalize(V+L)       t = N·h
F = .028 + .972(1−V·h)⁵
B(L) = F w b / [2π (1+(b−1)t²)² (w√(b+(1−b)u²) + u√(b+(1−b)w²))]
q = (x,y,1.30)          L = q/|q|          dω = 1.30 dx dy / |q|³
point = B(V)            box = Σ cⱼ B(L) dω / Σ cⱼ Lz dω          cⱼ ∈ {.65,.35}
```

| β | Point | Rectangle, short-axis tilt | Rectangle, long-axis tilt |
|---:|---:|---:|---:|
| 0° | .190442 | .030903 | .030903 |
| 5° | .070932 | .028438 | .030392 |
| 10° | .015367 | .019500 | .027466 |
| 15° | .004445 | .007508 | .020286 |
| 20° | .001710 | .002212 | .010147 |

I used uniform midpoint sums, 256² per box. Denominator .7867560, center .03090252 at 128² and .03090266 at 256². Center ratio **6.16×**. At 15° the two rectangle responses differ by **2.70×** with exactly the same N·V. No scalar roughness adjustment to this point source can reproduce both. The result predicts a narrow hot streak sitting inside a much smoother broad lobe in Tier. It tests source geometry, without claiming to measure the error of Nobody's LTC fit or the ratio of photographed pixel values.

**C. Two softness operations and a unit mismatch.** Tier first blends fine `.58 nmacro·l+.42 nmicro·l` with wraps `max(n·l+w,0)/(1+w)²`, `w=r/(5+r)`, r=.45,1.20,3.50 mm. At the mathematical terminator and equal normals the latter return approximately .0705,.1359,.2066. With nominal red masses the wrapped cosine is already **.1072** before any neighbor is read. Each wrap integrates to π over the sphere, so this is directional redistribution, not an arbitrary unnormalized addition.

Next `P:423–449` takes eight rounded samples per ring of the pigmented plate, rejecting incompatible tissue, depth and hair τ, with per-channel renormalization. The wrap has blood-adjusted radius. The screen stage uses fixed radii. Its survival `.75 exp(−2r/R)+.25 exp(−6r/R)` implies **R=6d**. Hence Tier's (3.5,1.2,.45) mm corresponds to d=(.5833,.20,.075) mm, versus Nobody's (.36,.128,.096) at B=.02 and unit multiplier. The red masses across boundaries .225,.825,2.35 are (.170496,.300647,.328583,.200274). At portrait framing 3.50 mm reaches **11.34 px**.

For the continuous Burley mixture `E[r²]=14d²`. For a normalized 2D Gaussian mixture it is `2Σwᵢσᵢ²`. For the Tier rings it is `Σwᵢrᵢ²`. Ignoring discrete rejection, the Tier red ring moment is **2.9874 mm²** vs its own continuous **4.7639**. Nobody's nominal seven-band target is **1.7972 mm²** vs **1.8144** continuous. Local normal bands are only surrogates, so the actual point-spread function depends on geometry. The specific defect is a broadened terminator plus spatial loss of pigment and small shadow edges. “Double SSS” is defensible shorthand for those two operations. There are no two consecutive Burley convolutions. Replacing the screen kernel while leaving the wrap in place preserves the primary ambiguity.


### 2.4 The anatomy and distillation gap is measurable

**GNM Tier 0 → Tier 1.** `T/tier1_geom/build_tier1_geom.py:80–108,262–305,395–477,511–545,661–679,685–716,746–828` does one subdivision with propagated group masks, corner UVs and a separate smile. Subject 1 starts from −.48 times the first 173 fitted identity coefficients, twelve offsets and spatial patches. Sculpted normal changes of order ±1.7 mm plus slides, jaw and neck edits are authored. The pose channel includes a scalar strain based on `tanh[5.5(.70 εminor+.30 εmajor)]` using log stretches, and a local visibility estimate from 80 nearby elements with exponential attenuation. `P:128–154` rotates a frame per triangle for the smile.

`T/tier1_geom/tier1_manifest.json:107–122,311–326,415–417,612–614` records 17,821→70,956 vertices, 35,324→141,296 triangles. For 49,751 skin vertices the signed i8 normal/tangent/bitangent triples relative to the CC limit use 149,253 B. Skin reconstruction RMS .004231/.004211 mm is about **.014 portrait pixel**. Excellent codec. It measures fidelity to our own sculpt. It says nothing about orbital recess, zygomatic plane, nasolabial fat, lower-jaw angle or neck insertion relative to a second identity. The recipe changes the surface of a derived head without independent multi-view constraints on the skull. A higher subdivision count cannot estimate missing volume.

**My mesh probe.** I read `T/tier1_geom/FacetTier1.bin` as three float4 per triangle and `T/tier1_geom/MeshTier1.bin` as four float4 per vertex, subject stride 72,000 vertices, following `P:94–96,128–142` and `T/tier1_geom/build_tier1_geom.py:719–722,771–786,812–818`. Rest pose, first corner component 0, centroid |x|≤45, y∈[320,355], z≥80 mm, mean vertex normal z≥.4. This is a reproducible central forehead proxy, without a visibility test. Reject |det U|<10⁻⁹, zero rejected. For each triangle,

```text
U = 400 [uv₁−uv₀  uv₂−uv₀]       J = [P₁−P₀  P₂−P₀] U⁻¹
G = JᵀJ                           s± = √[(tr G ± hypot(G₁₁−G₂₂, 2G₁₂))/2]
area = .5 |det U| s+ s−           aspect = s+/s−
```

Sort each statistic separately, take the first cumulative triangle area ≥ q of total. The median ratio need not equal the ratio of medians.

| Subject | Triangles | Area, mm² | Median s− | Median s+ | Aspect p05 / p50 / p95 |
|---|---:|---:|---:|---:|---|
| 0 | 1,987 | 3,676.86 | 1.03781 | 1.41608 | 1.17226 / 1.34614 / 1.57127 |
| 1 | 2,000 | 3,734.20 | 1.10553 | 1.41792 | 1.15568 / 1.28830 / 1.43582 |

A nominal 400/1024=.390625 mm texel spans median major lengths .553/.554 mm here, about 1.79 face-on portrait pixels or 6.45 pixels at the eye-crop scale if applied to this patch. A physically intended .30 mm σ across the stretched direction is inadequately sampled by a single baked level. This concerns **chart-based** marks. Tier's 3D rest domes already avoid that particular UV distortion. Nobody also uses a nominal 400-unit chart for some atoms. Its metric-aware graph and filtering should be judged separately.

Use `ds²=duᵀGdu` for physical stroke distance, `∇surface h=J G⁻¹ ∇uv h` for the minimum-norm world tangent gradient, with u in the same chart units as J. For an orthonormal physical tangent pair Q let `A=QᵀJ`. Push a chart-space pixel covariance C into mm as `ACAᵀ` and pull a desired physical kernel K back as `A⁻¹KA⁻ᵀ`. At seams share the same physical stroke through triangle adjacency. Distinguish rest coordinates for attachment from deformed gradients for lighting. Singular charts require a flagged remesh or a triangle-local frame. Identity metric as a silent fallback reintroduces this bug.

**Tier 2 is a hybrid synthesizer.** `T/tier2_tables/distill_portrait_table.py:22–42,102–159,251–308,356–410,435–446,533–609,666–679` uses three JPEGs, seven regions with absolute pixel ellipses, a log-RGB least-squares fit with prior residual scales (.16,.21,.085) and an exposure penalty v₃/.48, 14-landmark RBF warp with smoothing 8, authored folds and prior masks. Subject 1 mixes two sets of measurements 80/20. `nobody()` actually reads the 58-year codebook and height/color populations. Seeds 28122026 and 28122027, maxima-weighted sampling without replacement and a DoG Hessian tangent at detected peaks produce the fine population.

| Manifest field | Subject 0 | Subject 1 |
|---|---:|---:|
| `photo_valleys / micro` | 113 / 7,735 = 1.46% | 86 / 7,576 = 1.14% |
| `photo_pigment_peaks / 8192` | 314 / 8,192 = 3.83% | 234 / 8,192 = 2.86% |

See `T/tier2_tables/tier2_manifest.json:835–853,1219–1237`. These are **hits on a peak mask**, neither the fraction influenced by a photo nor proof that all other positions are wrong. They expose the difference between sampling a plausible conditional population and solving each location against repeatable residuals. A generic fold crossing the wrong cheek plane makes a rendered old face look like a young face with drawn lines.

`T/tier2_tables/test_tier2_unpack.wgsl:15–90` has real work worth keeping, including spline derivatives, 64² bins, .42 strength and product-rule terms. `T/tier2_tables/tier2_ogrenci.wgsl:156–168` packs integer fields into half values with three oil bits and just two roughness bits (.34+.08q). `P:171–187` decodes before filtering. Do not mip those packed integers. Form means and second moments from decoded data and budget more precision for roughness where moving highlights expose quantization.

### 2.5 Eyes, hair and the alternatives already in Loft

**Tier's caustic is real.** `T/tier3_optics/bake_cornea_caustic_lut.py:14–22,115–146` uses a 64²×16 polar RGB bake with indices 1.372/1.376/1.384 and normalization. `T/tier3_optics/tier3_caustic_eye.wgsl:7–13,33–81,180–239` traces the conic at 1.376, shades fibrous stroma and correctly avoids a second irradiance cosine. But `P:202–225` plugs in literal globe centers, subject shifts and scale 12.6/16.223 with an upper-lid y ramp. The RGB flux table lacks the corneal-entry coordinates sufficient for Nobody's lid test. The reflected .156×.206 key box and .045×.155 rim use `key = key_col·saturate(key_vis)` for **both** the 14× and 2.4× features. The .14 tear term is a Gaussian of `(p.y+4.02−.030 p.x²+.036 noise)/.105` and shares that key. If visibility is zero, increasing all three coefficients leaves those contributions zero. Preserve the useful caustic, decouple the sources and attach the film to the measured lid.

**Tier's K is an estimate.** `T/tier3_hair_and_scene/build_tier3_hair.py:11–20,216–237,322–337` defines 24,576 five-control-point strands per subject, scalp, brow, lash and beard, a 256² root map and fixed lid indices. No separate geometric vellus population. In `P:311–323,338–351,385–420` root motion is applied to a groom with largely fixed offsets. `T/tier3_hair_and_scene/tier3_hair_k3.wgsl:111–146` uses a ±.69 smoothstep strip, front weight `2^(15d/(d+12)−7)`, `τ=Σ−log(1−α)`, `Neff=(Σα)²/Σα²`, `T₃=exp(−τ min(1,3/Neff))` and a rescaled weighted color for the tail. No slot records an ID. The total background transmittance is sensible.

A tiny counterexample decides where exact ordering pays. Two nearly coincident strands have α=.8, one red, one blue, black background. True red-first output is (.8,0,.16), blue-first (.16,0,.8). As their weight difference tends to zero the approximation approaches (.48,0,.48) both ways. Ordering matters most for a dark lash on an eye, a silver flyaway over dark hair and a beard silhouette. Reserve expensive storage there.

**OpenPBR is the stronger energy contract.** `O:11–15,40–54,431–447,450–462,468–516,559–574,581–596` supplies directional f in sr⁻¹, perceptual roughness squared once, DFG-based energy compensation and attenuation, a separate coat frame with projected-measure correction `max(0,lcoat.z)/|lbase.z|`, and an explicit local vs integrated subsurface split. Its sheen LTC is a directional fabric model. It does not integrate an arbitrary GGX rectangle. Its fold `r′=(r⁴+tr Σ/2)^(1/4)` and uniform-flow derivative estimate `Σtrace=(|∂xN|²+|∂yN|²)/12` already exist. `L/stdlib/materials/continuum.wgsl:101–106,141–194` supplies moment machinery and PSD handling. A derivative of an already filtered flat normal cannot recover discarded variation. Use raw moments upstream.

**Vertical 9 is a better starting integrator than the Tier shader.**

* `V/portrait.wgsl:1–7,145–202` imports OpenPBR, decodes four RGBA8 words per 2048² texel (64 MiB per slot), attenuates a slope to `δ=s(.44+.56 smoothstep(.08,.58,N·V))` and folds `max(0,|s|²−|δ|²)`. This conserves a proxy for artificial grazing fade. It is not measured subpixel covariance. The same tilted frame also affects body lighting.
* `V/portrait.wgsl:307–328,330–360` folds .029 and .023 into base/coat for finite source width in the fast **point** path. It subtracts `op_subsurface_integral` from the marginalized result before keeping the sharp plate. The nine-tap screen spread uses `exp(−dist·(.86,1.91,3.74)/redRadius)` and .27734375 mm per pixel. Keep that separation and replace the approximate kernel and light-width hack.
* `V/transport.wgsl:83–124,127–154,171–196,220–241` walks the surface across triangle edges. Probability .72 times subsurface weight chooses spatial transport. The complementary event evaluates `openpbr_eval_local` and divides by its selection probability. Distant tangent-plane rectangles have half-sizes (.32,.41), (.165,.46), probabilities .70/.30 and solid-angle density `pselect/(4ab cos³θ)` with power-heuristic MIS. This is a useful reference path once finite poses, energy and visibility are matched. It is a different light field today. `V/REPORT.md:5–12,20–29` documents 64-sample CPU films, not an interactive Metal timing proof.
* `V/portrait.wgsl:204–251,254–280` already includes a 7.85 mm, 1.376 cornea with an art-directed 2.7 window and 4.12 mm warm arc, wet oral coat weights .72/.92, roughness .122, IOR 1.336 and tooth transmission .245 times thinness. Reuse the wet closures under Tier's better iris. `V/groom.wgsl:91–111,136–164` still resolves additive moments despite its larger segment workload.

**The campaign is an engineering control.** `C/round_4/R4_N06_male_hero_v4/r4_n06_male_hero_v4.loft:26–60` reuses Vertical geometry and 17,700×8 coil work with a 96×88×64 hair volume. Its sibling `C/round_4/R4_N06_male_hero_v4/r4_n06_male_hero_v4.wgsl:473–480,639–653,809–892,953–970,1267–1299,1532–1556` combines two vertex density samples, curvature wrap, derivative widening around fwidth²/24, refraction and weighted transparency. Useful cheap density shadowing survives a head turn better than a painted hairline. The derivative term still sees only resolved variation. `C/round_4/metal_live/round4_metal_summary.json:207–235` reports 5.991% change over .5° versus a 4.696% 2× floor in the contended NEON case. These are experiment-specific motion numbers. `C/round_4/shared/proportions_v4/male_face_polish_v4.wgsl:5–32` is identity-specific jaw/nose work, while `C/round_4/stdlib_hacky_pack/groom/clump_and_coil_shade.wgsl:1–30` is the more portable shading starting point.


## 3. KEEP / ADAPT / REJECT

**Test for promotion to `stdlib/`.** Reparameterize the same head with a different atlas, change its scale with units preserved, rotate the lights independently, deform it and substitute a different topology. A general algorithm should produce equivalent physical predictions under the coordinate changes, and expose its material or anatomical assumptions under substitution. This is the useful meaning of “100% generalizable.” Neither a human spectral basis nor the optimum lobe weights are universal truths about a green or translucent creature.

| Decision | Item and source | Loft boundary and failure to prevent |
|---|---|---|
| **KEEP** | Projected solid angle, clipped spherical polygons, cosine transform and tabulated Schlick integrals (`S/cizici/temel.wgsl:13–35`, `S/cizici/ltc.ts:6–57`) | Generic light sampling and integration in WGSL. Inputs are emitter geometry, radiance, view and closure. No portrait coordinates. |
| **KEEP** | CC stencils, multilevel residuals, tangent frames and explicit protected contacts (`S/kafes/hedef.ts:22–73`, `T/tier1_geom/build_tier1_geom.py:661–716`) | Asset builder and deformation library. Attach by triangle and material coordinates. Store the character's residuals separately. |
| **KEEP** | Metric distances, covariance pushforward, Gaussian filtering and total variance (`S/doku/deri.wgsl:165–170,196–197,274`, `O:40–54`) | Works on skin, plated armor, horns, scales and cloth. The mapping to a chosen NDF is approximate. |
| **KEEP** | Even/odd strokes, regular grids, rate-aware packing, valid-mass convolution (`S/doku/harita.wgsl:170–185`, `Y:10–18`) | Representation and decoder. A UV-authored feature belongs to a named asset. The generic evaluator may never know whose temple it is. |
| **KEEP** | Normalized radial sampling, split local/spatial evaluation (`O:450–462,581–596`), ordered alpha and strip integral (`S/kil/kapsama.ts:1–14`) | Preserve units, support and normalized mass. Apply the same sampling/PDF convention in the reference path. |
| **ADAPT** | Blood/melanin spectroscopy, vascular response and d(B) (`S/cizici/renk.ts:19–33`, `S/cizici/ten.wgsl:14`) | A human tissue preset. Supply an absorption/scattering spectrum or RGB transport coefficients for other tissues. Do not force olive, blue or stylized pigment into estimated blood. |
| **ADAPT** | Gabriel grooves, soft cells, `PEGIM`, .35 slope weighting, film, seven weights (`S/doku/uret.wgsl:13–74`, `S/hucre/kubbe.wgsl:94–119`, `Y:5–10,21–28`) | Parameterize physical size, direction, measured slope power and appearance. Refit weights outside the tabulated d interval. An elder can have smooth forehead skin and rough cheeks. |
| **ADAPT** | Tet/tissue coupling, age interpolation, flow targets (`S/fizik/coz.wgsl:68–105`, `S/yas/yas.ts:8–19`) | Shared solver or reduced deformation basis. Per-rig muscle attachments, material stiffness and artist controls. Learn growth and expression separately. |
| **ADAPT** | Conic optics, entry-point table and wet strips (`S/goz/kostik.ts:6–27`, `S/goz/kapak.wgsl:78–93`), mouth aperture (`S/agiz/hazir.wgsl:12–28`) | Supply dimensions, index, pupil family and contact curves per rig. A slit pupil or non-axisymmetric cornea may require a different table or ray trace. A tusk can interrupt a lip seal. |
| **ADAPT** | Fiber paths, root extinction, K=3 plus residual, analytic and explicit fuzz (`S/kil/kil.wgsl:37–68,228–257,345–361`) | Material-dependent absorption, radius, clump and density. Allocate by visible complexity. A hairless head has zero fiber optical depth. |
| **ADAPT** | Studio, adaptive cadence, display curve and grain (`S/cizici/studyo.ts:26–41`, `S/cizici/kamera.wgsl:3–31`) | Named shot settings outside the material. Maintain a neutral calibration view. Exposure changes must leave the underlying measured tissue unchanged. |
| **REJECT** | `saten90`, `Y:49–61,176`. Age 90, `p=400uv`, x=263±38, y=262…383. Synthetic light `SATL=(.708,.438,−.553)`, `SATA=.5`, `SATG=8.7` with view-dependent cap. | A studio reflection painted into one temple. Solve missing solid angle, shape or sheen under held-out lighting. A deliberate cheat goes in that shot. |
| **REJECT** | `SAKC`, `Y:54–59`. Nineteen traced cubics about (263,332), −38°, dark core about ±.27 mm, contrasting lips .55/.40. | Store actual fitted paths as sparse relief/color in the character archive. No named temporal-region polynomial in the renderer. |
| **REJECT** | `alinYer` and `alinIsik`, `Y:85–94,178–179`. Ages 24/58, x=222…292, y=264…368 and a rotated rim. Age 8 has a separate yaw-gated ellipse centered (238,332) with radii (36,40). | Hard-coded view-dependent luminance. It will move incorrectly under a swapped light or reversed UV chart. |
| **REJECT** | Naris center (±.02408 from .5,.55117) with 16 polar radii, under-nose age fill, 24-year neck ellipse near (331,125) and 8-year eye depression at (187.3,286.5), `Y:37–47,134`, `S/doku/deri.wgsl:257`. | Derive aperture distance, thickness, occlusion and bounce from surfaces. These are mostly **chart** coordinates. They are distinct from fixed reference-image pixels. |
| **REJECT** | Our own JPEG windows (`T/tier2_tables/distill_portrait_table.py:32–42`), hard-coded centers (`P:202–210`), lid vertex lists (`T/tier3_hair_and_scene/build_tier3_hair.py:15–20`) and celebrity proportions (`C/round_4/shared/proportions_v4/male_face_polish_v4.wgsl:5–32`) as library defaults. | Calibrated training annotations and template bindings can live with assets. General code should receive correspondences, attachments, lengths and uncertainties. |

A child, elf, orc or stylized hero uses the same integrals and data flow. A child needs measured proportions and different follicle populations, an elf may have thin pointed ears with a different thickness distribution, an orc may need a new pigment basis and tooth contacts, and a stylized hero may intentionally suppress subpixel texture. The clean control is physical scale, optical coefficients and explicit art direction. An actor ID conditional in a generic BRDF is a failed separation.

## 4. Ten upgrades ordered by expected gain per cost

### 4.1 Priority order

These are planning judgments for one experienced engineer using the current experiments, including a focused verification step. G is a relative visual-impact estimate from 1 to 10, with 10 reserved for defects visible across almost every portrait under multiple lights. Days are midpoint estimates for a first integrated version. G/day orders the work. The numbers express priorities only. A score increase requires the blinded comparison below. Gate each item by an ablation. Work dependencies differ from return order.

| Rank | Upgrade | G | Days | G/day | First pass/fail observation |
|---:|---|---:|---:|---:|---|
| 1 | Replace global wrap plus ring blur with one explicit body-light path. Wire OpenPBR local vs transport and protect pigment, surface and fiber terms. | 8 | 2 | 4.00 | Constant field gain within 1%, no second terminator fill, no transported catchlight. |
| 2 | Bake decoded slope moments, restore filtered breakup, separate deep and fine normal gains. Move the spectral integral to a shared LUT. | 10 | 3 | 3.33 | Portrait receives nonzero unresolved variance. At 4× sampling change, integrated specular drifts <1.5% on the controlled patch. |
| 3 | One calibrated finite key, fill and rim for skin, eye, wet mouth and hair. Integrate GGX by LTC, sample the rim and approximate visibility by strata. | 10 | 4 | 2.50 | Rotate a tall key 90°. The anisotropic sweep in section 2.3B swaps axes and the catchlight follows. |
| 4 | Independent eye-source visibility, entry-aware caustic, moving lid strip and lash occlusion. | 7 | 3 | 2.33 | Occlude only the key. The fill survives and the wet line follows three blink states. |
| 5 | Fit GNM identity and CC sculpt in clay from multiview outlines, socket/cheek planes, jaw and neck before material fitting. | 9 | 4 | 2.25 | Better held-out silhouette and normal-plane error, no added contacts. Gains persist on bare clay. |
| 6 | Calibrate exposure, black, shoulder and grain on matched saved views and add motion-aware reconstruction. | 4 | 2 | 2.00 | Color improvements persist with grain disabled. No ghost double lash at disocclusion. |
| 7 | Couple root extinction, clump density and optical-depth-conserving vellus geometry to strain. | 5 | 3 | 1.67 | No light scalp hole or white contour through the analytic/explicit transition. |
| 8 | Implement four broad UV bands with chart-aware filtering, visibility history, transmission and a low-rate bounce estimate. | 8 | 5 | 1.60 | Folded cheek receives red scatter around a turn, separated lips do not exchange light. |
| 9 | Replace statistical placement with a reproducible reference fitter, joint chromophore/relief solve, rate control and held-out tests. | 10 | 8 | 1.25 | Lower held-out relighting errors for unseen people at the same bytes. Shadows stay with lights. |
| 10 | True ordered K=3 on high-contrast hair tiles plus exact strip coverage and bounded residual. | 5 | 5 | 1.00 | The red/blue crossing test passes in both depth orders. Hair cost stays capped. |

Total 39 engineer-days at these midpoints, with real uncertainty especially in 8–10. Start collecting and partitioning data for 9 on day one. Rank 1 first runs with a normalized local approximation or the existing guarded spatial pass alone. Rank 8 replaces that spatial approximation. Fit 5 on clay, then re-estimate 9 under the calibrated lights of 3. Defer full volumetric face simulation until moving-contact errors justify its cost.


### 4.2 The build Loft actually needs

**Architecture.** Keep the compiler, runner and existing consumer signatures intact. A scene author supplies a rig, a compact identity record, pose, physical camera and finite lights. The scene's `.loft` schedule declares dependencies and transient targets. Generic material operations belong beside `O`, discrete tap schedules and quality policies belong in composable `stdlib/` passes, offline fitting and quantization belong outside the renderer. No per-actor branches in Rust or shared WGSL. Use metres at OpenPBR/light boundaries, millimetres for the sculpt and physical detail. Convert h and its coordinates together so slopes stay dimensionless.

| Frequency | Data dependency and operation | Invalidates |
|---|---|---|
| Shared once | GNM topology/neutral predictor, rig groups, subdivision stencils, spectral and LTC data, shared unit-eye transfer for one optical family | Rebuild on topology, basis or optical-law change |
| Per identity or look | Decode residuals and grids. Generate strand guides, roots, metric, stroke bins, filtered moments and local spectral response. | Shape edits invalidate metric and bindings. Pigment edits invalidate chroma and optical lengths. Lighting changes neither. |
| Per pose | Deform cage, apply limit-frame residual, solve lid/lip constraints, update contact rails, frame, area ratio, strain and velocity | Pose-dependent thickness, visibility, occupied hair tiles, temporal confidence |
| Per light / frame | Visibility, directional transmission and broad irradiance, UV diffusion, visible local lighting, ordered hair, temporal reconstruction and development | Reject history on changed lighting, visibility, topology, camera cut or invalid motion |

#### Proposed automated distillation, specified independently of the missing scripts

**1. Establish scale and identifiability.** For a fitted subject use registered neutral frontal and ±30°/±60° views, profile if available, a scale anchor, multiple independent key directions and at least one held-out expression. Reserve a complete light and view before optimizing. Prefer linear response, known exposure and separated polarized captures when available. Tag generated references separately. Check landmark and silhouette consistency across views of generated people before treating them as one identity. If only a single JPEG exists, export a prior-driven fit with per-region confidence and a provenance flag. Never infer measured 3D relief or oxygenation from that one image.

**2. Estimate the shape from constraints it can explain.** Let `X₀=Xtemplate+Bidentity b+Bpose e+δ₀` and `X₁=S(X₀)+Q δ₁`, where S includes the correct one-step or limit convention per component and Q is the moving NTB frame. Minimize

```text
Egeom = Σ confidence · ρ(πv(Xi)−landmarkvi)
      + λs Σ ρ(signed silhouette distance)
      + λn Σ (1−nclay·ntarget) + λb ‖b/σb‖² + λL ‖Lmesh δ‖²
      + λc Σ max(0,required_gap−signed_gap)² .
```

Use only valid normals and visible contours. Fit camera and coarse silhouette first. Lock orbital center, brow shelf, zygoma, mandibular angle, nose base and neck anchors before optimizing CC residuals. Use high-frequency NTB coordinates only after projecting out the coarse basis. Protect eyelid contact, lip seal and teeth. Recheck triangle area, orientation and swept contacts **after decoding**. Do not compensate a too-full cheek by darkening pigment.

**3. Estimate performance, then transfer the moving detail.** Estimate bidirectional optical flow f from calibrated rest to expression. Reject occlusions, specular highlights and pixels with `‖f(x)+bwd(x+f(x))‖>1 px` at 1024², scaling the threshold with resolution. For a rig displacement mode matrix B at X solve a robust damped system over views,

```text
Jv = Dπv(X) B                     Δe = (Σ Jvᵀ Wv Jv + λI)⁻¹ Σ Jvᵀ Wv fv
```

Reproject, update visible triangles and relinearize. Use Huber weights, pose bounds and contact constraints. With z forward, perspective derivatives are `[fx/z,0,−fx x/z²]` and `[0,fy/z,−fy y/z²]` before camera rotation. Return expression residuals to neutral by barycentric attachment. A crease whose strength tracks compression can use `A=A₀+k max(0,−tᵀEt)` with t across the crease. Store a rest stroke and coefficient, not a painted smile layer. Keep only modes supported by independent observations. Poor conditioning means report uncertainty and retain a prior.

**4. Separate illumination, chromophores and film.** Estimate nonnegative lighting intensities against a clay render with measured emitter poses. Use glint geometry and known grey or exposure to fix the radiance/albedo ambiguity. Fit `x=(log M,log B,logit O₂,log α,oil)` on coarse spline grids by alternating light and material solves against the **same** forward renderer. With scene-linear target I, confidence m and calibrated predicted response R,

```text
E = Σv,l,p m ρ[(log(ε+Rvlp)−log(ε+Ivlp))/σnoise]
  + λx ‖Lsurface x‖² + λprior ‖x−xprior‖² + λrate bytes
Δx = −(JᵀWJ + λx LᵀL + λprior I + μI)⁻¹
       [JᵀW residual + λx LᵀLx + λprior (x−xprior)]
```

The step holds the coding pattern fixed. Use the analytic spectral map or a differentiable LUT, bounded per-channel response, and finite-difference checks of J. Exclude clipped highlights for pigment and use their unsaturated shoulders for width. If the weighted Jacobian has a near-null oxygenation direction, freeze O₂ to a documented preset. Favor low-frequency shape when the same signed irradiance change follows the light across views. Reject moving shadow boundaries as pigment. Retain confidence maps in build evidence.

**5. Recover strokes by residual reduction per byte.** Rectify into a metric chart and form multiscale DoG candidates. Use the strongest Hessian direction across a valley, the orthogonal direction along it, nonmaximum suppression and orientation-aware linking. For each candidate try the width/length dictionary of section 1.2 and project the *renderer response* of the even height, odd height and two log-color bases into all training observations. With dictionary columns D and current signed residual r=I−R,

```text
a = (DᵀWD+λI)⁻¹DᵀWr
score = [‖r‖²W − ‖r−D quantize(a)‖²W] / additional_encoded_bytes
```

Include center, phase, amplitude, tile and index costs. Accept the largest stable positive score, jointly refit overlapping strokes and update the affected residuals. Require cross-light agreement, prune candidates that fail a validation partition and stop at the byte ceiling. Height affects the sign of a raking-light residual as the key reverses. Pigment tends to keep its sign. This is the main reason to fit more than one light. Fit the remaining random field only to unexplained power, `Pfill=max(0,Ptarget−Pdecoded−Pnoise)` per spatial band and orientation, with a stable seed and explicit “unobserved” mask under hair. If components are correlated, measure the residual directly to include cross terms. Validate on the untouched test partition once. This is a proposed reproducible alternative to the opaque extraction step.

### 4.3 How the upgraded material should work

**One latent slope distribution.** For validity weights w and physical tangent slopes s, filter `m₀=Σw`, `μ=Σws/m₀`, `M=Σwssᵀ/m₀`, `Σ=PSD(M−μμᵀ)`. Merge child texels by filtering raw moments and valid mass in a common frame. This preserves both within-child and between-child variance. Never average already centered covariances alone. For mutually independent unresolved procedural bands with covariance Cⱼ and resolved amplitude kⱼ,

```text
sres = μ + Σ kⱼ sⱼ                         Σmiss = Σ + Σ (1−kⱼ²) Cⱼ
nℓ = normalize(Ndeep − Q gℓ sres)           rℓ′ = [rℓ⁴ + .5 gℓ² tr(Σmiss)]^(1/4)
```

Q here is a 3×2 orthonormal tangent pair. Choose a consistent slope sign. Split deep from fine power, initialize sharp fine gain around 1.6 with the .08→.24 limiter, broad gain below it, diffuse from the profile-weighted filtered frames. Apply the gain squared only to the matching band. If the gain itself varies across the footprint, accumulate moments **after** the nonlinear transfer. For anisotropy use eigenaxes with `αᵢ′²=αᵢ²+λᵢ` in the aligned case or diagonalize the sum of the width tensor and covariance. This is a finite-bandwidth approximation. An ideal untruncated GGX slope law has no finite second moment. Fit against integrated highlights instead of claiming exact statistical closure. Never count a band in both mip covariance and analytic loss, or light angular size in both the width and the LTC.

**One owner for each watt.** Use the existing `openpbr_prepare`, `openpbr_eval_local`, `op_subsurface_integral`, `openpbr_bssrdf` semantics. An area evaluation returns radiance after integrating `f |N·L| dω`. The caller must not multiply by a second cosine. Use a convex mixture of two dielectric responses for skin sheen, weights p and 1−p, and reserve actual layered coat for a continuous wet film. Evaluate the corresponding directional reflectances ρ₁,ρ₂ from the same compensated DFG convention. For a simple dielectric over a body, the remaining fraction is `1−[pρ₁+(1−p)ρ₂]`. If the prepared OpenPBR state already contains that attenuation, reuse it once. An extra film uses its own pass factor. Two complete BRDFs plus a new unmanaged gloss term will fail a furnace. Preserve sampling/PDF agreement for the reference mixture. Keep base-facing and geometric horizon tests for tilted components.

For spatial transport extract the substrate coefficient once, allocate `w₀…w₆` from one d in **metres** at the interface and use the source/exit split of section 1.5. Filter `(√A E · valid, valid)` with material connectivity and replicated chart gutters. Map a physical Gaussian to chart coordinates using G. In high-shear patches rechart or follow a local tangent line across faces. Use smaller passes only where the physical σ is adequately sampled. Protect lid, sclera, lips, open mouth, teeth, hair and air. A connected cheek can scatter across a UV cut. Two opposing lips need distinct domains even when their depths are equal. Add directional through-light once, with a bounded path and energy split from incident light. Keep reflective wetness, fiber light and display bloom outside the body solve. Leave the previous local approximation as a named quality variant.

**Shared visibility.** Raster a small stratified subset of the finite sources, track per-light confidence and reproject with material motion. Use the area integral times a visibility estimate, correcting specular in penumbrae with the control variate from section 1.4. Reset on disocclusion or source motion. For an eye reflection ray R at P, intersect the real emitter plane with `t=((C−P)·nL)/(R·nL)`. Require t>0 and a front-facing emitter. Test normalized half-axis coordinates of `P+tR−C`, filter edges by ray differentials and occlude by that emitter's lid and lash geometry. Keep the direct iris entry lookup separate from outward reflection. Build the meniscus strip `B(t)=(1−t)²Plid+2t(1−t)Pcontrol+t²Pglobe` with normals from its two derivatives. Clamp width to the actual lid–globe gap and collapse the exposed strip at closure. Apply equivalent contact logic to the oral ring and use Vertical's wet materials.

**Hair.** On deformation rotate guide offsets by the root frame and recompute Js. Generate fibers from stable IDs. Derive analytic vs explicit fuzz from a single fraction q based on footprint, silhouette and projected density. Allocate `τgeom=qτ` and `τlayer=(1−q)τ` so `exp(−τgeom)exp(−τlayer)=exp(−τ)` in expectation. Calibrate explicit density/coverage against that transmittance. Keep root tint, incident extinction and camera coverage on their respective paths. Bin short segment IDs to active 8² tiles, sort with a unique depth/ID key per pixel, merge contiguous pieces, retain the nearest three and accumulate a residual color/mass. A tile-local gather with one writer per pixel can avoid cross-pixel interlock. Use deterministic fixed-point totals and a reproducible tie rule. Overflow tiles must use a declared weighted-tail mode with an overflow counter. Keep the current weighted approach for low-contrast dense interiors. Validate exact ordering only where that mode is enabled.


### 4.4 Compact means all character-specific bytes

**Current state.** `T/tier2_tables/tier2_manifest.json:684–688,750–754,1136,1520–1536` says six-bit alphabet, **one stored byte per symbol**. The archive is 220 + 147,456 + 131,072 = 278,748 B. With 149,253 B of Tier 1 that is 428,001 B = 417.97 KiB when rounding the sum. This excludes the coarse rig state, deformation, groom and other bindings. The four expanded Tier 2 tables total 4,456,448 B for the two subjects. `Schedule:22–37` reads these and other expanded tables, rather than `OgrenciCompact_s0.bin` or `OgrenciCompact_s1.bin`. The declared twelve tables total 33,868,480 B ≈32.30 MiB for the scene. The two baked images are additional. `on dirty(subject)` correctly saves steady-state work but does not by itself establish compact delivery.

**Proposed strict archive for one identity, one look, one fitted expression residual and shared rig controls.** A shared template must be genuinely actor-independent. Move all residuals from any currently pre-fitted “template” into this ledger. Regenerate derived tables entirely from this archive and shared code/data on load. All sizes below are maxima including the stated record types.

| Payload | Coding | Bytes |
|---|---|---:|
| Tier 0 | 17,821 × 3 signed bytes × two predictor residuals for neutral and smile | 106,926 |
| Tier 1 | 49,751 × 3 NTB bytes | 149,253 |
| Tier 2 | 220 B header + (147,456 + 131,072) × 6/8, four symbols per three bytes | 209,116 |
| Header and parameters | Version, shared-basis ID, section ranges, checksums, quantization scales, coarse coefficients | 2,048 |
| Groom guides | 1,024 × 24 B, e.g. u32 triangle, 2×u16 barycentrics, four 3×i8 local offsets, four style bytes | 24,576 |
| Optical and growth fields | Two 64² 8-bit fields for follicle density and material variation. Reuse Tier 2 channels for other fields. | 8,192 |
| Contact and exceptional anchors | Up to 256 × 16 B including lid and lip rail corrections, quantizer escapes and local controls | 4,096 |
| **Total** | **492.39 KiB** | **504,207** |
| **Headroom to 500 KiB** | **512,000 − 504,207** | **7,793** |

This is a byte-feasible specification. The unproven assumption is the visual and geometric error of the two i8 predictors and the guide reduction. Store block scales with explicit range checks. For per-axis symmetric maximum residual A, nearest signed 8-bit quantization gives component error ≤A/254 and vector bound `√Σ(Aᵢ/254)²` before subsequent transforms. For A=4 mm on each axis that bound is .0273 mm. Use the exception budget first near contacts. Decode, regenerate CC frames and measure the complete result against the original pose sweep. Fail packaging if the error or byte limit is missed, then trade lower-value atoms for correction records. Do not create a subject-specific “shared” texture. Include alignment, indices and any extra identity parameters in the file-size test. Require **strictly fewer than 512,000 B and zero runtime PNGs**.

The shared spectral LUT at RGBA16F costs 128 KiB, 16² RGBA16F LTC about 2 KiB, entry-aware eye table 512 KiB per shared optical family. An eye family unique to one character must be generated from its parameters or charged to that character. Expanded GPU caches, shadow maps and scratch allocations are separate from shipping bytes. Four independent baked ages, every expression and a full personalized tetrahedral solve are outside this single-look ledger. Additional looks require predictive deltas and their own audit.

### 4.5 M4 Metal at 1024²

**Existing evidence, recomputed from raw frame arrays.** `T/metal_live/prof_s0_t1.json:2–3,71–146,147–507` and `T/metal_live/prof_s1_t1.json:2–3,71–146,147–507` identify Apple M4 Metal, requested f32. The prior report identifies `tier_mode=1`, det-only and burst scheduling. I sorted the 60 GPU times per record and interpolated quantiles at (n−1)p. The four active columns are key, head, hair and finish after the dirty bake. Per-pass quantiles do not sum to a frame quantile.

| Subject | Record's contended flag | p50 ms | p95 ms | Max ms | >10 ms | Active pass medians, ms |
|---|---|---:|---:|---:|---:|---|
| 0 | false | 7.84648 | 75.79990 | 186.42692 | 13/60 | .430 / 3.610 / 2.615 / 1.165 |
| 1 | true | 8.06765 | 53.69904 | 334.58671 | 18/60 | .404 / 3.220 / 3.163 / 1.139 |

The first flag describes the load control for that burst. Exclusive access is a separate condition. The data establish slow frames. They cannot assign those frames to compilation, other clients, thermal behavior or the renderer. There is **no demonstrated 10 ms p95**. No throughput comparison to a clean exclusive run is justified.

**Proposed allocation, unmeasured.** Budget 8 ms typical and ≤10 ms p95 GPU frame time after warm-up for one visible 1024² portrait, native output, two main softboxes and a thin rim. Costs below are design ceilings for groups of passes, including their own writes and reads. They are deliberately tight.

| Group | Proposed bounded work | Allocation ms |
|---|---|---:|
| Pose and contact | One CC-derived posed mesh, velocity, lid, mouth, root frames and strain | .36 |
| Visibility | Two 512² key strata and two 384² fill/rim tiles total per update, rotate strata temporally. Small eye-local tests independent of history. | .82 |
| UV light input | Face-weighted 768² chart, thickness and visibility reconstruction, 256² low-rate indirect update with validity | .56 |
| Spatial diffusion | Four separable incremental bands, 768², 384², 384², 192². Cache validity and skip empty tiles. | 1.02 |
| Head | Depth rejection, precomputed pigment/DFG, decoded moments, three local responses, two-lobe area key/fill and sampled rim only where visible | 2.28 |
| Wet surfaces | Scissored eye, lid, meniscus and mouth with source-specific visibility | .36 |
| Groom | Guide expansion amortized, tile binning, analytic fuzz, K=3 on selected tiles, weighted interiors and resolve | 1.90 |
| Finish | History resolve, highlight-safe reconstruction, display and dither | .68 |
| **Allocated** | **7.98 ms typical design point** | **7.98** |
| **Tail margin** | **10.00 − 7.98, shared across all passes** | **2.02** |

**Why this is difficult.** This is a replacement schedule. Bolting new passes on top of the existing head and hair cannot meet it. The largest bets are eliminating the per-fragment spectral loop, lifting broad irradiance and coarse occlusion out of the head pass, removing the 24-tap screen gather, amortizing low-frequency work, reducing hair overdraw and confining ordered storage to visible tiles. A 768² whole 400-unit chart has nominal .521 mm pitch, already too coarse for the .5 mm band in stretched regions. Repack the active face by physical area, targeting ≤.35 mm pitch for the first band. That gives ≤72,253 mm² at full utilization, less with gutters. Move a band to a finer local treatment when this fails, preserving its assigned mass.

At seven taps in each axis, `14(768²+384²+384²+192²)=12,902,400` logical tap reads. RGBA16F implies 103.2 MB of logical reads before writes, padding and reuse. The 1.02 ms target therefore needs cache locality, paired linear samples where valid, or tiled compute. Logical reads are not measured DRAM traffic. Timing each pass is mandatory. Four depth32 tiles as budgeted occupy 3.125 MiB. At 25% tile occupancy six u32 per active pixel cost 6 MiB plus bins versus 24 MiB full screen. A 1024² RGBA16F target is 8 MiB and a full mip pyramid about 10.67 MiB. Budget transient lifetimes explicitly, alias scratch only after the last reader, retain a **measured** peak-residency report alongside the compact archive.

If over budget, first lower the cadence of indirect and the two widest bands on stable surfaces, then restrict the exact hair region by measured contrast and favor analytic fuzz for poorly resolved fibers. On scene changes reject stale history. If motion or a macro eye crop needs more than the allocation, expose an explicit higher-cost close-up mode and publish its own timing. Do not quietly change render resolution, disable a material channel or omit the slow frames from the claimed target.

### 4.6 The experiment that can overturn this ranking

1. **Lock the scene.** Keep the same two Tier rigs and add at least one unseen identity and one non-human rig. Freeze pose, projection, physical scale, exposure, color transform and seeds. Run neutral, smile and blink at 0°, ±30° and a grazing view, frontal and raking keys, swapped key/fill, backlit ear and a moving probe. Match the camera in the reference integrator. Keep attribution to scene changes separate from material changes.
2. **Test the math before the face.** Compare the section 2.3B quadrature with the integrated closure over α, N·V, rectangle aspect and orientation. Target <5% relative error where signal exceeds 1% of peak, plus <1% of peak absolute error in the tail. Route failing cases to quadrature. Test white furnace per layer, constant-field gain ±1%, impulse mass and physical second moment within 5% for the intended diffusion basis. Include a UV seam and two disconnected sheets. Compare to an oversampled surface reference for the fine-band approximation.
3. **Separate resolution from material.** Use the same framing at 1×, 2× and 4× linear resolution, downsample scene-linear results and separately test the three original crop scales. Track integrated specular <1.5% drift on a stationary patch, gradient spectra in cycles/mm, coverage of bright pixels, temporal residual after reprojection and an SSAA floor. Pass a rotated tall source over neutral clay, pigment-only, reflection-only and full skin. A wider roughness lobe should never conceal a missing light.
4. **Inspect the interactions.** Compare point/rectangle × moments off/on × body wrap/single diffusion in eight matched images per condition. Then add the fitted coarse form, sparse atoms, wet contacts, root extinction and ordered hair one at a time. Save native eye, cheek, temple, lip and hairline crops and yaw clips. Check that marks stay attached, glints move with lamps, no black lip seams open and exact hair tiles reverse color correctly.
5. **Blind the comparison.** Randomize A/B order and mask filenames. Use unseen subjects and lights, equal crop and display scale, and include real-photo controls separately from synthetic references. Ask which member looks more like a photograph and where the first failure occurs. Record abstentions, first-failure region and confidence. Use a paired analysis with bootstrap resampling by both observer and identity. Report preferences with 95% intervals, including losses, with an external test split untouched by tuning. A material earns its place if it wins across identities and motion, even with grain disabled.
6. **Measure the real deliverable.** In a future authorized exclusive M4 Metal timing session under the repository's build and GPU locks, record adapter, precision, overrides, cache state, pass times, control load and contention. Separate cold decode, first visible frame and dirty updates. After 120 warm-up frames collect three 600-frame traces per subject and camera condition, with both stable and moving segments. Keep all samples, disclose p50/p95/p99 and the fraction above 10 ms. Accept only clean runs with p50 ≤8 ms and p95 ≤10 ms for the declared portrait mode. Load from shared resources plus the single compact record in isolation and verify repeatable decoded buffers and swept contact tolerances.

**Bottom line.** The most expensive error would be porting the visual corrections before porting the coordinate system, light integral and measurement loop that make those corrections interpretable. Loft already has a usable rig, an accurate sculpt residual, a spectral model, a caustic bake and a material library that knows where spatial transport begins. The missing work is to make them agree on the same surface, the same visible light and the same energy budget. The first decisive image is a bare, relightable face whose forehead, eye and jaw remain convincing when the tall box rotates and the camera backs away.


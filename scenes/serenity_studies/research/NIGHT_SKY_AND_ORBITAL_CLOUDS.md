# Night sky and clouds from orbit: research and a design for two stdlib modules

Research for the Serenity film's closing star field and its planet-from-orbit middle, written to decide what
Loft's standard library should own. Owner's words: *"end sky still seems very low res and simple"*; *"we should
explore papers and references for night sky and planet clouds from space as these are common reusable and we
want to improve base Loft to have them."*

Page for the owner, with reference pictures: `~/git/loft/out/serenity-studies/research/index.html`.
Reference images and licences: `~/git/loft/out/serenity-studies/research/reference/SOURCES.md`.

Nothing here was rendered or compiled. Numbers marked *(fit)* or *(mine)* are my derivations from the cited
data; numbers marked *(unverified)* come from abstracts, citing papers or memory and should be checked before
they become a gate.

---

## 1. What is wrong with ours, in formulas

Read from `git show serenity-study-stars:scenes/serenity_studies/stars/sky.wgsl` (round 3, `milkyWay2`,
`leanStars`, `continuumDust`), `git show serenity-study-planet:scenes/serenity_studies/planet/planet-study.wgsl`
(round 2, `psCloud`, `psTexture`, `psCrispCloud`, `psCrispLayer`), `stdlib/lighting/celestial.wgsl`
(`nightPoints`, `nightVeil`, `stellarDust`) and the pictures in `out/serenity-studies/stars-round3/` and
`planet-round2/`.

### 1.1 The sky

1. **Stars and glow are two unrelated fields.** Resolved stars are six hand-sized lattices (60, 200, 560, 1000,
   1300, 1600 cells round the circle) with hand-set occupancies; the band's light is a separate
   `glow = mottle·(0.022·disc·(0.3+1.3·clouds) + …)` with `clouds = smoothstep(.3,.75,fbm3(6·ray))` and
   `mottle = 0.5 + lsNoise(30·ray)`. In the real sky the band *is* the stars: surface brightness is
   `I(Ω) = ∫ F dN(F, Ω)`. Where star counts rise the glow must rise, and the glow is exactly the light of the
   stars too faint or too crowded to resolve. Ours has no such link, so the band reads as a painted wash behind
   a uniform sprinkle.
2. **Counts per magnitude are not a sky's.** Every layer draws flux from one Pareto law with α = 1.25
   (`flux = faint·(1 − u·span)^(−1/α)`). That α is right for the naked-eye stars (§3.1 gives local
   α = 2.5·dlogN/dV = 1.26 at V = 6) but too steep for the faint ones (α ≈ 0.8 at V = 16). There is no
   magnitude where stars hand over to continuum, so **zooming does not reveal fainter stars**: at 15× the
   lattice simply spreads apart (round 3 zoom strip, `zoom/lanes-small.webp`: sparse dots over flat colour).
3. **Every star has the same image.** `variance = .72·pixel² + 2.2e-8` for all fluxes; brightness changes only
   the amplitude, which the film's develop curve then clips into equal-sized dots. A camera's star image is a
   PSF with wings (Moffat, §3.4); a bright star looks bigger because its wings cross the noise floor and bloom.
4. **Dust is a mask with a flat inside.** Round 2: `τ = reach·dusty·(3·rift + 2·lanes + 0.8·fibres)` with
   `rift = exp(−path²/0.018²)·smoothstep(.3,.6,lsNoise(9·ray))`. Round 3 displaces the *edges* fractally
   (dimension ≈ 1.4) but the interior is a constant `τ`. The zoom strip shows this plainly: at 6× and 15× each
   lane is a polygon of uniform darkness. Real interstellar dust has structure *inside* clouds at every scale:
   a power-law spectrum `P(k) ∝ k^−2.7` from 30″ to 8° (Miville-Deschênes et al. 2010) and a lognormal
   column-density PDF (Kainulainen et al. 2009). Edges are where a continuous field gets thin, not a threshold.
5. **Dust dims every background star equally.** `sky += (glow + far)·through`. Dust lies in a layer thinner than
   the stars (scale height ≈ 130 pc against ≈ 300 pc), so a lane contains the stars in front of it at full
   brightness and dims only those behind. Ours turns lanes into holes; real lanes keep a third or more of their
   stars and some glow (§3.6, sandwich model).
6. **Dust does not scatter.** Diffuse galactic light, starlight scattered by the same dust, is 20 to 30 % of the
   Milky Way's integrated light (Leinert et al. 1998, as cited by Masana et al. 2021). Lanes in photographs are
   brown-grey and lit at their fringes. Ours fakes `rims` as a separate additive term.
7. **Value noise on a cube lattice.** `lsNoise` is trilinear value noise; unrotated octaves keep 90° preferences
   that thresholds and ridges turn into stair steps (round 2's own comment: *"thresholded value noise prints its
   cube lattice as stair-steps"*).

### 1.2 The clouds

1. **One isotropic noise thresholded.** `psCloud = smoothstep(.34,.76, .33·a + .31·b + .18·c + .14·d)` with
   `a, b, c, d` value noise at `n·(23,54,23)`, `2.7×`, `6.1×` and `417×`. Round 2's `psCrispCloud` thresholds a
   rank-normalised 7-octave gradient fbm (gain .72) against `c²`. Both are isotropic blots: no flow, so no
   fronts, no spirals, no streets, no shear. The `daylit` and `all` variants show blocky value-noise patches at
   10.25 s (owner-visible in `planet-round2/sheet-1600.webp`).
2. **The wrong size statistics.** An fbm thresholded at one level makes clouds with one characteristic size
   (≈ the base wavelength). Real cloud sizes follow one power law `n(l) ∝ l^−1.66 ± 0.04` from 0.1 to 1500 km
   (Wood & Field 2011): 50 % of cover is in clouds larger than 200 km *and* 15 % in clouds under 10 km.
   Perimeters are fractal with `D ≈ 1.35` (Lovejoy 1982).
3. **Coverage is opacity.** `mix(ground, PS_BRIGHT·lit, opacity)`: a cloud is either there or not. There is no
   optical depth, so thin cloud and thick cloud have the same albedo, nothing is translucent, thin edges cannot
   glow in forward scattering, and city light cannot pass through thin cloud more than thick.
4. **Lighting by a gradient trick.** `lit = clamp(1 + 1.6·(a − a₁), .55, 1.6)·(.62 + .76·texture)` compares
   opacity one pixel toward the sun. It reads as embossing. Shadow is one tap at a 0.002-radius sunward offset.
   There is no terminator colour (cloud tops stay lit ≈ 3° past the ground terminator, reddened) and no limb
   brightening.
5. **What is already right and should be kept:** the footprint fade (`psFade`, window 0.2–0.42 cycles/px),
   folding faded octave variance into the threshold width (`psTexture`'s `sigma`), the mean-preserving rank
   threshold, the parallax shell (`psShell`), the sunward shadow tap, gradient noise with rotated octaves.

---

## 2. Sources that mattered

The five that changed the design are starred. I opened and read the text of each unless marked.

| # | Source | What it gave |
|---|---|---|
| ★1 | E. Bruneton, 2020, *Real-time High-Quality Rendering of Non-Rotating Black Holes*, arXiv:2010.08735, <https://arxiv.org/abs/2010.08735>, code <https://github.com/ebruneton/black_hole_shader> (BSD-3) | Split of the sky into **punctual** stars and **area** sources (two cube maps from Gaia DR2 + Tycho-2, 3.6 M point sources); punctual stars stored one per texel, mip-mapped by **summing** colour and luminosity-weighting position; each star treated as a 1×1-pixel square and weighted by its overlap `f(w)f(h)`, `f(x)=max(1−|x|,0)`; bloom by small kernels on mips approximating Spencer et al. |
| ★2 | O. James, E. von Tunzelmann, P. Franklin, K. Thorne, 2015, *Gravitational lensing by spinning black holes in astrophysics, and in the movie Interstellar*, CQG 32 065001, <https://arxiv.org/abs/1502.03808> | Film practice for flicker-free stars: per-pixel ray **beams** (initial radius 2 px) collect point stars through a truncated Gaussian designed so a star centred on a pixel and one between four pixels differ by **≤ 2 %**; extended sources filtered by the beam ellipse (EWA, mip level from the major axis). |
| ★3 | M.-A. Miville-Deschênes et al., 2010, *Herschel-SPIRE observations of the Polaris flare*, A&A 518 L104, <https://arxiv.org/abs/1005.2746> (abstract and citing papers read; PDF not opened) | Interstellar dust emission spectrum **`P(k) ∝ k^−2.7 ± 0.1` from 30″ to 8°** (0.01–8 pc): no characteristic scale, so dust needs structure inside clouds at every zoom. |
| ★4 | R. Wood, P. Field, 2011, *The Distribution of Cloud Horizontal Sizes*, J. Climate 24, 4800, <https://atmos.washington.edu/~robwood/papers/my_papers/Wood_Field_JCLI_2011.pdf> | **`n(l) ∝ l^−1.66 ± 0.04` from 0.1 to 1500 km**, scale break above ~1500 km; clouds ≥ 200 km hold 50 % of cover and 60 % of reflectance; 15 % of cover is clouds < 10 km; a **bounded cascade** reproduces the distribution. |
| ★5 | A. Schneider, N. Vos, 2015, *The Real-time Volumetric Cloudscapes of Horizon Zero Dawn*, SIGGRAPH Advances, <https://advances.realtimerendering.com/s2015/> (PDF text read) | Weather map (R coverage, G precipitation, B type) driving density; Perlin–Worley base (128³: Perlin dilated by Worley) eroded by Worley detail (32³) distorted by 2D curl noise; Beer + Henyey–Greenstein + "powder" darkening; 64–128 march steps, 6 light samples; ~20 ms naïve, made affordable by temporal reprojection. |
| 6 | H. W. Jensen, F. Durand, M. Stark, S. Premože, J. Dorsey, P. Shirley, 2001, *A Physically-Based Night Sky Model*, SIGGRAPH, <https://graphics.stanford.edu/~henrik/papers/nightsky/> | Yale Bright Star Catalogue (~9000 stars), `T_eff = 7000 K/(B−V + 0.56)`, Milky Way as a 14400×7200 photo with stars removed, integrated starlight `3·10⁻⁸ W m⁻²`, zodiacal light from a table in ecliptic coordinates, airglow layer (they model 80 km; text says concentration near 110 km), glare by Spencer's PSF. |
| 7 | HNSky star-count tables from Tycho-2+UCAC4 and Gaia eDR3, <https://www.hnsky.org/star_count.htm> | Whole-sky cumulative counts N(<V) for V = 0…17. §3.1 fits them. |
| 8 | J. N. Bahcall, R. M. Soneira, 1980, *The Universe at Faint Magnitudes I*, ApJS 44, 73, <https://adsabs.harvard.edu/pdf/1980ApJS...44...73B> (abstract only; scan not read) | Disc + spheroid star-count model; Appendix B gives approximate N(m, l, b) formulas to 15 %. I could not open it, so the latitude law in §3.1 is my own, to calibrate. |
| 9 | E. Masana, J. M. Carrasco, S. Bará, S. J. Ribas, 2021, *A multi-band map of the natural night sky brightness including Gaia and Hipparcos integrated starlight*, <https://arxiv.org/abs/2101.01500> | Integrated starlight from 1.69 billion Gaia stars per HEALPix pixel; stars fainter than G≈20 add > 3 % only near the plane; DGL from SFD 100 µm dust, capped at 0.35 × ISL; DGL ≈ 20–30 % of Milky Way light (citing Leinert 1998). |
| 10 | R. Drimmel, D. Spergel, 2001, *Three-dimensional structure of the Milky Way disk*, ApJ 556, 181, <https://arxiv.org/abs/astro-ph/0101259> (abstract) | Dust as warped exponential disc with flaring scale height plus four arms and a local arm; scale length 0.28 R⊙; a later fit quotes dust scale height ≈ 134 pc. |
| 11 | I. Trujillo et al., 2001, *The effects of seeing on Sérsic profiles II: the Moffat PSF*, MNRAS 328, 977, <https://arxiv.org/abs/astro-ph/0109067> (abstract) | Stellar PSF wings are Moffat, `I ∝ (1 + r²/α²)^−β`, β ≈ 4.765 for turbulence; Gaussian is the β→∞ limit. |
| 12 | G. Spencer, P. Shirley, K. Zimmerman, D. Greenberg, 1995, *Physically-Based Glare Effects for Digital Images*, SIGGRAPH (abstract and citing pages; PDF link failed) | Glare as a PSF (bloom, flare lines, lenticular halo); glare makes sources look brighter. |
| 13 | D. Arzoumanian et al., 2011, *Characterizing interstellar filaments with Herschel in IC5146*, A&A 529 L6, <https://arxiv.org/abs/1103.0201> (title verified only) | Filaments with a near-universal width ≈ 0.1 pc (from memory of the abstract, *unverified*). |
| 14 | J. Kainulainen, H. Beuther, T. Henning, R. Plume, 2009, *Probing the evolution of molecular cloud structure*, A&A 508 L35, <https://arxiv.org/abs/0911.5648> (title verified only) | Column-density PDFs lognormal in quiescent clouds, with a power-law tail where stars form (*unverified detail*). |
| 15 | B. Elmegreen, J. Scalo, 2004, *Interstellar Turbulence I*, ARA&A 42, 211, <https://arxiv.org/abs/astro-ph/0404451> (title verified) | Review: fractal cloud boundaries, D ≈ 1.3–1.4 in projection (*from memory*). |
| 16 | A. Mellinger, 2009, *A Color All-Sky Panorama Image of the Milky Way*, PASP 121, 1180, <https://arxiv.org/abs/0908.4360> | The photographic standard a procedural band is compared against. |
| 17 | S. Lovejoy, 1982, *Area-Perimeter Relation for Rain and Cloud Areas*, Science 216, 185 (abstract via citing pages) | Cloud and rain perimeters fractal, **D ≈ 1.35**, 1–1000 km; Gifford 1989 finds D rising to ~1.7 for areas > 2.5·10⁴ km². |
| 18 | R. F. Cahalan, 1994, *Bounded cascade clouds: albedo and effective thickness*, NPG 1, 156, <https://npg.copernicus.org/articles/1/156/1994/> (abstract) | Multiplicative cascade cloud fields fit to **`k^−5/3`** liquid-water-path spectra; fractal parameter f ≈ 0.5. |
| 19 | R. Wood, D. Hartmann, 2006, *Spatial variability of liquid water path in marine low cloud: the importance of mesoscale cellular convection*, J. Climate 19, 1748 (abstract) | Variance dominated by 10–50 km; **open cells** (cloud on rims, clear centres) vs **closed cells** (cloud in centres, clear rims); aspect ratios 3–40 against 2–4 for Rayleigh–Bénard. |
| 20 | B. W. Atkinson, J. W. Zhang, 1996, *Mesoscale shallow convection in the atmosphere*, Rev. Geophys. 34, 403 (abstract) | Cloud streets/rolls vs cellular convection; depth 1–2 km, scale a few to tens of km. |
| 21 | S. Hillaire, 2016, *Physically Based Sky, Atmosphere and Cloud Rendering in Frostbite*, SIGGRAPH PBS course notes, <https://media.contentapi.ea.com/content/dam/eacom/frostbite/files/s2016_pbs_frostbite_sky_clouds.pdf> | Cloud weather texture (density, type) plus a type texture (height profile, erosion); multiple scattering by **Wrenninge's octave sum** `σs' = σs·aⁿ, σe' = σe·bⁿ, p' = p(θ·cⁿ)`; energy-conserving integration. |
| 22 | S. Hillaire, 2020, *A Scalable and Production Ready Sky and Atmosphere Rendering Technique*, EGSR/CGF 39(4), <https://diglib.eg.org/handle/10.1111/cgf14050> (abstract and slides summary) | Ground-to-space atmosphere with a small multiple-scattering LUT and a per-pixel option for the planet seen from space and its terminator. |
| 23 | A. Webanck, Y. Cortial, E. Guérin, E. Galin, 2018, *Procedural Cloudscapes*, CGF 37(2) 431, <https://perso.liris.cnrs.fr/eric.galin/Articles/2018-cloudscapes.pdf> (CC BY 4.0, text read) | Layered procedural cloud types with cover primitives; warping functions for vortices and Coriolis-like swirl; states it cannot do cyclones and that planet-scale hierarchy is open. |
| 24 | L. Murphy, J. Jenny, M. O'Brien, C. Thompson, 2022, *Creating a Planet and Clouds Lightyears Away*, SIGGRAPH Talks, doi:10.1145/3532836.3536268 | Pixar's procedural planet terrain and volumetric planet-scale clouds seen from space for *Lightyear*. **Only the abstract was available** (the PDF URL now redirects); I rely on the summary. |
| 25 | R. Bridson, J. Hourihan, M. Nordenstam, 2007, *Curl-noise for procedural fluid flow*, SIGGRAPH, <https://www.cs.ubc.ca/~rbridson/docs/bridson-siggraph2007-curlnoise.pdf>; F. Neyret, 2003, *Advected Textures*, SCA; K. Perlin, F. Neyret, 2001, *Flow Noise*, SIGGRAPH sketch (both not opened; HAL pages behind a bot check) | Divergence-free flow from a potential; texture advection with periodic regeneration; already in `stdlib/noise/curl_flow`. |
| 26 | A. Bouthors, F. Neyret, N. Max, E. Bruneton, C. Crassin, 2008, *Interactive multiple anisotropic scattering in clouds*, I3D (not opened) | Slab-based precomputed transport for cloud surfaces; justifies a small baked slab LUT. |
| 27 | J. Tonry, D. Schneider, 1988, *A new technique for measuring extragalactic distances*, AJ 96, 807 (from memory, not opened) | **Surface brightness fluctuations**: the pixel-to-pixel variance of an unresolved stellar population is `Σ F²`, set by the brightest unresolved stars. Used here for the grain of the band. |
| 28 | M. Disney, J. Davies, S. Phillipps, 1989, *Are galaxy discs optically thick?*, MNRAS 239, 939 (from memory, not opened) | The **sandwich** dust geometry: a dust layer of relative thickness ζ inside a stellar slab. |
| 29 | J. Cardelli, G. Clayton, J. Mathis, 1989, *The relationship between infrared, optical, and ultraviolet extinction*, ApJ 345, 245 (from memory) | Reddening law, R_V = 3.1. |
| 30 | A. Robin et al., 2003, *A synthetic view on structure and evolution of the Milky Way* (Besançon model), A&A 409, 523, <https://arxiv.org/abs/astro-ph/0401052> | Alternative star-count model; used by Masana for stars below Gaia's limit. |

Searched and not used: SpaceEngine and Elite Dangerous write-ups (no primary write-up found on planet clouds);
Michelic et al. 2020 (CESCG) on ground-to-space planets; the Gaia Sky procedural docs (billboard particles,
not useful at pixel scale).

---

## 3. Survey, by technique

Cost is per pixel on this Mac's GPU in the units the studies already use: a "tap" is one 3D gradient-noise
evaluation (8 corner hashes); round 3's sky pass was ~1.5–1.8 ms at 1200×520 on a shared GPU for ~40 value-noise
lookups and 16 star cells, against 0.41 ms for the original.

### 3.1 Star counts per magnitude and latitude

**What the data say.** Whole-sky counts brighter than V (Gaia eDR3 + Tycho-2, HNSky):

| V | 0 | 2 | 4 | 6 | 8 | 10 | 12 | 14 | 16 | 17 |
|---|---|---|---|---|---|---|---|---|---|---|
| N(<V) | 1 | 52 | 550 | 5 173 | 47 405 | 373 520 | 2.43 M | 13.2 M | 59.9 M | 120 M |

*(fit)* For 4 ≤ V ≤ 17 the whole sky follows, within 0.1 dex,

```
log10 N(<V) = 0.34 + 0.62 V − 0.0097 V²          s(V) = d log10 N / dV = 0.62 − 0.0194 V
```

so counts rise ×3.1 per magnitude at V = 6 and ×2.1 at V = 16. A local Pareto law in flux has
**α(V) = 2.5·s(V)**: 1.26 at V = 6 (our 1.25 is right there), 0.97 at V = 12, 0.78 at V = 16. Because
`s < 0.4` beyond V ≈ 11.3, the light per magnitude, `∝ 10^((s−0.4)V)`, peaks near V ≈ 11 and falls fainter: the
integrated starlight converges and is dominated by stars a few magnitudes below naked-eye.

**Latitude.** Star density rises toward the galactic plane and the contrast grows with depth, because faint
stars are distant and the disc is thin (Bahcall & Soneira 1980). *(mine, to calibrate against a Gaia HEALPix count
map)*: `n(V, b) = N'(V)/(4π) · g(b, V)` with

```
g(b, V) = (1 + A(V)·exp(−|sin b| / w(V))) / ⟨same over the sphere⟩
A(V) ≈ 0.5 + 0.08·(V − 4)²  (≈ 0.5 at V=4, 4 at V=10.6, 10 at V=14.9)       w(V) ≈ 0.30 − 0.010 V
```

The calibration target is the ratio of counts at |b| < 5° to |b| > 60° per magnitude bin, read off the Gaia
eDR3 map (reference `night-03`). Extinction at |b| < 3° cuts the faint counts again; in the design that comes
from the dust field, not from g.

**Catalogue vs statistics.** Jensen 2001 uses 9 000 catalogue stars (73 kB at 8 bytes per star); Bruneton 2020
uses 3.6 M Gaia/Tycho stars baked into 6×2048² cube maps (a 550 GB download). For a fictional sky and for a game
with no downloads, a statistical sky is right: it has the correct counts, colours and clustering with no
constellations. A catalogue layer for V < 6.5 (~9 100 stars, ~73 kB) is a later, optional table, not part of
the first module.

| Technique | Buys | Cost/px | Procedural fit |
|---|---|---|---|
| Hand-sized star lattices (ours) | Cheap | 1–4 hashes per layer | Wrong counts, no zoom gain |
| **Magnitude layers sized from N(<V), g(b,V)** | Correct counts at every zoom, continuum hand-off | 1–4 hashes per *resolved* layer | Yes |
| Catalogue table (Jensen, Bruneton) | Real constellations | 1 texel fetch (cube) or binned list | Optional data; no for default |

### 3.2 Unresolved stars become glow, and the hand-off

**Inherited:** Bruneton's split into punctual and area cube maps; Masana's per-pixel integrated starlight.
**Mine:** do the split *per pixel* at the magnitude where a layer's stars crowd the footprint, and conserve the
layer's mean when it fades.

For a pixel of solid angle `Ω_px`, the expected number of stars brighter than V is `N(<V)·g·Ω_px/4π`. At 1200
pixels across a 40° frame (`Ω_px = 3.4·10⁻⁷ sr`), that reaches 0.35 per pixel at V = 14 off the plane, and
about 1 per pixel at V ≈ 13 in the plane. Stars fainter than this must be continuum. Zooming 15× divides
`Ω_px` by 225, which moves the hand-off fainter by `log10(225)/s ≈ 2.35/0.36 ≈ 6.5` mag: **a 15× zoom should show
about 10^(0.36·6.5) ≈ 200× more stars per unit sky area**, while the mean brightness stays put.

Continuum from a layer j covering [V_j, V_j + ΔV]:

```
I_j(Ω) = g(b, V_j)·T_mix(Ω)·∫_{V_j}^{V_j+ΔV} 10^(−0.4V)·ln10·s(V)·N(<V) dV / 4π     [V=0 stars per steradian]
```

The integral is a closed form in erf for the quadratic fit; tabulate `I(V)` once (16 entries, or compute in a
`const` array). Each resolved layer gets weight `w_j = smoothstep(1.5, 3.0, a_j / pixel)` where `a_j` is its cell
size; the continuum receives `(1 − w_j)·I_j`. Mean radiance is exactly invariant to zoom.

**Grain (inherited idea, Tonry & Schneider's surface-brightness fluctuations).** The unresolved part is not
smooth: its per-pixel variance is `σ² = Ω_px · Σ_j (1−w_j) n_j ⟨F²⟩_j`, dominated by the brightest unresolved
layer. Draw that layer one step further as "grain": a star layer at sub-pixel cell size whose discs are clamped
to the footprint (that is exactly what the current 1300- and 1600-cell layers are), weighted by
`(1 − w_j)·w_grain` so that its variance, not its mean, matches. This is what makes the band look granular in
photographs (reference `night-06`) instead of a wash.

### 3.3 Band-limiting point stars: no aliasing, no twinkle

| Technique | Rule | Flicker bound | Cost |
|---|---|---|---|
| lsStars disc (ours, inherited) | Gaussian, `σ² = σ_psf² + (0.53 px)²`, flux-normalised | Summed-flux ripple ≈ `2·exp(−2π²σ²)` per axis: 1.5 % at 0.53 px, 0.04 % at 0.8 px | 1 exp per star in reach |
| DNGR (James et al. 2015) | Truncated Gaussian over a beam of radius 2 px | Centre vs corner ≤ 2 % | Film-scale |
| Bruneton 2020 | Star as 1×1-px square, tent weights `f(w)f(h)`, star texels mip-summed | Exact flux; tent shape | 1 fetch per texel in ≤ 9×9 |

**Rule for the module:** each star is a flux-normalised Gaussian with `σ_px ≥ 0.6 px` (ripple 0.1 % per axis,
measured flicker for round 1 at .53 px was already within 1 %), searched over the 2×2 nearest cells (the
existing `stars()`), so a star is never cut by its cell. Peak radiance scales as `F/(2πσ²)`, so zoom raises
peaks and never changes summed flux. Stars never twinkle from space; nothing is time-dependent.

### 3.4 PSF, glare and bloom

A camera star image is a Moffat core with wings (Trujillo 2001, β ≈ 4.8 for seeing; for a space camera the
wings come from diffraction and lens scatter and fall roughly as r⁻³ beyond the Airy core). The eye adds Spencer
1995's glare. Bruneton applies bloom on mips of the HDR frame. **Rule:** the module outputs true HDR star flux
(no per-star clamp) with only the Gaussian core; the frame's existing bloom (`stdlib/post/bloom.loft` in the
studio) provides wings. With a Pareto tail of flux, bright stars then look larger by an amount set by the
bloom kernel and the develop curve, not by a per-star size rule. Diffraction spikes are a lens choice, not
sky content; leave them to post.

### 3.5 The galaxy: density models and dust as extinction along the line of sight

| Technique | Buys | Cost/px | Fit |
|---|---|---|---|
| Photographic panorama (Jensen 2001; Mellinger 2009) | Real look | 1 fetch, 14400×7200 image | Not procedural; download |
| Volume integral through disc + bulge + dust models (Bahcall–Soneira, Besançon, Drimmel–Spergel) | Correct band geometry, dust in the plane, bulge | 16–64 steps per ray | Offline or baked to a cube once |
| **2-D sky-plane model: smooth stellar profile × dust transmittance with a depth law** | The same look from a viewpoint inside a disc | ~10–14 taps | Yes |
| Spiral-galaxy renderers seen from outside (beltoforion, Gaia Sky) | Galaxies as objects | Volume march | Only for a galaxy *in* the frame |

Two things from the volume models carry into a 2-D model:

1. **Most structure in the band is dust on a smooth stellar disc.** The Gaia map (reference `night-03`) shows
   a smooth disc and bulge cut by dust; the Planck dust map (`night-04`) shows that dust is thin, concentrated
   in the plane and filamentary. So the stellar density can be smooth (a mild lognormal, σ_ln ≈ 0.2, for star
   clouds) and the richness must come from the dust.
2. **Dust is thinner than the stars.** Scale heights ≈ 134 pc (dust, Drimmel & Spergel as quoted by a later
   fit) against ≈ 300 pc (thin-disc stars). In the sky that means dust latitude width ≈ half the stellar width
   (`w_d ≈ 0.5 w_*`) and, along any line of sight, a fraction of the stars lies in front of the dust.

**Sandwich model** (inherited from Disney et al. 1989, unverified detail): stars fill a slab of optical length 1,
dust fills a centred sub-slab of relative thickness ζ = w_d/w_* ≈ 0.45, with total optical depth τ. A star at
fractional depth `u ∈ [0, 1]` sees dust depth `D(u) = clamp((u − (1−ζ)/2)/ζ, 0, 1)` and transmittance
`exp(−τ_rgb·D(u))`. The mean over u, for the continuum:

```
T_mix(τ) = (1−ζ)/2 + ζ·(1 − e^{−τ})/τ + (1−ζ)/2·e^{−τ}
```

As τ → ∞, `T_mix → (1−ζ)/2 ≈ 0.28`: **a lane keeps about a quarter of the light and of the resolved stars**,
exactly the "stars in front of the rift" in photographs. Each resolved star draws its own `u` from its hash.

Reddening (Cardelli et al. 1989, R_V = 3.1) in linear RGB: `τ_rgb ≈ τ_V·(0.78, 1.00, 1.30)`.

### 3.6 Dust structure, statistically

Measured: spectrum `k^−2.7` across 30″–8° (Miville-Deschênes 2010); lognormal column-density PDF with a
power-law tail in star-forming clouds (Kainulainen 2009); filaments of near-constant width (Arzoumanian 2011);
projected boundaries with fractal dimension ≈ 1.3–1.4 (Elmegreen & Scalo 2004); filaments aligned with the
magnetic field (Planck, reference `night-04`).

**Recipe (mine, from these statistics):**

```
G(Ω)   = Σ_i a_i·w_i·grad3(R_i·Ω·f_i)/σ_grad        unit-variance Gaussian field
           f_i = f_0·2^i,  a_i = 2^{−0.35 i} (P_2D ∝ k^{−2.7} ⇒ H = 0.35)
           R_i a fixed random rotation per octave (no lattice preference)
           w_i = 1 − smoothstep(0.20, 0.42, f_i·pixel/2π)   footprint gate (inherited, psFade/psTexture)
τ(Ω)   = τ_0(l, b)·exp(σ_ln·G − σ_ln²/2)·(1 + κ_f·F(Ω))
τ_0    = τ_c·exp(−|sin b| / w_d)·L(l)               macro: plane, longitude profile
σ_ln   ≈ 1.0 in the plane, 0.5 at |b| ≈ 3 w_d        rougher where denser
F(Ω)   = ridge(G_aniso)²: two octaves of ridged noise in a frame stretched 3:1 along a slowly turning direction
         field (parallel to the plane at low |b|, swirling with a curl-noise potential at mid scales)
```

Interiors now have structure at every scale and edges appear where the lognormal field thins; no threshold,
no mask. A domain warp by a curl potential (inherited: HZD uses curl to distort its detail noise) gives
mid-scale swirl without breaking the spectrum.

**Zoom without a change of mean (mine, Gauss–Hermite fold).** Faded octaves leave unresolved log-variance
`σ_u² = σ_ln²·Σ_i a_i²(1 − w_i²)/Σ a_i²`. The pixel's mean transmittance over that subpixel lognormal is

```
⟨e^{−τ}⟩ ≈ (1/6)·e^{−τ_r·e^{−√3 σ_u − σ_u²/2}} + (2/3)·e^{−τ_r·e^{−σ_u²/2}} + (1/6)·e^{−τ_r·e^{+√3 σ_u − σ_u²/2}}
```

(3-point Gauss–Hermite over g ~ N(0,1), τ_r the resolved part.) Three `exp` per pixel; zooming moves variance from
the fold into visible octaves and the mean transmittance holds. This is the Continuum Materials ledger
(`design_docs/continuum_materials.md`: unresolved slope variance folded into roughness) carried to extinction.
For the sandwich mixture apply it to `T_mix` per Hermite node.

**Diffuse galactic light (mine, calibrated to the 20–30 % figure):**
`S = χ·ω·(1 − e^{−τ})·Ī(Ω)·(0.90, 1.00, 1.12)`, with ω = 0.6 (dust albedo in V), Ī the band continuum
evaluated at the macro scale only, χ set so that DGL/ISL over |b| < 10° is 0.25. Lanes become warm grey, and
their fringes facing the bright bulge brighten where Ī is high. This replaces `rims`.

### 3.7 Emission and reflection nebulae; volumetric layers

Options seen: image-based reconstruction (Magnor, Wenger et al.), ray-marched noise volumes in shaders
(the Shadertoy "dusty nebula" family), Houdini volumes in film. Cost: 32–64 steps per covered pixel. They are
objects placed in a scene, not sky statistics. **Not in the first module.** The interface leaves room: the module
returns radiance, and a scene adds a nebula's radiance before or after, reusing `G` and the dust transmittance
function for its own dark globules. A focal nebula for the film (round 1's `nursery`) belongs in the scene.

### 3.8 Diffuse terms from orbit: zodiacal light, airglow, integrated starlight

| Term | From the ground (V, zenith, dark site) | From orbit |
|---|---|---|
| Airglow | ~145 S10, ~65 % (Wikipedia table; Leinert 1998) | **Below you**: a thin bright limb band; absent from the star field above the limb |
| Zodiacal light | ~60 S10 at high ecliptic latitude, ~140 − 90 sin\|β\| S10 below 60° (ING table) | The main diffuse term off the band; brightest toward the sun |
| Integrated starlight + DGL | ~15–25 S10 off the plane; far more in the band | The band itself (§3.2, 3.6) |

Unit: **1 S10 = one V = 10 star per square degree = 0.328 V=0 stars per steradian** (the module's unit, §4.1).
From orbit the sky between band and sun is darker than any ground site, so the band's contrast is higher than in
ground photographs — the ISS references (`night-01`, `night-02`) show it, with the green airglow line along the
limb.

**Airglow at the limb (touches both modules).** The 557.7 nm [O I] layer peaks near 95–100 km, ~10 km thick
(*unverified*; Jensen places theirs at 80 km); [O I] 630 nm is fainter and higher (150–300 km). A shell of
thickness H at radius R seen tangentially has path `2√(2RH) ≈ 720 km` for H = 10 km, against 10 km vertically:
**72× brighter at the tangent than looking straight down** *(mine)*, which is why it is a thin line. Round 2's
`moonlit` variant already models this; it stays in the scene's atmosphere code.

### 3.9 Cloud cover from orbit: what is synthesised and how

| Technique (who) | Buys | Cost/px | Fit for orbital |
|---|---|---|---|
| Weather map driving coverage and type (HZD 2015; Frostbite 2016) | Art-directable layout; regimes | 1 fetch | Yes, generated procedurally instead of painted |
| Perlin–Worley base eroded by Worley detail, curl-distorted (HZD) | Billowy, connected cumulus | 2 3D fetches per step | The *idea* (Worley for cells, curl distortion) yes; the 3D textures no |
| Volumetric ray march (HZD, Nubis³ 2023, Frostbite, Pixar *Lightyear*) | True 3D, silhouettes, self-shadow | 64–128 steps × 6 light taps; ~2 ms on PS4 after reprojection | Only for a close limb; at ≥ 0.5 km/px a 2.5-D layer is indistinguishable |
| Layered cloud types + cover primitives + vortex warps (Webanck et al. 2018) | Planet-wide editing, Coriolis swirl | ~primitives in reach | Warps yes; they state cyclones are not supported |
| Bounded cascade (Cahalan 1994; Wood & Field 2011) | Correct size distribution and `k^−5/3` spectrum | ~1 tap per octave | Yes: equivalent to an fbm with gain 2^(−1/3) multiplied, not added |
| Flow advection (Neyret 2003; Bridson 2007; Vlachos 2010 dual-phase) | Motion that follows wind, no sliding texture | 2× the field | Yes for animation; `stdlib/noise/curl_flow` has it |
| Cellular convection (open/closed cells, Wood & Hartmann 2006), streets (Atkinson & Zhang 1996) | The textures that read as "real Earth" from orbit (references `cloud-02`, `cloud-03`) | One 3×3 Worley | Yes |
| Simulation (fluids on the sphere, reaction–diffusion) | Physically coherent systems | A solver per frame | No for default; possible baked-weather option later |
| Satellite cloud maps (Blue Marble, film plates) | Real | Download | Not by default |

What reads at orbital distance, from the references: (1) **organisation by flow**: comma clouds and fronts
spiralling into lows, a hurricane's log-spiral bands and eye (`cloud-01`), von Kármán vortex streets in the lee
of islands (`cloud-04`); (2) **organisation by convection**: closed cells as a honeycomb of bright cells with dark
seams, open cells as dark cells with bright rings, often side by side (`cloud-02`), streets aligned with the wind
in cold outbreaks (`cloud-03`); (3) **a power law of sizes** from sheets thousands of km across to popcorn cumulus
at the pixel. Ours has none of the three.

### 3.10 Lighting at orbital scale

| Effect | Technique | Cost | Note |
|---|---|---|---|
| Albedo vs thickness | Plane-parallel two-stream: `R(τ) = τ'/(2 + τ')`, `τ' = (1−g)τ`, g = 0.85; diffuse transmittance `T_d = 1 − R` (conservative) | ALU | Inherited textbook result (Bohren 1987, from memory); a baked slab LUT `R, T (τ, μ0, μv)` (Bouthors 2008 idea) is better: 32×16×16 RG16F = 16 kB |
| Forward scattering, silver lining | Single-scatter slab term with a two-lobe HG phase (g₁ = 0.8, g₂ = −0.2, 0.7/0.3; the Frostbite/HZD choice) | ALU | Edges with τ ≈ 1 glow when the sun is beyond them; no separate hack |
| Multiple scattering inside thick cloud | Wrenninge octaves (Frostbite) or the LUT | LUT fetch | LUT covers it |
| Self-shadowing relief | Height field `h(x)` from the cloud field, normal from analytic gradient noise derivatives (`stdlib/noise/grad_deriv`) | taps already paid | Low sun → strong relief |
| Cast shadow on ground | One coarse evaluation at `x + h·tan θ0·ŝ` (round 2's `psSunward`), `e^{−τ_s/μ0}` | 1 coarse eval (~4 taps) | Visible near terminator where offsets reach many px |
| Terminator colour | Cloud top at height h stays lit until the sun is `√(2h/R)` below the ground horizon (3.2° for h = 10 km) *(mine)*; sunlight to the top reddened by `exp(−τ_R·m)`, `τ_R ≈ (0.050, 0.099, 0.223)` RGB (Rayleigh fit `0.0088·λ^−4.05`), m from `shellAirMass` | ALU | Visible in `cloud-05` |
| Aerial perspective, limb | `stdlib/lighting/celestial.wgsl` `shellAirMass` / `shellLight` | exists | Reuse; not part of the cloud module |
| Night: moonlight | The same lighting with the moon as the light (full moon ≈ 2.5·10⁻⁶ of sunlight) | same | |
| Night: city light through cloud | Emission seen through cloud = `T_d(τ)·E_blur`, `E_blur` = the city field at a footprint widened by the cloud's base height + thickness (~2–3 km) *(mine: a mip bias)* | 1 extra city eval at coarser scale | Gives the soft orange glow under thin cloud in `planet-round2/reference` |

### 3.11 Level of detail from whole disc to close limb

Inherited rule (psFade, Continuum Materials): every octave fades to its mean before its period drops below
~2.4–5 px; its variance is folded into the threshold width. Footprint on the sphere: `pixel_rad × slant range /
μv` along the foreshortened axis (`celestial.wgsl` `skyFootprint` already handles the slant at tangency). Gate on
the *major* axis near the limb: slight blur across, no aliasing, and aerial perspective lowers contrast there
anyway. Nothing switches at a distance; every weight is a smooth function of footprint, so there is no pop.

### 3.12 Anti-aliasing a thresholded field

Thresholding a field with a step aliases. Inherited fix (round 3 dust, `psCrispCloud`): treat the unresolved
octaves as Gaussian noise of variance σ_u² added to the field; then the pixel's mean coverage is
`Φ((v − t)/√(w² + σ_u²))` exactly for a Gaussian, with w the authored edge softness. Mine: choose t from the
target coverage c so that coverage is a *control* and stays invariant under zoom:
`t = μ_v + σ_v·Φ⁻¹(1 − c)`, σ_v the total (resolved + folded) standard deviation. Approximations:
`Φ(x) ≈ 1/(1 + e^{−1.702x})` (already in round 3), `Φ⁻¹(p) ≈ 4.91·(p^0.14 − (1−p)^0.14)` (Tukey lambda;
better than 0.01σ over the useful range — *verify numerically before relying on it*).

---

## 4. The design

Both modules live entirely in `stdlib/` (`.loft` signatures over `.wgsl` bodies, the pattern of
`stdlib/noise/curl_flow.loft`), add 0 LOC to `crates/`, and leave `stdlib/lighting/celestial.wgsl`'s
`nightSky`/`stellarDust` and the existing scenes untouched.

### 4.1 `stdlib/sky/night_sky`

**Usage, written first.**

```loft
use stdlib::sky::night_sky::{night_sky, point_star, Galaxy, MILKY_WAY}

# A game: the default sky.
pub fn backdrop(rd: d3@World, pixel: f) -> rgb = night_sky(rd, pixel, MILKY_WAY) * 2.0e-4

# The film: the band along the departed jet, the bulge at the focus, a little less dust, one hero star.
const BAND = Galaxy(centre: [0.087, -0.075, 0.993]@World, pole: [0.2765, 0.961, 0.0]@World, dust: 0.8, seed: 3u)
pub fn closing_sky(rd: d3@World, pixel: f) -> rgb =
  (night_sky(rd, pixel, BAND) + point_star(rd, pixel, [0.31, 0.12, 0.94]@World, -1.2, 9500.0)) * EXPOSURE
```

Read cold, the questions a stranger would ask and the answers the interface gives:

- *What is `pixel`?* The angular width of one pixel in radians along the ray (in a fragment pass
  `length(fwidth(rd))`; in a compute pass the camera's `fov / width`). It is required: it is what makes the sky
  band-limited. Passing a large value (0.3 rad) returns the smooth mean, which is the correct radiance for sky
  lighting (`sky_patch` integration) with no separate function.
- *What units come out?* Radiance in **V = 0 stars per steradian** (1 S10 = 0.328). A V = 0 star's summed
  pixels equal 1 × its solid angle. Multiply by the scene's exposure; a physically exposed sunlit scene would
  show no stars, so every film and game chooses this number.
- *Do `centre` and `pole` need to be perpendicular?* No: `pole` is made perpendicular to `centre`
  (Gram–Schmidt), documented on the type.

**Public surface: one type, one constant, two functions.**

```loft
pub struct Galaxy { centre: d3, pole: d3, dust: f, seed: u }
#   centre  direction of the galactic centre (the bulge)            default: 30° below the horizon toward +z
#   pole    the side the band's north faces; made perpendicular     default: tilted 60° from +y
#   dust    multiplier on optical depth, 1 = Milky-Way-like, 0 = none
#   seed    selects the star and dust realisation
pub const MILKY_WAY: Galaxy
pub fn night_sky(rd: d3, pixel: f, galaxy: Galaxy) -> rgb
pub fn point_star(rd: d3, pixel: f, at: d3, magnitude: f, kelvin: f) -> rgb
```

`point_star` buys a footprint-correct, flux-conserving star of a given magnitude and colour temperature: a
named sun of another system, a planet seen as a point, a distant ship's light. Without it an author writes a
Gaussian that either aliases or changes brightness under zoom.

Cut before showing: `exposure` (a multiply), `limiting_magnitude` (the footprint decides what resolves; a limit
would break the continuum hand-off), star `density` (counts are the sky's; a sparser sky is `dust` or a
different galaxy, not fewer stars), `bulge`, `band_width` and arm controls (the viewpoint-inside-a-disc model
fixes them; ask again when a scene needs another galaxy), zodiacal light (needs the sun; add when a shot shows
it), nebulae (scene objects, §3.7), a catalogue (§3.1), twinkle (none from space).

**Default look, zero configuration.** A band ≈ 20° wide at FWHM, brightest and widest round `centre` with a warm
bulge ≈ 10° across, cut along its midline by a lognormal dust rift that leaves foreground stars and brown-grey
scattered light; the band granular down to the pixel; ~4 000 stars to V = 6 over the sky, ~200× more per area
revealed at 15× zoom; colours from blue-white to orange with K-giants among the bright ones.

**Core computation per pixel.**

```
frame:    (l, b) from rd, centre, pole           sin b = rd·p̂ ;  l = atan2(rd·(p̂×ĉ), rd·ĉ)
stars:    ρ_*(l,b) = exp(−|sin b|/w_*)·(1 + 2.5 e^{−l²/(2·0.6²)})·(1 + B·e^{−(l²+4 b²)/(2·0.12²)})
          ·exp(0.2·G_*(Ω) − 0.02)                     smooth disc, longitude profile, bulge, mild star clouds
          w_* = 0.09 rad (≈ 5°, band FWHM ≈ 20° with wings)     (mine; calibrate to night-03)
dust:     τ(Ω) per §3.6, w_d = 0.45 w_*, τ_c = 4·dust, σ_ln from 1.0 → 0.5 off-plane
layers:   j = 0..J, V_j = −1 + 1.5 j, J such that V_J ≤ 20
          n_j(Ω) = ΔN_j/(4π)·g(b, V_j)·ρ_*(Ω)/⟨ρ_*⟩       expected stars per sr
          cell a_j = sqrt(0.4/n̄_j)  (fixed per layer from the sky mean; local ρ sets occupancy p = min(0.9, n_j a_j²))
          w_j = smoothstep(1.5, 3.0, a_j/pixel)          resolved weight
          resolved: 2×2 cell search (1 cell for the sparse bright layers, the `leanStars` saving),
            V from the truncated exponential with local slope s(V_j), F = 10^{−0.4V},
            u = hash → transmittance exp(−τ_rgb·D(u)) (sandwich), colour from T = 7000/(B−V+0.56) with
            B−V drawn from a two-population mix (hot fraction falling with V)
          continuum += (1 − w_j)·I_j·T_mix(τ)  (Hermite-folded, §3.6)
          grain: the first unresolved layer drawn as sub-pixel discs at weight (1 − w_j)·√(…) for SBF variance
DGL:      + χ ω (1 − e^{−τ}) Ī_macro
```

**Expected cost per pixel** at 1200 px across: frame and macro profile ~30 ALU; dust 6–8 gated taps + 3 exps;
star clouds 2 taps; resolved layers: at 1200 wide layers to V ≈ 13 resolve (≈ 10 layers, 1 cell for V < 7,
2×2 above) ≈ 30 hashes; continuum and DGL ~20 ALU. **Total ≈ 10 taps + 30 hashes ≈ round 3's cost (1.5–1.8 ms
at 1200×520 contended); prediction: 1.2–2.0 ms contended, ≤ 0.8 ms on an exclusive run.** At 15× zoom, five more
layers resolve and dust octaves enter: ≤ 1.6× the 1× cost. If that is too much for a game, bake the macro part
(ρ_*, τ at octaves ≥ 4 px, Ī) into a 6×512² RGBA16F cube on frame 0 (12.6 MB) and keep the fine octaves and the
stars analytic; the sky is static under camera motion, so the bake never changes.

**Inherited:** footprint-conserving discs and latitude-scaled occupancy (lsStars, round 1), 2×2 cell search and
sparse-layer saving (rounds 1–2), Pareto flux per layer (round 1), Bruneton's punctual/area split, DNGR's flicker
bound, octave fades with variance folding (psTexture, Continuum Materials), HZD's curl-distorted detail.
**Mine:** magnitude layers sized from the Gaia count fit with a per-pixel continuum hand-off; SBF grain; the
sandwich depth per resolved star; the k^−2.7 lognormal dust with Gauss–Hermite folding; DGL tied to the band
continuum; `pixel` as the single switch between backdrop and sky-lighting use.

### 4.2 `stdlib/sky/planet_clouds`

**Usage, written first.**

```loft
use stdlib::sky::planet_clouds::{clouds_over, cloud_cover, Weather, EARTH}

# n: unit normal of the ground hit in the planet's frame (+y is the rotation axis).
# to_eye: unit vector from the ground toward the camera. footprint_m: one pixel's width on the ground.
fn planet_surface(n: d3@Planet, to_eye: d3@Planet, footprint_m: f, t: f) -> rgb {
  let w = Weather(radius_m: 6.371e6, cover: 0.62, storm: [0.42, 0.35, 0.84]@Planet, seed: 4u, time_s: t)
  clouds_over(ground_albedo(n), city_lights(n, footprint_m), n, to_eye, footprint_m, SUN, SUN_RGB, w)
}
# Moonlit night: the same call with the moon as the light.  A game without a hero storm: EARTH with its time set.
```

Questions a stranger would ask, answered by the interface:

- *What do I pass as ground?* Two terms, because they meet cloud differently: `ground_albedo` (reflects the
  light, is shadowed by cloud) and `ground_emit` (city lights, lava, glows: transmitted and spread by cloud).
- *Where is the atmosphere?* Not here, except that sunlight reaching cloud tops is reddened by Earth-like air
  (needed for the terminator, which an author cannot do per cloud-top height). Apply the scene's aerial
  perspective and limb (`celestial.wgsl` `shellLight`) to the returned radiance.
- *How do I get the footprint?* `pixel_rad × distance / max(dot(n, to_eye), 0.05)`, or `skyFootprint` from
  `celestial.wgsl`.

**Public surface: two types, one constant, two functions.**

```loft
pub struct Weather { radius_m: f, cover: f, storm: d3, seed: u, time_s: f }
#   radius_m  planet radius (sets every physical scale)                         EARTH: 6.371e6
#   cover     mean cloud fraction over the planet, 0..1                         EARTH: 0.67
#   storm     centre of a hero tropical cyclone on the unit sphere, or [0,0,0]  EARTH: none
#   seed      realisation;  time_s  weather time (systems drift and turn)
pub struct Clouds { tau: f, top_m: f }      # optical depth (visible) and cloud-top height above ground
pub const EARTH: Weather
pub fn cloud_cover(n: d3, footprint_m: f, weather: Weather) -> Clouds
pub fn clouds_over(ground_albedo: rgb, ground_emit: rgb, n: d3, to_eye: d3, footprint_m: f,
                   light: d3, light_rgb: rgb, weather: Weather) -> rgb
```

`cloud_cover` buys the field without lighting: for an author's own shading, shadows on terrain a game shades
itself, or a cloud mask for other effects. `clouds_over` buys everything the film needs: parallax shell,
reflectance by optical depth, forward scattering, relief, cast shadows, terminator colour, lights through cloud.

Cut before showing: regime controls (climate zones are a function of latitude and the field, §below; ask when
a planet needs to be other than Earth-like), wind speed (time_s scaled is the same), separate cirrus controls,
`pole` (the planet frame's +y), cloud colour (cloud is white; colour comes from the light and the air), shadow
strength and silver-lining strength (both follow from τ and phase), a volumetric mode (§3.9: unnecessary at
≥ 0.5 km/px; revisit for a close limb).

**Default look, zero configuration (`EARTH`).** An Earth-like planet: a broken ITCZ line of convective clusters
near the equator; clear subtropics with closed-cell stratocumulus decks and open-cell fields beside them;
mid-latitude comma clouds and frontal bands spiralling into 6–10 lows per hemisphere (counter-clockwise north,
clockwise south); cirrus streaks along the jets; cloud sizes from 3000 km sheets down to the pixel; white thick
cloud, translucent thin cloud with bright sun-facing edges near the terminator, grey shadows on the sea, tops
pink-orange past the terminator.

**Cloud field construction (per pixel).** x = R·n (metres), φ = latitude.

```
1. Flow (macro, ~1000–3000 km).
   Lows: K seeded centres c_k per hemisphere drifting eastward with time, radius r_k ∈ [800, 2000] km;
   hero storm: c_s = weather.storm, r_s ≈ 400 km.
   Spiral warp: for each low within 2 r_k, rotate x about c_k by
       θ_k(r) = ±(1/tan ψ)·ln(r/r_0)·exp(−(r/r_k)²)          ψ = pitch, 15–25° (unverified range), sign by hemisphere
   Shear frame: local wind direction ê from the stream function ψ(x) = ψ_zonal(φ) + Σ ψ_k (curl on the sphere,
   `curl3` in stdlib/noise/curl_flow); anisotropic coordinates (x·ê/a, x·ê⊥), a = 1 + 4·|u|/u_max (streets).
2. Synoptic coverage c_loc(x) = cover·Z(φ)·(1 + 0.6·g_syn(x')) normalised to the planet mean `cover`,
   Z(φ) a zonal profile (high in ITCZ and 40–65°, low at 15–30°; unverified shape, tune to a cloud climatology);
   fronts: bands exp(−(d_f/w_f)²), w_f ≈ 150 km, d_f the distance to a log-spiral arm trailing each low.
3. Regime ρ(x) ∈ [0,1]: 0 = closed cells, 1 = open cells, from latitude, coverage and a coarse noise
   (closed where coverage is high and subtropical, open behind fronts).
4. Cells (meso, λ_cell = 20–60 km): Worley F1, F2 in the shear frame (needs a 3D `cellular3` in stdlib/noise);
   e = F2 − F1;  cells = mix(Φ((e − e0)/s), 1 − Φ((e − e0)/s), ρ)   closed = cloud in cells, open = cloud on rims.
5. Texture (≤ λ_cell/2 down to the footprint): Σ_i 2^{−i/3}·w_i·grad3(R_i·x'·f_i)   gain 2^{−1/3} ⇒ k^−5/3
   (Cahalan); multiplicative (bounded cascade): v_tex = Π_i (1 + β_i·g_i), β_i = 0.5·2^{−i/3}, which yields the
   l^−1.66 size law (Wood & Field show a bounded cascade fits it).
6. v = 0.45 g_syn + 0.30 cells + 0.25 ln v_tex  (known mean μ_v and resolved/unresolved variances)
   P = Φ((v − t)/√(w² + σ_u²)),  t = μ_v + σ_v Φ⁻¹(1 − c_loc)                 filtered threshold (§3.12)
7. τ = τ_reg·P·exp(κ·max(v − t, 0)), τ_reg: 8 cells, 20 fronts, 40 storm core; clamp 80.
   Cirrus: a second, thin layer: τ_ci = 1.5·Φ(...) of a ridged field stretched 8:1 along the jet, top 10 km.
8. Top height h = h_reg + H_reg·P·(v − t)/σ_v   (cells 1.5–2.5 km, fronts 6–9 km, storm eyewall 14 km).
```

**Lighting (per pixel)** with μ0 = n·light, μv = n·to_eye, cos Θ = −light·to_eye (scattering angle):

```
shell:     cloud evaluated at the parallax point n_h = n + (h/R)·(to_eye − μv n)/μv (round 2's psShell)
sun:       E_top = light_rgb·exp(−τ_R·airmass(μ0, h))      lit while μ0 > −√(2h/R)
relief:    N = normalize(n − ∇h)   (analytic gradient from grad_deriv), μ0' = N·light
reflect:   L_c = E_top μ0'/π·R_LUT(τ, μ0', μv)  +  E_top·ω·p_HG2(Θ)·μ0'/(μ0'+μv)·(1 − e^{−τ(1/μ0'+1/μv)})·e^{−...}
           (the second term is single scattering, which dominates at τ ≲ 2: silver lining and bright thin edges)
shadow:    τ_s = cloud_cover(n + h tan θ0 ŝ, coarse) ;  ground direct ×= e^{−τ_s/μ0}
ground:    L_g = albedo·E_top μ0/π·e^{−τ_s/μ0} + albedo·sky_fill   (sky fill: a small constant, the scene's job)
through:   T_d = 2/(2 + (1−g)τ)  (diffuse transmittance);  L_e = T_d·ground_emit
out:       L = L_c + T_d·L_g + L_e
```

Spreading of emission through cloud is the one weakness of passing `ground_emit` as a value: true spreading
needs the emitter evaluated at a footprint widened by the cloud base height plus thickness (~2–3 km). The module
only attenuates it by T_d; a scene that wants the soft orange glow under cloud evaluates its lights at
`footprint_m + 2·(top_m)` using `cloud_cover`'s output and passes that as `ground_emit`. This is documented on
the function rather than adding a callback.

**Expected cost per pixel** at the film's 10.25 s framing (planet ≈ half the frame, ~0.5–2 km/px):
flow and warps ~60 ALU + 3 taps; cells one 3×3 Worley (27 hashes in 3D, or 9 if done on a cube-face 2D chart);
texture ≤ 6 gated taps; shadow ≈ 4 taps (macro + cells only); LUT 2 fetches; HG ~20 ALU.
**≈ 13 taps + 27 hashes. Prediction: 1.0–1.6 ms at 1200×520 contended for the planet pass, ≤ 0.7 ms exclusive.**
For games, the macro and cell layers (scales ≥ 4 km) can be baked into a 6×1024² RG16F cube (τ, h; 25 MB) every
N seconds of weather time and the texture octaves added analytically (the HZD/Frostbite weather-map split).

**Inherited:** weather map → coverage → density with erosion by finer noise, curl distortion (Schneider & Vos
2015; Hillaire 2016); vortex warps (Webanck et al. 2018); bounded-cascade statistics (Cahalan 1994; Wood &
Field 2011); open/closed cells (Wood & Hartmann 2006); slab LUT (Bouthors et al. 2008); HG two-lobe phase and
multiple-scattering octaves (Frostbite, Wrenninge); dual-phase advection (Vlachos, already in stdlib); parallax
shell, sunward shadow, footprint fades, variance-folded threshold (rounds 1–2).
**Mine:** coverage as an exact control via `t = μ + σΦ⁻¹(1−c)` with folded variance; open and closed cells as one
Worley edge field inverted by a regime value; log-spiral rotation warp per low with hemisphere sign; the
terminator lit-height rule and per-top Rayleigh reddening; emission through cloud by T_d with a widened-footprint recipe.

### 4.3 What each module expects of stdlib/noise (additive)

- `grad3` with per-octave rotation and analytic derivatives: exists (`grad_deriv.wgsl` `noised3`).
- `cellular3` (3D Worley F1, F2): **new**, additive beside `cellular2`.
- `curl3`, `dual_phase_flow`: exist (`curl_flow`).
- `Φ`, `Φ⁻¹` approximations and the Gauss–Hermite fold: small helpers inside each module's WGSL; promote to
  `stdlib/math` only if a third user appears.

---

## 5. Build order

Each step names the prediction before it is built, as the repo asks.

### Sky, step 1 (most visible in the film): one density, dust that is a field, and the continuum hand-off

Build `night_sky` without SBF grain, DGL or the bake: frame, macro profile, k^−2.7 lognormal dust with the
Hermite fold and the sandwich law, magnitude layers from the count fit with per-pixel continuum. Swap it into the
stars study as one variant (`skyNightSky`) against reveal2 and lanes-small, same camera and timeline.

**Predicted visible result.** At thumbnail size: a band of similar brightness and placement to reveal2; lanes no
longer black: warm grey with stars in them. At 2400 wide and in the zoom strip: dust with mottled interiors and
filaments at every zoom, edges soft-fractal not polygonal; at 15× many more and fainter stars where round 3 shows
empty flat colour.

**Measurable checks (on lossless frames, study instruments already exist in round 3):**

| Check | Round 3 lanes-small (measured) | Predicted |
|---|---|---|
| Dust probe fine detail (std(probe − blur₃)/mean) at 1×, 2.5×, 6×, 15× | .038, .067, .112, .112 | flat within ±30 % across zooms, ≥ .08 at 15× |
| Radially averaged power spectrum slope of the dust probe, 6× and 15× tiles | not measured (flat interiors ⇒ steep) | −2.7 ± 0.3 |
| Mean change of the zoomed window vs 1× | +0.2 to +1.2 % | < 1 % (picture and dust) |
| Resolved stars inside lanes (transmittance < .4) per area / outside | ≈ 0 by eye | 0.25–0.45 |
| Detected stars per area at 15× / at 1× in the same window | ~1 (lattice spreads) | 50–300 (prediction: ~200) |
| Star counts per magnitude bin (from injected magnitudes, CPU) | single α = 1.25 | log-slope 0.50 ± .05 at V≈6, 0.35 ± .05 at V≈14 |
| Sky pass, shared GPU, 1200×520 | 1.83 ms | 1.2–2.0 ms |
| Flicker: summed star flux step rms at 48 fps | .19 % / .11 % | ≤ .2 % |

Sky step 2: SBF grain and DGL (check: band pixel-to-pixel variance after subtracting resolved stars within 20 % of
`Ω_px Σ n F²`; DGL/ISL in |b| < 10° = 0.25 ± 0.05). Step 3: point_star and bloom wiring (check: apparent radius
at the develop curve's half-max grows monotonically with magnitude over V = −1…6). Step 4: optional macro bake
for games (check: identical mean, cost ≤ 0.6× of step 1).

### Clouds, step 1 (most visible): the flow-organised field, with round 2's lighting kept

Build `cloud_cover` (flow warps, synoptic coverage, open/closed cells, k^−5/3 cascade texture, filtered
threshold with exact coverage) and drive round 2's `psCrispLayer` lighting from its τ (opacity = 1 − e^{−τ}) as
one new variant in the planet study.

**Predicted visible result.** At 10.25 s: fronts and comma clouds curving across the disc, a field of cellular
cloud in the clear areas, streaks aligned with the flow, no blocky patches; at 7 s on the far limb, the same
systems foreshortened with no shimmer; at 12 s, a storm spiral if `storm` is placed in frame.

**Measurable checks:**

| Check | Round 2 `daylit` / `crisp` (to measure first) | Predicted |
|---|---|---|
| Orientation histogram of cloud-edge gradients (structure tensor, 36 bins, in the noise's own unrotated frame): max of bins at 0°, 90° over their neighbours | > 1.3 (value-noise lattice) | < 1.08 (no lattice peaks) |
| Cloud object sizes (connected components of P > .5 on the 2400-wide 10.25 s still, sizes in km) | one hump near the base wavelength | cumulative N(>l) ∝ l^−0.66 ± 0.15 over ≥ 1.5 decades |
| Perimeter–area dimension of the same objects | not measured | 1.35 ± 0.1 |
| Mean coverage of a fixed window at 1×, 2.5×, 6×, 15× zoom | not measured | within 1 % of `cover`·Z |
| Motion residual: frame-to-frame difference after warping by the module's own flow, 48 fps | round 2 vs original measured | ≤ round 2's soft, and lower than an unadvected texture by ≥ 2× |
| Planet pass, shared GPU | ~round 2 | 1.0–1.6 ms at 1200×520 |

Clouds step 2: τ-based lighting (`clouds_over`: slab LUT, single-scatter forward term, relief, shadows,
terminator). Check: thin-edge brightness / interior brightness > 1.2 where the scattering angle < 40°;
cloud tops lit 2–4° past the ground terminator with R/B > 1.5; ground shadow offset = h·tan θ0 within 10 %.
Step 3: night side (moonlight, emission through cloud). Check: summed city light under thick cloud (τ = 20) ≈ 40 % of
clear (T_d = 2/(2+3)), under thin cloud (τ = 2) ≈ 87 %, both spread over ≥ 2·top_m. Step 4: optional bake for games.

---

## 6. What I could not verify

- Bahcall & Soneira's Appendix B latitude formulas (scan not read): the g(b, V) law is mine and must be fit to a
  Gaia count map before it is a gate.
- Pixar's *Lightyear* planet-cloud talk: only the abstract; the PDF URL redirects.
- Wrenninge 2013 and Spencer 1995 PDFs did not download; their content is as cited by Hillaire 2016 and Bruneton
  2020.
- Disney et al. 1989 (sandwich), Tonry & Schneider 1988 (SBF), Cardelli et al. 1989, Bohren's two-stream
  albedo, the 557.7 nm layer height, the 15–25° rainband pitch, Atkinson & Zhang's and Wood & Hartmann's exact
  numbers, Arzoumanian's 0.1 pc and Kainulainen's PDFs: from abstracts or memory, not opened.
- The zonal cloud-fraction profile Z(φ): shape only; tune against a cloud climatology.
- No renders: every visible prediction above is untested.

# Tier 2 distilled portrait tables

## Worker 4 integration

```wgsl
//@import "../tier2_tables/tier2_ogrenci.wgsl" as t2
```

Copy the bake from `test_tier2_unpack.wgsl`. Bind four read-only storage arrays in order OgrenciGrid, OgrenciCreases, OgrenciSpots, OgrenciTileBin. Use `bake_tier2_eval(uv, subj)` with subject as u32, dirty only on subject change. Use raw GNM UVs, with **no V flip**. Pixel centers are position.xy / 1024. Both targets are rgba16f.

* Tier2Albedo = (ln_mel, ln_hemo, oxy, micro_ao). Use `t2::t2_chromophore_to_linear_rgb(alb.x, alb.y, alb.z)` and multiply cavity visibility by alb.w.
* Tier2Relief = (dh/du_mm, dh/dv_mm, h_mm, pack_dome_oil). Subtract relief.xy from Tier 3 additive normal components once. **Load .w with textureLoad before interpolation**. `let skin = t2::t2_unpack_dome_oil(relief.w);` returns (dome_amp_mm, dome_scale_01, oil_sheen_mask, roughness_base). For bilinear sampling decode each of four .w values before mixing. Bits from low to high are 3/3/3/2 mapped to [0,0.014] mm, [0,1], [0,1], [0.34,0.58]. All 0–2047 integers survive binary16 exactly.
* Tier 0 uses `t2::t2_baseline_gnm_skin(region_id, subj, uv)` returning linear RGB + roughness. No table reads.

## Shader interfaces

```wgsl
fn t2_bspline_w(f: f32) -> vec4f
fn t2_bspline_weights(f: f32) -> vec4f
fn t2_bspline_dw(f: f32) -> vec4f
fn t2_filter_atom(r1: vec4f) -> vec4f
fn t2_eval_crease_atom(uv_mm: vec2f, r0: vec4f, r1: vec4f) -> vec3f
fn t2_eval_spot_atom(uv_mm: vec2f, r0: vec4f, r1: vec4f) -> vec2f
fn t2_chromophore_to_linear_rgb(ln_mel: f32, ln_hemo: f32, oxy: f32) -> vec3f
fn t2_baseline_gnm_skin(region_id: u32, subj: u32, uv: vec2f) -> vec4f
fn t2_pack_dome_oil(dome_mm: f32, scale: f32, oil: f32, rough: f32) -> f32
fn t2_unpack_dome_oil(packed: f32) -> vec4f
fn bake_tier2_eval(uv: vec2f, subj: u32) -> Tier2Bake
@fragment fn bake_tier2_fs(@builtin(position) p: vec4f) -> Tier2Bake
```

The final two functions live in the harness. Worker 4 can import that file directly. It owns group 0 binding 2 (loft_params, subject at [5].x) and group 1 bindings 0–3 in the order above. MRT locations 0 and 1 are albedo and relief. There are five read-only storage arrays including params, zero shared bytes and no time, derivative or atomic inputs.

## What the numbers mean

The 96² layers are row-major in increasing V. The spline evaluates 16 clamped neighbors at `uv * 96 - 0.5`. Weights in ascending order are `((1-f)^3, 4-6f²+3f³, 1+3f+3f²-3f³, f³)/6`. Derivatives multiply by 96/400 to return slopes per mm. L1.zw hold log-pigment **variances**. L3.z carries the diffuse warmth estimate normalized as `(oxy - 0.30)/0.65`. Blood concentration is already in L0.y. Albedo is in linear light after conversion, with no exposure, display encoding or specular term.

Nobody's atom functions are in `src/doku/harita.wgsl` (atdort, atomH and atomR). The supplied `uret.wgsl` builds the cell graph. For axis d and normal n = (−d.y,d.x), use u = dot(Δ,d)/L and t = dot(Δ,n)/σ. Let w = max(0,1−u²), E = exp(−t²/2), F = exp(−t²/8) and P = A(E−F/2) + BtE. Then

```
height = w² P
gradient = d (−4uwP/L) + n w² (A t(F/8−E) + B(1−t²)E)/σ
spot = w² E (Δln_mel, Δln_hemo)
```

Spots follow the original Gaussian transverse profile with a finite longitudinal window. The bake first broadens σ to √(σ²+(400/1024)²/12) and multiplies amplitudes by σ/σ_filtered. Both evaluators cut off beyond six filtered sigmas. Tile bounds include the requested radius max(L,3σ) and the entire rotated filtered rectangle. This protects the wide F lobe at tile edges. The final height adds L0.w, 0.42 × relief_weight × neck_gain × stroke height, fine height times a smooth residual, and 0.3 × L2.x times a coarser residual. The gradient differentiates all factors. Micro AO is clamped to [0.65,1].

The spectral integral uses the two-layer Kubelka–Munk model in `src/cizici/renk.ts`. Its 31 samples run from 400 to 700 nm. Coefficients incorporate Jacques melanin and baseline absorption, Prahl oxy/deoxy extinction, D65, CIE 1931, the XYZ to sRGB matrix and per-channel white normalization. The stable exponential form cancels a common factor of exp(x)/2. The reference uses the original sinh and cosh form.

## Archive

A little-endian 16-byte header holds ASCII OGRENCI1 and four u16s (96, 16, 8192, 8192). Next come 16 pairs of f32 channel limits, the 16 f32 size dictionary entries from ogrenci.ts, two log-magnitude endpoints and one spot amplitude limit. Each six-bit symbol uses one byte of Nobody's alphabet. A channel starts at zero and accumulates deltas modulo 64 across the entire grid, including row transitions. The crease and spot payloads each hold eight planes in order y-high, x-high, y-low, x-low, angle, size, p, q. Positions use 12-bit bin centers. Angles index π/64 with odd fold sign corrected for axis reversal. Creases decode log magnitude using p/27 and phase using qπ/12. Spots use signed (code−31)/31 and the original strength-dependent scale.

| Per subject | Bytes |
|---|---:|
| Header and coefficients | 220 |
| 16 × 96² grid deltas | 147,456 |
| 8 × 8192 crease symbols | 65,536 |
| 8 × 8192 spot symbols | 65,536 |
| **Total** | **278,748** |

This is the source-format alphabet, 272.21 KiB per subject. Bit-packing those sextets would take 209,116 bytes including the header. No image is required for expansion. The GPU consumes expanded arrays and regenerated indices. Each subject occupies 2,228,224 bytes there. The preview is a separate inspection artifact.

## Source measurements and limits

All three supplied JPEGs contribute at native resolution. The primary photos provide a 14-landmark thin-plate warp onto the neutral face. Registration transfers filtered contrast and valley directions, excluding brow, eye and beard occlusion. The smaller profile supplies 20% of Subject 1's regional moments and the stage-lit portrait supplies 80%. Subject 0 uses the dark portrait alone. The Python source lists the sample ellipses in JPEG pixels. Per-photo gain is the geometric mean correction for forehead, cheek and bridge relative to a neutral model. Each region fits log concentrations, oxygen fraction and a free exposure with regularization toward the tissue ratios in the source. Neutral anchors (melanin fraction, blood fraction, oxygen) are (0.128, 0.029, 0.73) and (0.024, 0.032, 0.73).

These are **model estimates**. Absolute chromophores, blood oxygen, physical pore depth, oil and age cannot be recovered uniquely from an uncalibrated JPEG. The age contrast, anatomical stroke paths and unseen areas are authored. Subject 1 blends two people. Its reference distribution comes from the decoded `ogrenci.ts` fields and atoms. The first two images provide the spatial detail. Microstructure is synthesized with fixed seeds and weighted by the local measured bands. Broad forehead lines, canthal fans, orbital arcs, glabella, nasolabial and marionette folds, lip lines and neck bands are fitted on the exterior chart. The CPU rejects discontinuous curves. This avoids interpolating through the separate oral chart where head-space XY overlaps the cheek.

Sheen is the 95th percentile minus median of high-pass log luminance at 1.4 mm. Pore and crease power below are RMS of differences of Gaussians on log luminance. Nominal σ pairs are (0.19,0.55) and (0.55,2.3) mm with minimum widths of 0.45 and 0.8 pixels in the first two bands. The profile's finest band reflects sensor detail. Spot power uses σ = (0.32,2) mm in log red/green. The manifest records the effective widths, native medians, exposure gains, windows and input hashes.

| Image | Region | ln mel | ln blood | Oxy | Sheen | Pore | Crease | Spot |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| dark_skin | forehead | -2.0958 | -3.5932 | 0.7192 | 0.4415 | 0.1810 | 0.0816 | 0.0362 |
| dark_skin | cheek | -2.0323 | -3.5182 | 0.7673 | 0.3306 | 0.1379 | 0.0720 | 0.0349 |
| dark_skin | tip | -2.1699 | -3.2255 | 0.7488 | 0.1935 | 0.0812 | 0.0750 | 0.0475 |
| dark_skin | bridge | -2.0834 | -3.5424 | 0.7305 | 0.2445 | 0.0950 | 0.0820 | 0.0346 |
| dark_skin | upper | -2.2333 | -2.6373 | 0.5893 | 0.6449 | 0.1916 | 0.2161 | 0.0853 |
| dark_skin | lower | -2.5229 | -2.4686 | 0.6481 | 0.7213 | 0.2253 | 0.2121 | 0.0703 |
| dark_skin | orbital | -1.8980 | -3.4628 | 0.5202 | 0.7442 | 0.2077 | 0.2193 | 0.0782 |
| fair_beard_smile | forehead | -3.6673 | -3.4802 | 0.7380 | 0.2588 | 0.0728 | 0.0611 | 0.0545 |
| fair_beard_smile | cheek | -3.8171 | -3.4156 | 0.7511 | 0.2451 | 0.0690 | 0.0418 | 0.0284 |
| fair_beard_smile | tip | -3.9046 | -3.0991 | 0.7339 | 0.2984 | 0.0668 | 0.0991 | 0.0754 |
| fair_beard_smile | bridge | -3.7549 | -3.4617 | 0.7259 | 0.1834 | 0.0445 | 0.0532 | 0.0405 |
| fair_beard_smile | upper | -3.8355 | -2.4323 | 0.6480 | 0.3821 | 0.1030 | 0.1454 | 0.1461 |
| fair_beard_smile | lower | -4.1194 | -2.2724 | 0.7057 | 0.3738 | 0.1128 | 0.1686 | 0.1163 |
| fair_beard_smile | orbital | -3.6054 | -3.3435 | 0.5108 | 0.3900 | 0.1213 | 0.1309 | 0.0449 |
| beard_unsplash | forehead | -3.6402 | -3.4379 | 0.7467 | 0.1047 | 0.0378 | 0.0443 | 0.0240 |
| beard_unsplash | cheek | -3.8476 | -3.4706 | 0.7400 | 0.0686 | 0.0244 | 0.0215 | 0.0134 |
| beard_unsplash | tip | -3.8918 | -3.0924 | 0.7408 | 0.0665 | 0.0279 | 0.0405 | 0.0334 |
| beard_unsplash | bridge | -3.7468 | -3.4507 | 0.7288 | 0.0573 | 0.0239 | 0.0213 | 0.0167 |
| beard_unsplash | upper | -3.8056 | -2.3167 | 0.7321 | 0.2053 | 0.0825 | 0.1403 | 0.0729 |
| beard_unsplash | lower | -4.0612 | -2.1680 | 0.8126 | 0.2240 | 0.0843 | 0.1419 | 0.0807 |
| beard_unsplash | orbital | -3.4793 | -3.1880 | 0.5640 | 0.1031 | 0.0410 | 0.0462 | 0.0355 |

## Baked results

Median chromophores evaluated through the 31-band model. Oil and scale are means after unpacking. The last column is RMS slope in mm/mm.

| Subject | Region | ln mel | ln blood | Oxy | Linear RGB | Oil | Scale | RMS slope |
|---|---|---:|---:|---:|---|---:|---:|---:|
| 0 | forehead | -2.092 | -3.584 | 0.719 | 0.1831, 0.0755, 0.0363 | 0.5863 | 0.4158 | 0.0212 |
| 0 | glabella | -2.096 | -3.551 | 0.720 | 0.1830, 0.0752, 0.0363 | 0.8911 | 0.4387 | 0.0250 |
| 0 | orbital | -1.928 | -3.467 | 0.519 | 0.1518, 0.0612, 0.0292 | 0.1987 | 0.1848 | 0.0206 |
| 0 | bridge | -2.023 | -3.494 | 0.683 | 0.1703, 0.0687, 0.0330 | 0.7369 | 0.6737 | 0.0242 |
| 0 | tip | -2.170 | -3.238 | 0.745 | 0.1876, 0.0741, 0.0385 | 0.8159 | 0.8422 | 0.0266 |
| 0 | ala | -2.180 | -3.197 | 0.745 | 0.1880, 0.0739, 0.0387 | 0.8413 | 0.8503 | 0.0276 |
| 0 | cheek | -2.125 | -3.471 | 0.766 | 0.1873, 0.0759, 0.0374 | 0.1529 | 0.4314 | 0.0206 |
| 0 | inner_cheek | -2.127 | -3.422 | 0.751 | 0.1860, 0.0750, 0.0373 | 0.4021 | 0.6334 | 0.0259 |
| 0 | temple | -2.068 | -3.555 | 0.742 | 0.1799, 0.0732, 0.0351 | 0.1826 | 0.2095 | 0.0172 |
| 0 | upper | -2.287 | -2.674 | 0.636 | 0.1801, 0.0686, 0.0411 | 0.3700 | 0.1935 | 0.0242 |
| 0 | lower | -2.416 | -2.605 | 0.664 | 0.1939, 0.0740, 0.0462 | 0.3620 | 0.1948 | 0.0227 |
| 0 | chin | -2.061 | -3.611 | 0.743 | 0.1799, 0.0737, 0.0349 | 0.1429 | 0.4286 | 0.0191 |
| 0 | ears | -2.236 | -3.293 | 0.786 | 0.2001, 0.0801, 0.0419 | 0.1429 | 0.4286 | 0.0187 |
| 0 | neck | -2.029 | -3.562 | 0.743 | 0.1744, 0.0704, 0.0334 | 0.1429 | 0.4151 | 0.0190 |
| 1 | forehead | -3.678 | -3.467 | 0.741 | 0.3553, 0.1841, 0.1325 | 0.5827 | 0.4221 | 0.0225 |
| 1 | glabella | -3.682 | -3.432 | 0.741 | 0.3539, 0.1820, 0.1315 | 0.8901 | 0.4445 | 0.0279 |
| 1 | orbital | -3.553 | -3.318 | 0.519 | 0.3183, 0.1674, 0.1211 | 0.1728 | 0.2195 | 0.0281 |
| 1 | bridge | -3.703 | -3.398 | 0.680 | 0.3474, 0.1806, 0.1315 | 0.7301 | 0.7035 | 0.0240 |
| 1 | tip | -3.889 | -3.109 | 0.733 | 0.3488, 0.1691, 0.1298 | 0.8578 | 0.9034 | 0.0282 |
| 1 | ala | -3.924 | -3.062 | 0.732 | 0.3477, 0.1672, 0.1295 | 0.8667 | 0.9152 | 0.0295 |
| 1 | cheek | -3.912 | -3.371 | 0.750 | 0.3659, 0.1883, 0.1411 | 0.1528 | 0.5341 | 0.0200 |
| 1 | inner_cheek | -3.891 | -3.309 | 0.735 | 0.3597, 0.1829, 0.1375 | 0.3981 | 0.6826 | 0.0263 |
| 1 | temple | -3.738 | -3.439 | 0.745 | 0.3584, 0.1853, 0.1349 | 0.1811 | 0.2928 | 0.0169 |
| 1 | upper | -3.900 | -2.489 | 0.697 | 0.3054, 0.1304, 0.1085 | 0.3615 | 0.2378 | 0.0246 |
| 1 | lower | -4.027 | -2.404 | 0.720 | 0.3084, 0.1286, 0.1095 | 0.3481 | 0.2293 | 0.0225 |
| 1 | chin | -3.727 | -3.504 | 0.746 | 0.3607, 0.1891, 0.1366 | 0.1429 | 0.4354 | 0.0183 |
| 1 | ears | -3.904 | -3.172 | 0.789 | 0.3603, 0.1742, 0.1329 | 0.1429 | 0.4286 | 0.0178 |
| 1 | neck | -3.684 | -3.445 | 0.746 | 0.3552, 0.1830, 0.1321 | 0.1429 | 0.4158 | 0.0218 |

The comparison below uses p10 / p50 / p90. Nobody's 96² grid is restricted to pr > 0.5. Loft covers the whole padded atlas. Subject 1 has a narrower regional range than the source, particularly away from visible skin. Atom magnitudes are before the 0.42 relief multiplier.

| Data | ln mel | ln blood | Crease magnitude mm | Absolute Δln mel | Absolute Δln blood |
|---|---|---|---|---|---|
| Nobody | -3.9634 / -3.2175 / -2.6207 | -3.6309 / -3.2116 / -2.7923 | 0.0162 / 0.0360 / 0.0714 | 0.0431 / 0.1527 / 0.6158 | 0.0129 / 0.0730 / 0.3079 |
| 0 | -2.1066 / -2.0631 / -2.0196 | -3.6008 / -3.5585 / -3.4738 | 0.0115 / 0.0229 / 0.0507 | 0.0121 / 0.0462 / 0.1669 | 0.0000 / 0.0154 / 0.0924 |
| 1 | -3.8106 / -3.6966 / -3.6656 | -3.4640 / -3.4407 / -3.3711 | 0.0145 / 0.0322 / 0.0714 | 0.0108 / 0.0479 / 0.1916 | 0.0000 / 0.0239 / 0.1078 |

| Subject | Stream | Indices | Mean per tile | Nonempty mean | p95 | Max |
|---|---|---:|---:|---:|---:|---:|
| 0 | crease | 39,837 | 9.726 | 12.032 | 20.0 | 42 |
| 0 | spot | 25,380 | 6.196 | 7.880 | 15.0 | 30 |
| 0 | combined | 65,217 | 15.922 | 19.602 | 33.0 | 60 |
| 1 | crease | 39,647 | 9.679 | 11.899 | 22.0 | 54 |
| 1 | spot | 25,412 | 6.204 | 7.867 | 15.0 | 27 |
| 1 | combined | 65,059 | 15.884 | 19.473 | 33.0 | 71 |

Each of the two streams has 131,072 index slots per subject. Indices are local and sorted by atom ID within a tile. The 4096 four-word headers start at subject × 278528. Their offsets are relative to subject base + 16384 and + 147456. Every end offset passed the bound check. The upper tail includes overlapping eye, lip and forehead lines. Both tables have 8192 active entries per subject.

| File | Rows | Bytes | SHA-256 |
|---|---:|---:|---|
| OgrenciGrid.bin | 73,728 | 1,179,648 | `4c1284510c48c5f2a9c6275c06330373f176cc450dace3e827a829b58e162443` |
| OgrenciCreases.bin | 32,768 | 524,288 | `c6aa657f6688d9df86ae48e64abba62133552a36efad17d634c92e2d75091fd4` |
| OgrenciSpots.bin | 32,768 | 524,288 | `141e7441e0a78c532da09bb4c32830a5c297e30ddca00b482500194decfba028` |
| OgrenciTileBin.bin | 557,056 | 2,228,224 | `4e1e9e798f63fd21b98b9f6cfdc6c40dd9b898a58b1a47f754dcebe33c8030c8` |
| OgrenciCompact_s0.bin | — | 278,748 | `4a89ce61de5a4a1ed786dcdf376c127f6b7af1982219ed754e1e7764b72eef26` |
| OgrenciCompact_s1.bin | — | 278,748 | `fd55a57425f9330b4e465d4372afe6ce16bf5781c04d67b093f57308e87b2740` |

## Verification receipts

The generator expanded both archives twice, deriving tile bins from decoded atoms. Reconstructed bytes matched every output table. A separate read-only comparison against Worker 1's FacetTier0 found exact agreement for all 105,972 GNM corner indices and UVs. All 46 groups loaded. The skin chart has 24,820 triangles. The other components use overlapping UVs and are shaded separately.

* Subject 0 had 0 nonfinite output components, 0 packed round-trip failures and maximum absolute slope error 3.792e-10 over 256 central differences. Maximum errors against exhaustive atom sums at 256 center and tile-edge probes were 0 for creases and 0 for spots.
* Subject 1 had 0 nonfinite output components, 0 packed round-trip failures and maximum absolute slope error 3.12e-10 over 256 central differences. Maximum errors against exhaustive atom sums at 256 center and tile-edge probes were 0 for creases and 0 for spots.

The CPU check of the WGSL f32 spectral coefficients against the independent double-precision formula covered 2,023 pigment and oxygen triples. Peak absolute linear RGB error was 1.9346e-07. Each 1024² CPU bake included binary16 rounding. Bilinear albedo and relief, plus nearest packed values, matched exactly at all 4,940 paired samples per subject along 76 exterior seam edges. The posterior boundary has a stationary detail-free guard band. The mouth opening is a chart boundary. The dark slit in the inspection sheet is outside the UV triangles.

The 2048² `tier2_uv_preview.webp` shows subject 0 above subject 1, albedo at left and unit tangent-space normals at right. Only the sheet flips rows for upright viewing. `tier2_registration.webp` magnifies the central chart 2× and visualizes slopes under a high-contrast grazing light. Both files use WebP quality 95.

```sh
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64" "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$HOME/.local/share/uv/tools/mflux/bin/python" -B -u out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py
target/lab/loft wgsl-check --forbid-holes --json out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl out/tier_pyramid_v1/tier2_tables/test_tier2_unpack.wgsl
```

The sandbox denied writing the global budget guard. The CPU run held the shared light slot using a read-only file descriptor and ran agent-build with its policy and budget records inside the Tier 2 directory. Loft reported `checked=2`, `failed=0`, `ok=true`, no required features, zero holes and no errors. The helper exposes no entry points. The harness imports the helper and exposes `bake_tier2_fs`.

| WGSL | ABI hash | Body hash |
|---|---|---|
| tier2_ogrenci.wgsl | `e048a9ce65953295ed2c83ad588ee63cc43675b089ae5e5db59503c1cf90e38b` | `be0398647b9c62a788963283fe9846cc6fcf91c773d57bfbdd9f2a42fa52f7f7` |
| test_tier2_unpack.wgsl | `036508dbdb685eb587d5868d0ab1de8d04cbd9f8a2d67d200c48635d9463cad1` | `31c6313e6a96f1a98e63821e12709e9e42d62e80553074915469ca6ab0c91d63` |

Worker 4's `tier_pyramid_compare.wgsl` passed the same read-only check at body hash `41c25fd293320bf0b37da218786b157bbf1cbaa7310e3cad88028a1ed79dc78c`, including both Tier 2 imports and nine entry points. No live GPU work was run. Metal appearance, timing and the integrated animated views remain with the orchestrator.

An independent readback audit enumerated all tiles in the bounding boxes of both the specified square and the four rotated support corners for all 32,768 atoms. All 130,267 required memberships were present, with no duplicates or out-of-bounds local IDs. The 0.0001 mm float guard added two crease memberships for subject 0 and seven for subject 1. Counts below are atom segments, including separately tapered segments along a single path.

| Subject | Forehead | Canthal | Under-eye + trough | Glabella | Nasolabial + marionette | Lip fissures | Neck bands | Other microstrokes | Vascular spots |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | 59 | 95 | 71 | 20 | 32 | 54 | 126 | 7,735 | 277 |
| 1 | 85 | 159 | 90 | 20 | 48 | 51 | 163 | 7,576 | 680 |

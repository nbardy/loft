# Tier 3B hair and the locked comparison scene

The scene is [tier_pyramid_compare.loft](../../out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft). Each invocation produces one 1024² plate. Put two invocations side by side, changing only `tier_mode`. Both use the same orthographic projection, key visibility, fill and rim directions, charcoal backdrop, exposure, vignette and linear ACES-style display curve. No Rust changes.

**Integration status** — Both WGSL checks and the offline Loft check passed with the real sibling files. I regenerated the groom and repeated the contact checks on Worker 1’s final smile export, MeshTier1 SHA-256 `0e32f29eaa3a64fc9e9b24681748ea5c32f898597bb221c3065053c34fe28051`. All three groom files remained byte-identical. No stubs. Live Metal images, repeat-frame agreement and timing remain with the orchestrator.

## Camera and controls

Loft reserves slots 0–2. All entries below read the x lane. Camera center and half-height are in head-local mm, +Y up and +Z forward. V = (−sin yaw, 0, cos yaw), and z = 0.5 − dot(P − center, V) / 640. Both projection and depth are shared by skin and hair.

| Slot | Param | Default | Domain |
|---|---|---:|---|
| 3 | closeup | 0 | 0 portrait, 1 eye and cheek, 2 hairline and brow |
| 4 | expr | 0 | 0–1 times the additive GNM smile delta |
| 5 | subject | 0 | 0 dark Elba, 1 mature fair |
| 6 | tier_mode | 1 | below 0.5 baseline, otherwise full |
| 7 | yaw | 17 | −55° to 55° |

| Crop | Center | Half-height | mm/px |
|---|---|---:|---:|
| 0 | 0, 278, 68 | 158 | 0.308594 |
| 1 | 32, 286, 118 | 44 | 0.085938 |
| 2 | 0, 326, 108 | 58 | 0.113281 |

Use separate `--set tier_mode=0` and `--set tier_mode=1` builds for a timing comparison. Loft resolves draw counts at stage 0. A default full build also supports the live baseline switch by clipping surplus vertices before any lookup. A baseline-specialized draw cannot grow to full resolution without re-specializing. Baseline uses generic GNM color, a simple glossy globe, and the same groom with flat pigment and no root fade, undercoat or SSS. The shared dirty bake still initializes on a cold baseline load. Baseline shading makes no Tier 2 texture reads.

## Groom and attachments

[build_tier3_hair.py](../../out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py) uses seeds 0x4A4B and 0x4A4C. The source positions from elba_warp and the GNM template agree in double precision. Both use the GNM exterior groups and face-varying UVs, without a V flip. Sampling is area weighted with one winner per small 3D cell. Skin, brow and beard density are evaluated on the same reference surface used to seed the roots. This keeps the hairline tint attached during the mature identity change. Final control points use the subject-specific Tier 1 sculpt and normals.

| Family | ID | Subject 0 | Subject 1 | Median arc mm, 0 / 1 | Grey count, 0 / 1 |
|---|---:|---:|---:|---|---|
| Scalp | 0 | 13,500 | 14,500 | 10.646 / 36.117 | 561 / 5,561 |
| Brow | 1 | 2,200 | 2,400 | 5.029 / 5.967 | 81 / 562 |
| Lash | 2 | 700 | 700 | 4.771 / 4.740 | 0 / 0 |
| Beard, mustache and stubble | 3 | 8,176 | 6,976 | 3.295 / 2.781 | 1,179 / 3,465 |
| **All active** | | **24,576** | **24,576** | | |

The short fade uses phase-correlated helical offsets with 4.55–6.89 radians of spin and a graded lift. The mature sweep uses common direction guides, clump convergence, a tangential curvature correction of −distance²/207 mm, two temple bays and short fringe fibers. Each eye has 218 upper and 132 lower lashes on forward-facing rows three and two quads out from the socket boundary respectively. The inner wetline faces back into the lid and cannot serve as the lash exit.

HairStrands is little-endian f32 with six Quads per strand. Rows 0–4 store absolute control points and radius, followed by melanin, grey, family, and root visibility. Radius is r₀(1 − 0.65 t^1.78) at t = 0, ¼, ½, ¾, 1. The largest observed tip-ratio error was 2.98e−8. Root radii span 0.05519–0.10977 mm on scalp and beard, 0.04555–0.06989 on brows and 0.03554–0.05478 on lashes. Minimum segment length was 0.05922 mm.

**Private attachment table** — The two shared binary layouts have no room for triangle references or smile deltas. HairBind is a scene-local Word table. Offset = 4 × ((2 × subject + tier) × 24576 + strand). The four u32 words are the three local mesh vertex indices and two barycentric weights packed as UNORM16 × 2, low word first. The first weight is 1 − u − v. Each shader root is A + (B − A)u + (C − A)v on the posed triangle. Each strand keeps its shape relative to that root. Rerun the builder after geometry changes. The source-only path prints a provisional-bake notice and needs the mesh export before it can produce live bindings.

| File | Rows | Bytes | SHA-256 |
|---|---:|---:|---|
| HairStrands.bin | 294,912 Quad | 4,718,592 | `03351b691598ebe1b5c489a6ee8857955ad8088488a8caf50c67e9ed48dacad6` |
| HairRootMap.bin | 131,072 Quad | 2,097,152 | `6a3bd33d403d795d32f404f5aedf327d20b2d980db6f812b4cff864901bc532b` |
| HairBind.bin | 393,216 Word | 1,572,864 | `289b06da2755a3ef336195cac1e00959c9fb6137cc15c4c3d2360d647d42faf5` |

### CPU contact proof

All 98,304 tier-specific bindings resolve to skin triangles. Maximum inter-tier UV discrepancy was 0.000109 texel at 256². The maximum Euclidean error between the stored full-resolution CP0 and the double-precision bound point was 0.00001681 mm. For each linearly deforming triangle the oriented area vector is quadratic in expression weight. All three Bernstein controls have positive dot product with the first fiber segment, after correcting 5 and 23 near-tangent exits respectively. The smallest projected outward step exceeded 0.03499 mm on both subjects. The lash clearance bound uses the closest point of each segment’s swept bounding box to the eye center, less the maximum globe radius and the full fiber root radius. It covers the whole smile interval.

| Subject | Tier | Max root plane error mm, neutral and smile | Min swept lash clearance mm | Max root travel mm |
|---|---:|---:|---:|---:|
| 0 | 0 | 0.00001510 | 1.4396 | 9.7562 |
| 0 | 1 | 0.00001521 | 1.5299 | 9.7418 |
| 1 | 0 | 0.00001518 | 1.3547 | 8.8010 |
| 1 | 1 | 0.00001513 | 1.4548 | 8.7516 |

### Root map

There are 56,590 skin texel centers per subject before padding by 1.5 texels. Let D(f,σ,g) = 1 − exp(−g Σ exp(−d²/(2σ²))) over the closest 36 roots of family f within 4σ, in mm. Let C be the graded scalp envelope, A = D(1,0.86,0.066), J = D(3,1.57,0.113), and S = (0.72 C + 0.28 D(0,2.7,0.29))(1 − 0.17 subject). Then the four channels are

* kok = 1 − (1 − D(0,1.55,0.42))(1 − A)(1 − D(3,0.84,0.25))
* tau = 1 − (1 − 0.88 S)(1 − 0.53 A)(1 − 0.46 J)
* scalp_tint_darkness = S
* stubble_mask = J

| Subject | Statistic across 65,536 texels | kok | tau | Scalp tint | Stubble |
|---|---|---:|---:|---:|---:|
| 0 | Mean | 0.19494 | 0.19724 | 0.20038 | 0.04328 |
| 0 | Peak | 0.97981 | 0.87888 | 0.99873 | 0.88257 |
| 0 | Above 0.01 | 21,517 | 22,241 | 16,114 | 6,007 |
| 1 | Mean | 0.19633 | 0.16142 | 0.16195 | 0.03865 |
| 1 | Peak | 0.97617 | 0.72948 | 0.82896 | 0.87338 |
| 1 | Above 0.01 | 21,164 | 21,896 | 15,880 | 5,858 |

Bilinear kok was positive under every scalp, brow and beard root. All 1,400 lash sites had zero atlas pigment. The eyelid gets strand coverage directly. Minimum tint over C > 0.89 was 0.8702 for 8,443 texels on subject 0 and 0.7259 for 7,779 texels on subject 1. These are coverage checks in the atlas. The final photographic transition still needs a live crop.

## Pass graph

All intermediate targets are 1024². KeyZ and Z are depth32f. All color targets use rgba16f. Counts below follow Loft's offline report and exclude fixed group 0. VS and FS columns count the authored storage tables each entry accesses. The largest stage uses four authored buffers plus Loft's two fixed storage slots.

| Pass | Trigger | Reads | Writes | VS | FS | Loft count | det | Shared B |
|---|---|---|---|---:|---:|---:|---|---:|
| bake_tier2 | dirty(subject) | OgrenciGrid, OgrenciCreases, OgrenciSpots, OgrenciTileBin | Tier2Albedo, Tier2Relief | 0 | 4 | 4 | true | 0 |
| key_depth | frame | MeshTier0, FacetTier0, MeshTier1, FacetTier1 | KeyZ | 4 | 0 | 4 | true | 0 |
| head_pass | frame | Both mesh/facet pairs, KeyZ, Tier2Albedo, Tier2Relief, CorneaCausticLUT, HairRootMap | Plate, SpecPlate, Z, zero HairAccum and HairTau | 4 | 2 | 6 | true | 0 |
| hair_pass | frame | HairStrands, HairBind, MeshTier0, MeshTier1, Z, KeyZ | HairAccum and HairTau additive | 4 | 0 | 4 | true | 0 |
| finish | frame | Plate, SpecPlate, Z, HairAccum, HairTau | Swapchain | 0 | 0 | 0 | true | 0 |

* Both geometry passes draw 105,972 or 423,888 vertices with backface culling. Explicit resource aliases preserve the table names through Naga's trailing digit rewrite. Hair draws 589,824 vertices, four segments × six vertices × 24,576, culling disabled. The first opaque depth-tested write clears the two hair attachments across the whole frame, including the background. Four rgba16f attachments cost 32 bytes per sample. This prevents stale additive contents on camera or subject changes.
* The imported Tier 2 unpack entry evaluates the four expanded arrays derived from each subject's 278,748-byte compact archive. The GPU consumes the expanded arrays. It decodes each packed oil/dome lane before bilinear filtering. The skin shader uses the rest-space metric, rotates the tangent frame on smile, and subtracts Tier 2 relief slopes from the signed Tier 3 dome slopes. Eye axes match the Tier 1 manifest and use 12.6/16.223 position scaling plus mirrored right-eye X. The eight-corner LUT lookup clamps the low index to (62,62,14).
* Nobody's `src/kil/kil.wgsl` supplies the absorption coefficients, η = 1.55, cuticle tilt 0.0436 rad, longitudinal variance ratios 1 : ¼ : 4, logistic azimuthal distribution, grey core and chromatic self-shadow. The binding-free MIT-attributed port uses a Gaussian approximation for the longitudinal term and broadens unresolved TT/TRT. R is the primary reflection, TT crosses the fiber, TRT adds an internal reflection. Alpha integrates the physically tapered cross section, segment interval and smooth root/tip windows without derivatives.
* K=3 is a **front-weighted approximation**. It does not allocate three sorted fragments. With d the nonnegative distance in front of skin in mm, w = 2^(15d/(d+12) − 7). The silhouette uses a common head-relative depth reference. HairAccum sums αw × (RGB,1). HairTau sums (−ln(1−α), α, α², αY) with Y linear luminance. For effective count n = (Σα)² / max(Σα²,1e−6), front transmission is exp(−Στ × min(1,3/max(1,n))) and total transmission is exp(−Στ). Tail color retains the front hue with bounded mean-luminance correction. All layers contribute extinction. No atomic writes or shared memory.
* Finish uses Worker 3's four Burley band masses at 0, 0.45, 1.2 and 3.5 mm. Eight opposing samples on each noncentral ring reject tissue changes, discontinuous Z and hair opacity steps. Plate.w = 0 bypasses diffusion for globe, oral components and dense undercoat. SpecPlate returns once after renormalization, followed by the hair resolve and photographic curve. The Swapchain handles display transfer.

## Reproduction and verification

Run from the Loft root after all geometry exports exist.

```sh
dir=out/tier_pyramid_v1/tier3_hair_and_scene
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64" "$HOME/.local/share/uv/tools/mflux/bin/python" -B -u "$dir/build_tier3_hair.py"
target/lab/loft wgsl-check --forbid-holes --json "$dir/tier3_hair_k3.wgsl"
target/lab/loft wgsl-check --forbid-holes --json "$dir/tier_pyramid_compare.wgsl"
target/lab/loft check --offline --json "$dir/tier_pyramid_compare.loft"
```

| Check | Result |
|---|---|
| CPU bake | Both subjects and both tiers passed. All values finite and all strands active. |
| Hair WGSL | 1 checked, 0 failed, no required features, pure module, body SHA-256 `3a162f920cf67a0af6a89221c33b6d8c2577d11bfa0a38da72ccae7898cb5ed7` |
| Comparison WGSL | 1 checked, 0 failed, 9 entry points, no required features, body SHA-256 `41c25fd293320bf0b37da218786b157bbf1cbaa7310e3cad88028a1ed79dc78c` |
| Offline scene | OK, no diagnostics, 5 modules, 5/5 det, 6 maximum storage, 0 B workgroup, 8.79 MiB largest binding, 32.3 MiB tables |
| Additional offline overrides | Passed fair smile baseline eye at yaw −55 and full hairline at yaw +55 |

The offline spatial report has no authored mesh kinds. Its generic camera does not describe this WGSL camera. A separate CPU projection check found at least 15.93 mm and 10.05 mm of portrait headroom above the two grooms across both mesh tiers and smile endpoints. No GPU execution occurred. The M4 hair budget of 1.2 ms and rendered appearance remain unmeasured.

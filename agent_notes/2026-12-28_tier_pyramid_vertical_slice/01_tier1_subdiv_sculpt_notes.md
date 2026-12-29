# Tier 0 and Tier 1 geometry

## Locked anchors for Workers 2–4

Use head-local mm, +X anatomical left, +Y up and +Z forward. The eye centers are the GNM rotation joints, carried rigidly with each orbital patch. The same centers work at both tiers and throughout the smile. The scalar radius is the average exterior equatorial distance to these centers. The corneal apex projects farther forward.

| Subject | left_eye_center_mm | right_eye_center_mm | eye_radius_mm |
| --- | --- | --- | --- |
| 0 | 31.97902354, 301.70668184, 95.31430021 | -32.00736318, 301.65409704, 95.39706297 | 14.60052828 |
| 1 | 33.07902354, 300.85668184, 94.11430021 | -33.10736318, 300.80409704, 94.19706297 | 14.60052787 |

| Subject | iris_forward_dir left | iris_forward_dir right | Apex L, R at Tier 0 mm | Apex L, R at Tier 1 mm |
| --- | --- | --- | --- | --- |
| 0 | 0.001097972, -0.006636340, 0.999977376 | -0.002316990, -0.006847576, 0.999973871 | 16.222851, 16.223075 | 16.131467, 16.131480 |
| 1 | 0.001097973, -0.006636292, 0.999977377 | -0.002316988, -0.006847544, 0.999973871 | 16.222847, 16.223071 | 16.131470, 16.131475 |

The gaze axis joins joint and iris centroid. Subtract the center, rotate into the eye frame and scale local P by 12.6 / 16.223 for Worker 3’s nominal optics. The manifest supplies per-tier apices for tighter registration. Normalize directions separately. Bind lashes to the final facets and drive attachments with the interpolated expression delta.

## Final integration check

MeshTier1 SHA-256 is `0e32f29eaa3a64fc9e9b24681748ea5c32f898597bb221c3065053c34fe28051`. The earlier `666503ea…` bake used the unrounded Subject 1 PCA smile as its subdivision input. The final table uses the serialized Tier 0 controls, changing displacement by at most 0.00000107 mm. Neutral mesh geometry and the groom binding are unchanged. Both subjects’ Tier 1 smile deltas now reproduce exactly as f32 from the stored Tier 0 values.

The final readback rechecked the six hashes and sizes, zero padding, both UV ranges, all 16 labels, and winding against independently accumulated normals at expression 0, 0.25, 0.5, 0.75 and 1. Both compact files decoded within the errors below. Across the 49,152 Tier 1 strand roots, the worst distance between CP0 and the stored barycentric binding was 0.00001681 mm. All 98,304 tier-specific roots had positive outward first segments for all three quadratic area controls, with minimum projected step above 0.03499 mm. Tier 0 uses its own bound root and the strand shape relative to Tier 1 CP0.

## Binary handoff

All tables live in `out/tier_pyramid_v1/tier1_geom/`. Each runtime row contains four little-endian f32 values. Subject offsets are 71,284 and 288,000 rows respectively. Use the same facets for both subjects. Mesh rows store position and region, normal and visibility, additive smile and signed strain, tangent and handedness. Reconstruct B as sign × cross(N,T). Read regions as categorical at vertices. Use raw GNM UVs with no V flip.

| Table | Quad rows | Bytes |
| --- | ---: | ---: |
| `MeshTier0.bin` | 142,568 | 2,281,088 |
| `FacetTier0.bin` | 105,972 | 1,695,552 |
| `MeshTier1.bin` | 576,000 | 9,216,000 |
| `FacetTier1.bin` | 423,888 | 6,782,208 |
| `Tier1SculptDelta_s0.bin` | int8 triples | 149,253 |
| `Tier1SculptDelta_s1.bin` | int8 triples | 149,253 |

| Tier | Unique vertices | Padding per subject | Quads | Triangles | Vertex–UV pairs |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 17,821 | 0 | 17,662 | 35,324 | 18,437 |
| 1 | 70,956 | 1,044 | 70,648 | 141,296 | 72,188 |

The first 17,821 samples retain GNM vertex IDs. Then come the 35,473 lexicographically sorted undirected edge points and the 17,662 face centers in source order. The 298 boundary edges use midpoint splits and the open cubic rule (6P+A+B)/8 at old vertices. Interior vertices use (F+2R+(n−3)P)/n with F the mean incident face center and R the mean edge midpoint. Interior edge points average both endpoints and both adjacent face centers. Child corners are old point, next edge, center, previous edge. The two triangle passes use (0,1,2) and (2,3,0). All 46 group fields, component masks, region one-hot weights and smile displacements use the same stencil. Regions use the largest interpolated weight. Enamel takes precedence where source gums and teeth overlap. A mandibular boundary separates the neck where GNM has no neck group.

## Neutral bounds and contact checks

| Subject / tier | All active vertices, mm | Skin above Y = 178 mm |
| --- | --- | --- |
| 0 / 0 | (-133.7194, 65.5618, -93.3469) to (133.5813, 407.9999, 153.3858) | (-91.5273, 178.0272, -80.7278) to (91.6463, 407.9999, 153.3858) |
| 0 / 1 | (-133.7081, 65.5967, -93.3093) to (133.5729, 407.9262, 153.5086) | (-92.2911, 178.0131, -80.6236) to (92.3814, 407.9262, 153.5086) |
| 1 / 0 | (-132.9629, 65.5618, -93.2557) to (132.8647, 409.4395, 152.9563) | (-90.7106, 178.0055, -77.8175) to (90.9840, 409.4395, 152.9563) |
| 1 / 1 | (-132.9184, 65.5967, -93.2024) to (132.8243, 409.3668, 153.3524) | (-91.6865, 178.0128, -77.7092) to (91.9175, 409.3668, 153.3524) |

| Subject / tier | Before closure min, max mm | Final min, max mm | Neutral center mm | Smile center mm | Minimum eye clearance L, R mm |
| --- | --- | --- | --- | --- | --- |
| 0 / 0 | 0.029618, 0.715390 | 0.028623, 0.064350 | 0.045326 | 8.490265 | 0.236887, 0.257411 |
| 0 / 1 | 0.091010, 0.289779 | 0.042445, 0.100487 | 0.044963 | 8.631483 | 0.139357, 0.204195 |
| 1 / 0 | 0.029618, 0.715390 | 0.032028, 0.065818 | 0.045326 | 3.403177 | 0.525470, 0.538946 |
| 1 / 1 | 0.091010, 0.289779 | 0.042445, 0.109676 | 0.044963 | 3.880718 | 0.369045, 0.481001 |

The mouth gap is the frontal Y separation of upper and lower triangle-edge envelopes at 441 positions across X = −22 to +22 mm. The closure distributes half the excess gap onto each lip with weights 1, 1, 0.74, 0.42 and 0.14 from the wet rail outward. Repeat on the refined mesh because smoothing rounds the contact. Subject 1 has an additional 0.056 mm per-side corner clearance. The oral arch roots and tongue fit inside the expanded rear mouth bag. The builder fairs the gingival seams and opens a folded frenulum on the underside of the source tongue.

The hidden GNM socket caps originally crossed the globes. The two exterior rings stay in place. The hidden cap uses a harmonic disk mapped around the back of each eye. Each skin triangle has a separating plane against the entire stationary globe for both animation endpoints, which bounds every linear blend. Reported eye clearance is the conservative minimum plane separation. Swept bounding boxes and separating-axis interval tests returned zero unresolved pairs between skin, both arches and tongue, and between nonadjacent upper and lower lip triangles.

## Orientation and surface attributes

| Subject / tier | Min endpoint area mm² | Min projected area / rest | Max unit error | Max abs N·T | Visibility range | Strain range |
| --- | --- | --- | --- | --- | --- | --- |
| 0 / 0 | 0.00765186 | 0.139556 | 4.65e-08 | 7.90e-08 | 0.1440, 1.0000 | -0.9999, 0.9379 |
| 0 / 1 | 0.00366313 | 0.252289 | 4.69e-08 | 7.54e-08 | 0.0373, 1.0000 | -0.9997, 0.9943 |
| 1 / 0 | 0.00696294 | 0.154158 | 4.57e-08 | 7.20e-08 | 0.1440, 1.0000 | -0.9949, 0.8749 |
| 1 / 1 | 0.00357573 | 0.506644 | 4.76e-08 | 7.67e-08 | 0.0373, 1.0000 | -0.9786, 0.8842 |

All four meshes passed. There were zero nonfinite coordinates or attributes, degenerate triangles, internal edges wound in the same direction, face normals opposing their mean vertex normal, orientation reversals relative to the seated cage or pure subdivision, or flips during the smile. For each triangle the projected moving area is a quadratic in expression weight. The builder checks both endpoints and its interior minimum. The seated cage reference includes the hidden socket and oral corrections. Each file was reread and compared byte-for-byte. The manifest includes input and output SHA-256 values.

Unit normals use summed oriented area vectors. Tangents use the area-weighted UV derivative direction projected off N, with handedness from the V derivative. Each seam keeps both corner UVs. The one-frame-per-vertex ABI uses the largest incident UV chart for the tangent. For stretch eigenvalues λmin, λmax, strain is tanh of 5.5 times the area-weighted mean of 0.70 log λmin + 0.30 log λmax. Negative means compression. Visibility is exp(−1.42 Σ F) over 80 local disk samples with two facing cosines, finite solid angle A/(πd²+A), 9 mm Gaussian falloff and an additional 0.63 × 2.8 mm Gaussian in Tier 1.

## UV bounds per anatomical region

These are extrema over facet corners carrying each label. Several islands may share a bounding rectangle. Do not use it as an island mask. UV midpoints and face centers are evaluated independently per parent quad.

| ID | Region | Tier 0 min to max | Tier 1 min to max |
| --- | --- | --- | --- |
| 0 | skin_general | (0.010390, 0.440000) to (0.989600, 0.969220) | (0.010390, 0.437895) to (0.989600, 0.969220) |
| 1 | upper_lip | (0.452790, 0.470600) to (0.990520, 0.936470) | (0.452790, 0.469870) to (0.990520, 0.937895) |
| 2 | lower_lip | (0.452870, 0.457520) to (0.963150, 0.933100) | (0.452870, 0.457520) to (0.963150, 0.934682) |
| 3 | left_eye_globe | (0.011623, 0.012828) to (0.988705, 0.988491) | (0.011623, 0.012828) to (0.988705, 0.988491) |
| 4 | right_eye_globe | (0.011623, 0.012828) to (0.988705, 0.988491) | (0.011623, 0.012828) to (0.988705, 0.988491) |
| 5 | teeth | (0.004900, 0.007200) to (0.982530, 0.998000) | (0.004900, 0.007200) to (0.982530, 0.998000) |
| 6 | gums | (0.007200, 0.007200) to (0.979700, 0.980940) | (0.007200, 0.007200) to (0.979700, 0.980940) |
| 7 | tongue | (0.011670, 0.010830) to (0.988320, 0.606580) | (0.011670, 0.010830) to (0.988320, 0.606580) |
| 8 | ears | (0.145450, 0.510490) to (0.854540, 0.690850) | (0.145450, 0.510490) to (0.854540, 0.690850) |
| 9 | mouth_sock | (0.869030, 0.917030) to (0.989800, 0.988930) | (0.869030, 0.917030) to (0.989800, 0.988930) |
| 10 | eyelids_orbital | (0.375650, 0.581230) to (0.624340, 0.666370) | (0.373395, 0.577460) to (0.626595, 0.668460) |
| 11 | nose | (0.444650, 0.506270) to (0.555340, 0.635480) | (0.443020, 0.506270) to (0.556970, 0.637595) |
| 12 | forehead_brow | (0.300720, 0.638570) to (0.699270, 0.763560) | (0.300720, 0.635845) to (0.699270, 0.763560) |
| 13 | cheek_zygomatic | (0.240550, 0.362230) to (0.759440, 0.642200) | (0.240550, 0.359347) to (0.759440, 0.642200) |
| 14 | chin_jaw | (0.426110, 0.344690) to (0.573880, 0.448880) | (0.426110, 0.340675) to (0.573880, 0.448880) |
| 15 | neck | (0.010750, 0.042730) to (0.989240, 0.536230) | (0.010750, 0.042730) to (0.989240, 0.536230) |

## Identity and sculpt

Subject 0 uses vertices_mm. The exported template in metres already includes the fitted identity and sculpt. The original exporter in red_contour_sculpt.py and rig_checks.py writes smile_mm as an additive displacement. Absolute smile equals vertices_mm + smile_mm. MeshTier0 row 2.xyz matches all stored f32 displacement values exactly. A second subtraction would collapse the stationary globes. Subject 1 uses −0.48 times the fitted head coefficients plus twelve independent adjustments, then brow, bridge, alar, malar, chin, jowl, submental and lip shaping with rigid orbital and oral contacts. The GNM archive has no named smile channel. With B the first 350 expression modes in mm and d the stored smile, solve (B Bᵀ + 4I)c = B d and use 0.94 Bᵀc. Both coefficient vectors are in the manifest.

The layered normal displacement and in-plane offsets follow the approach in Nobody’s src/kafes/hedef.ts. The strokes, measurements, GNM paths, and displacement tables were authored here. The helix, scapha, bifurcated antihelix, concha, tragus, antitragus and lobule use shortest paths along the refined ear. The rest-space fields add upper and lower lid folds, tear troughs, three lateral canthal rays, paired glabellar channels, forehead arcs, nasal and cheek planes, nasolabial shelf, paired philtral columns, Cupid’s bow, lip rolls, the mandibular angle, SCM and platysma. The jaw and neck blend smoothly below 1.4 mm. No sculpt displacement is applied to eyes, teeth, gums or tongue.

| Peak displacement from pure one-step CC, mm | Subject 0 | Subject 1 |
| --- | ---: | ---: |
| skin_general | 1.00537 | 1.00521 |
| upper_lip | 0.93325 | 0.92957 |
| lower_lip | 0.72196 | 0.56101 |
| ears | 1.56001 | 1.56001 |
| eyelids_orbital | 0.66119 | 0.94081 |
| nose | 0.73967 | 1.05953 |
| forehead_brow | 1.10675 | 1.29575 |
| cheek_zygomatic | 0.90210 | 1.16732 |
| chin_jaw | 0.90957 | 0.65969 |
| neck | 1.38665 | 1.38494 |

## Compact reconstruction

Each file holds one signed int8 triple per skin vertex in increasing Tier 1 ID order, with no header or padding. Recompute the pure one-step controls from the stored Tier 0 f32 mesh. For a valence n refined vertex, evaluate the limit as (n²P + 4Σ edge neighbors + Σ opposite quad vertices)/(n(n+5)), or (4P+A+B)/6 at a boundary. Build the unit N,T,B frame there with the same corner UVs. Add the decoded components times the three steps below in that frame. Keep the pure one-step controls for non-skin inserts. Reconstruction errors are Euclidean distances after decoding the actual bytes.

| Subject | N, T, B step mm | Bytes | All-vertex RMSE mm | Skin RMSE mm | Worst mm |
| --- | --- | ---: | ---: | ---: | ---: |
| 0 | 0.0128269757, 0.0047344375, 0.0052396036 | 149,253 | 0.00354310 | 0.00423133 | 0.00722304 |
| 1 | 0.0128004655, 0.0047344355, 0.0052396259 | 149,253 | 0.00352601 | 0.00421092 | 0.00720709 |

## Reproduction

Run from the Loft root with one CPU core in the light slot. No WGSL or Rust was changed. Live camera inspection and timing belong to the orchestrator.

```sh
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64" "$HOME/.local/bin/agent-build" --light --cpu-cores 1 "$HOME/.local/share/uv/tools/mflux/bin/python" -B -u out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py
```

This worker used the shared slot.light lock through a read-only handle and an in-directory agent-build ledger because the workspace sandbox denies writes to the global budget file. The memory floor and one-core limit remained active.

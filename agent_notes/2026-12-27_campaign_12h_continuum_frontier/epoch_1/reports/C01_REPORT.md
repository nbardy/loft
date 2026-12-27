# C01 · Rooted fractures and compression folds

**27 of 27 CPU and offline checks passed.** The same operator produced one connected graph on each brittle carrier and compression-aligned folds on the loaded B1 face. Metal playback, temporal contacts and performance remain open for C02.

[Full proof plate](c01_stress_fracture_proof.webp) · [Metrics and hashes](metrics_c01.json) · [Derivation and fixtures](METHODS.md) · [WGSL](c01_stress_field.wgsl)

![Matched CPU clay views, reconstructed baselines, measured fields and zero-load controls](c01_proof_preview.webp)

## Results

| Carrier | Rooted length | Packed crack error¹ | Fold error² | Seam jumps / probes |
|---|---:|---:|---:|---:|
| Twisted cylinder | 100% | 0.013° | 0.41° | 0 / 1,088 |
| Three-ended fork | 100% | 0.017° | 1.18° | 0 / 5,423 |
| Cave Troll, 43,580 vertices | 100% | 0.012° | 0.75° | 0 / 11,798 |
| Mordor Orc, 43,580 vertices | No fractures | — | 3.24° | 0 / 11,798 |

¹ Length-weighted median to the major stress axis, including transverse branches. The independent reader rebuilds 3D stress tensors from the packed tables. Each graph remains one component at float32 precision with zero collapsed segments.  
² Compression-weighted median error of the solved phase gradient against the minor strain axis.

* **Troll.** All 34,265 mm of traced length joins the root across 28,226 segments and 2,662 T nodes. Median junction angle is 90°. The 3.2× prescribed pitch transition measured **3.19×** across completed bridges, 30.67 mm on the shoulder and 9.62 mm on the face. Rest-anchor round-trip error was at most 1.17 × 10⁻¹² mm. The pose stretches the surface physically. UV layout adds no stretch.
* **Fork.** The mesh has three boundary loops and Euler characteristic −1. One graph reaches all three ends. The principal-axis change after hinge transport was 0.39° median, 1.63° p95 and 35.07° maximum across 9,644 junction edges.
* **Mordor.** Over 600 matched compression profiles per region, median brow relief rose from 0.106 to **1.337 mm** (12.59×), and cheek relief from 0.069 to **1.222 mm** (17.73×). The reference is a ruled, slope-derived M12 reconstruction. The Voronoi control likewise reconstructs the old failure. These are CPU material studies.
* **Contact.** Zero exterior intersections or face flips, including the 270,408-triangle refinement using decoded relief. The whole B1 asset contains 1,608 pre-existing internal face pairs. All remained unchanged and none involved a moved face. The audit covers nonincident endpoint triangles.
* **Controls.** All four replays reproduced the same graph SHA-256 and phase bits. Identity returned exactly zero strain, stress, growth, amplitude and added height. The affine strain error was 1.39 × 10⁻¹⁶. All 30,107 paired seam probes agreed both on scalar traces and on the winning packed segment.

## C02 handoff

Run `./reproduce.sh` here for the one-core CPU bake, replay, readback, both offline checks and the WebP plate. [The verifier](verify_c01_manifolds.py) uses B1 snapshots in `inputs/` and the shared GNM model. The archived expression binary disappeared during the run. [Recovery](recover_pose.py) reproduced its exact B1 SHA-256. The load cases use a prescribed neck turn and a protected 0.48× GNM snarl on the existing sculpts.

| File in `tables/` | Contract |
|---|---|
| `c01_carrier_semantic_*.bin` | Neon #2 layout, three little-endian vec4u rows per vertex. Rest **mm**, half thickness/reach, octahedral polar tangent, normalized material fields, contact and rigid flags, float32 phase in word 10. Unused recipe, optical and optional chart channels are neutral. |
| `c01_dynamic_surface_*.bin` | Two vec4f rows per vertex. Posed unit normal and neutral AO, then E₁₁, E₁₂, E₂₂ and area Jacobian. |
| `c01_index_*.bin` | One vec4u array. Face row xy holds absolute u32 offsets [begin, end) into the same array. Each reference addresses two vec4f rows containing rest endpoints, radius and order. Use B1 face order. |
| `c01_graph_*.npz` | Rest face IDs, barycentric endpoint pairs, shared nodes, order, width, path owners and parents. Also contains per-vertex pitch, wavelength, shortening and compression axis. |
| `proof_*.npz` | CPU evidence with rest and posed positions, triangles, fields, segments and controls. |

Call `c01_sample` per vertex. Interpolate amplitude and unwrapped phase before `c01_fold`. Query `c01_cleft` with the triangle ID, interpolated rest position and opening. Keep graph anchors fixed when animating. The shader updates amplitude and aperture from supplied strain. Changes to the global phase direction or graph require a new CPU solve. Pose-specific reach limits require rechecking on other poses.

[WGSL validation](wgsl_check.json) and [offline linking](offline_check.json) passed with zero domain tokens, deterministic passes, five storage buffers at peak and no workgroup memory. The [link harness](c01_offline.loft) exercises the real Troll tables. Each B1 carrier uses 2,091,840 bytes for semantics and 1,394,560 bytes for dynamics. The additional Troll index uses 4,535,296 bytes, with 23 candidates at p95 and 202 maximum. The maximum CPU-emulated amplitude error was 0.00267 mm. No GPU render or profile ran.

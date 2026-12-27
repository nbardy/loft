# M07 · One section, six materials

[Proof plate](m07_section_transfer_proof.webp) · [Measurements](metrics_m07.json) · [Main](m07_section_transfer.loft) · [Section query](stdlib/continuum/section.wgsl) · [Fixture ranges](fixture_ranges.json)

**Six sampled geometry passes. Apple M4 Metal p95, device equivalence and blind preference remain open.** One 1024² specimen runs per frame. The plate uses CPU replay of the same Naga translation for all six. No GPU work ran.

| Specimen and load | Physical evidence | Changed cut rays vs rival / 960 |
|---|---|---:|
| 0 · Smile | Eight consecutive upper stations at ≥0.536 mm reversal and ≥0.427 mm free air. Zero tail reversals. M02 thickness, gap and endpoint discrepancy ≤0.000008 mm. All seven neutral air paths open. | 164 |
| 1 · Flex | 3 mm roll radius at knots, ≤0.0145 mm chord sag. At each load 32/32 rays see roll, air, pleat. Zero sky leaks. | 355 |
| 2 · Growth | Twelve strictly rising paths split 7 + 5. Loaded channels 2.03–2.37 mm across. 32/32 floor hits at each load. The curl was first blocker on 251 of 605 cambium samples under the 90° key. | 181 |
| 3 · Recession | Loaded projection 2.42–2.54 mm. At all three loads 32 consecutive probes saw the underside and free air. The cap blocked the 90° key and cleared the 270° key on all 32. | 342 |
| 4 · Gather | Measured 3.989–3.999% extra arc at 6 mm pitch. Pin error <0.00032 mm. No through hits. Removing just the turned portion lit 126 of 576 visible receiver samples at 90°. The line has 36 shadow transitions. | 296 |
| 5 · Hinge | 0/65,065 open core rays seated, 26.17% at 45°, 91.71% at 90°. Separating discs give ≥0.669 mm between adjacent blade envelopes through travel. All 33 angular tests agreed within 0.000055 mm. | 667 |

The weakest visual evidence is the cheek. M02's carrier joins are visible in clay. At 76° the sampled cheek and intake front depths tied their hidden-wall controls at stride 8. The cross-sections distinguish them. In full-resolution off/on clay, the 0° key gave zero cheek pixels and one cloth pixel above a 0.01 intensity change. The 90°/270° pair gave 10,568/8,529 and 81,339/84,535 respectively. A visual win over the rivals is unproven.

## What is shared

The sole selector read indexes a six-row directory. It selects no code, material branch or visibility result. Each record contains a carrier, transported signed profiles, partner and owner IDs, finish coefficients, mounting transform and conservative hierarchies. D03's full hosts use 250 mm per model unit, including poses and bounds. The intake keeps both banks and six journal axes, replacing rectangular stock with radial returns. Its fixed mounting aligns the duct with the adverse view and rolls it 14°. The cheek uses M02's archived carrier for parity only.

D03 supplied the analytic solids, M02 the ruled-edge intersection and cheek controls, and K01 the backed joint design. M07 generalizes the station axis, closes concave ends by polygon winding, and unions simultaneous crossings before exposing the next air interval. The same posed atlas serves every eye and directional key ray. Angular bins enclose the whole rotation arc via a midpoint chord bound. The 3,019,520 B input includes a 96 B directory. The active atlas uses 202,400 B of 33,756,832 B in transient tables.

- [WGSL](wgsl_check.json) and [offline Loft](loft_check.json) passed with four deterministic passes, four storage buffers at peak including live parameters, 0 B shared memory and zero subject-token matches.
- Combined WGSL SHA-256 `7571b603863fff16e43e35b8820c6c7b8c913df8211152034e5deb73da7329c9` covers the library, LF and caller. One Naga MSL translation, SHA-256 `3996c70e6aeba3b89e6befaf148597fa2acb5097bb402a842afb813324eefb2d`, ran through Clang vector intrinsics. The Metal script checks Loft's ordered list of compiled pass hashes across all 36 profiles.
- At loads 0, 0.5 and 1, 32 fixed registrations per fixture in both directions gave 6,572 endpoints on 1,152 rays. [Independent binary64 tests](oracle.py) solve for station fraction and classify interval midpoints by winding. Zero owner, count, first-hit or outward-normal failures. Worst endpoint error 0.000053 mm. Coincident carrier ends choose the lower owner. This comparison concerns separated crossings, with a 0.00012 mm coincidence tolerance in WGSL.
- The plate uses load 1 except for the 45° intake. Beauty and both clay arms use a 180 mm gate at yaw 76°, elevation −10°. The clay sweep covers 0/180° and 90/270° at 20° elevation with raw geometric Lambert and 0.12 fill. All 48 clay frames at plate loads and 18 beauty frames at three loads ran at 1024². The additional clay motion and repeat checks sample every eighth pixel per axis. Depth diagnostics sample every sixteenth. Each cut samples a separate plane at equal axis scales. Gold marks boundaries on the solid side. The recorded poses, plane axes, rakes, controls and replay hashes are in the metrics.

## Replay

Run from the workspace root. The offline verifier rebuilds from the read-only predecessors, checks both sources and scores the floats before WebP encoding.

```bash
M=out/campaign_12h_continuum_frontier/epoch_4/M07_section_transfer
bash "$M/cpu.sh" -u verify.py
target/lab/loft wgsl-check --forbid-holes --json "$M/m07_section_transfer.wgsl"
target/lab/loft check --offline --json "$M/m07_section_transfer.loft"
```

`meso_on` selects 0 for macro, 0.5 for the filled or unturned control, 1 for full geometry. Channels 0–5 give beauty, clay, two descending signed-mm intervals, finish normal, geometric normal and key visibility. Lit.w carries the blocker on channel 5. The diagnostic uses −2048 for a missing endpoint and −2049 for a failed interval. Only yaw 181 starts the H05 five-second camera, key and load cycle.

For D05 and W03, import the [unchanged library](stdlib/continuum/section.wgsl) and bind the prepared `Atlas` at group 1 binding 0. The six `Recipe` headers store start, atlas length, payload start and total length in 16 B rows. The [caller](m07_section_transfer.wgsl) supplies `prepare_row`. Use object mm, a unit direction toward the observer and exterior air at +2048 mm. `first_contact(ray, low)` returns signed t, descriptor and outward unit normal. Start `section_span(ray, 2048)` and feed the previous exit back as the next limit. It returns entry t, exit t and their descriptors. Resolve each descriptor with `owner` and `material`. The partner is in `Atlas[id-1].z`.

## Orchestrator only · Apple M4 Metal

[metal.sh](metal.sh) creates new lane-local output folders. These commands request every capture, a repeated state and three exclusive blocks per specimen and arm.

```bash
M=out/campaign_12h_continuum_frontier/epoch_4/M07_section_transfer
bash "$M/metal.sh" capture
bash "$M/metal.sh" timing
```

Each block uses 30 warmups, 300 advancing frames and immediate timestamps. Reject contention, missing stamps, wrong adapter, changed shaders or frozen clocks. Use sorted elapsed sample 285 of 300, measured from first start to last end. Take the median of each three-block set, then the worst of six on-arm medians. The limit is **10 ms**. Device times in the metrics stay null until measured.

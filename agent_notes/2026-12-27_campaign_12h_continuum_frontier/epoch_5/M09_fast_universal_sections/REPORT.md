# M09 · Universal sections

[Scene](m09_fast_universal_sections.loft) · [Section library](stdlib/continuum/section.wgsl) · [CPU proof](m09_fast_universal_sections_proof.webp) · [35 native views](cpu/) · [Metrics](metrics_m09.json) · [Predictions](PLAN.md)

**Offline checks passed. Promotion awaits Apple M4 Metal timing and visual review.** The proof replays one Naga translation of the WGSL with Clang vector intrinsics on one CPU core. No GPU commands ran. Device times remain null. The Epoch 4 audit measured cloth at 22.44 / 24.66 ms under contention. Framing also changed, so no speedup can be inferred.

## Measurements at 1024²

[WGSL validation](wgsl_check.json) and [offline Loft](loft_check.json) passed. Five deterministic passes, four storage buffers at peak plus live parameters, 0 B workgroup memory, 73.98 MiB of tables and zero matches in the recorded subject vocabulary scan. The selector indexes one directory row. All poses and finishes share expanded WGSL SHA-256 `7acdda965a8bb201e9663fd10f53b3966f75b91b994abe8102a201523fb22423`. Loft reports compiled hashes per pass on device.

| Specimen | Field | Mean candidates per bin, eye / key | Overflow bins, eye / key | Columns with air gaps | Mean absolute wet change |
|---|---:|---:|---:|---:|---:|
| 0 Cheek | 58 mm | 1.62 / 0.82 | 0 / 44 | 197 | 0.071 |
| 1 Armor | 92 mm | 8.49 / 5.58 | 0 / 0 | 1,024 | 0.084 |
| 2 Fork | 160 mm | 7.06 / 5.40 | 0 / 13 | 196 | 0.042 |
| 3 Rock | 144 mm | 4.84 / 3.46 | 0 / 0 | 730 | 0.063 |
| 4 Seam | 42 mm | 2.37 / 4.49 | 0 / 0 | 809 | 0.082 |
| 5 Flange | 180 mm | 3.73 / 2.30 | 0 / 0 | 756 | 0.033 |
| 6 Splinter | 100 µm | 3.94 / 4.03 | 0 / 0 | 566 | 0.030 |

Bin means include empty bins and exclude overflow. They count candidate references, excluding the separate implicit surface query. Air gaps count columns with multiple solid intervals on the registered cut ray, including intervals beyond the displayed vertical crop. Wet change averages absolute linear display RGB differences on hit pixels. Dry and wet retraces produced identical depth, descriptor and normal buffers on every specimen.

- **Intervals.** M07 replay matched 6,572 endpoints on 1,152 rays. M09 matched 7,272 endpoints on 1,344 rays across three loads and both directions against the double-precision reference. Maximum M09 depth error was 0.000055 mm or less. All 7,168 cut columns resolved.
- **Culling.** In 249,152 sampled eye and light comparisons against unrestricted traversal, zero visibility or owner disagreements, zero normal dots below 0.999 and 0.0000611 mm or less depth error. These are samples. They include changed loads and yaws and a separate 180 mm M07 cloth mount. At that mount 94 of 16,384 light bins used full traversal and all 8,088 sampled queries agreed.
- **Seam.** The 21,440 side patches include 20 segments per 6 mm course. All 33 pins held within 0.000021 mm. Measured excess arc spanned 3.989–4.000%. At the proof pose p95 candidate counts were 6 eye and 12 light. The opposite rake caused 28 light overflows.

## Geometry and finish

M09 keeps the M07 signed section query. The new projection pass traverses padded hierarchical slabs once per 8×8 tile for both orthographic grids. Projected corner bounds, the affine facing determinant and two transverse slabs reject individual posed patches. A convex carrier covering all four corners supplies a depth bound. Each 128² grid stores at most 63 references per tile. Overflow, out-of-grid rays and general CSG use unrestricted traversal. The exterior query takes the positive-derivative root. Full intervals retain both signs.

[Cheek clay](cpu/spec_0_rake.webp) uses a C² tensor cubic implicit surface z − h(x,y) fit to D05 before aperture cuts at three loads. A separate solid forms the turned fold. All 32 full-load probes found a 0.337–0.380 mm gap. Both oblique keys together missed zero of 944 independently witnessed blockers. Across 340 off-grid malar probes per load, worst p95 axial error was 0.000222 mm or less. This local chart simplifies nasal undercuts. Across the wider 1,681-point grid per load the largest axial discrepancy reached 8.205 mm. The C² claim applies to the carrier interior.

The fixed tear spans [2 mm](zoom_0.0.webp), [447 µm](zoom_0.5.webp) and [100 µm](cpu/spec_6_dry.webp). Fifteen fluted walls, 180 narrow splinters and 342 outer slivers taper along distinct fracture planes. At 0.09765625 µm/px, mean absolute dry green-channel gradient across the grain was 3.31× the along-grain value. The macro fixture replaces F04’s closest views. Its backlight and cavity terms approximate transmission and occlusion. Photorealism needs visual review.

[Water film](stdlib/continuum/water_film.wgsl) reuses S01 capillary darkening, coverage, uptake, Fresnel with F₀ = 0.02037 and directional GGX. A local orientation and grain dose drives the film. Conductors bypass capillary dye. No rainfall transport is simulated.

## Use and verify

Channel 0 is beauty, 1 is geometric Lambert with 0.12 fill, 2 is a transverse section, 3 and 4 show finish and geometric normals, and 5 shows key visibility. The cut uses up to 31 intervals per column. Gold marks the inside boundary and magenta flags unresolved columns. [Ranges](ranges.json) gives each plane and scale. Load deforms specimens 0–5 and changes specimen 6 field width as 2 × 20⁻ˡᵒᵃᵈ mm. Yaw 181 starts the five-second orbit.

Run from the checkout root. Verification reads earlier fixtures, rebuilds this lane’s binary and regenerates the measurements and plate. The live scene needs its adjacent binary, caller and two WGSL imports.

```bash
M=out/campaign_12h_continuum_frontier/epoch_5/M09_fast_universal_sections
bash "$M/cpu.sh" -u verify.py
target/lab/loft wgsl-check --forbid-holes --json "$M/m09_fast_universal_sections.wgsl"
target/lab/loft check --offline --json "$M/m09_fast_universal_sections.loft"
```

### Apple M4 orchestrator only

[metal.sh](metal.sh) contains the exact render and profile invocations. The host’s current shared policy pauses exclusive timing. Run timing and orbit in an exclusive window. Each command prints its output directory on success. The live plate stays with its 35 captures.

```bash
set -eu
M=out/campaign_12h_continuum_frontier/epoch_5/M09_fast_universal_sections
C=$(bash "$M/metal.sh" capture)
(cd "$C" && shasum -a 256 -c captures.sha256)
bash "$M/cpu.sh" plate.py "$C" --sha "$(jq -r .combined_wgsl_sha256 "$M/metrics_m09.json")"
T=$(bash "$M/metal.sh" timing)
O=$(bash "$M/metal.sh" orbit)
cmp "$C/inputs.sha256" "$T/inputs.sha256"
cmp "$T/inputs.sha256" "$O/inputs.sha256"
cmp "$T/compiled_sets.sha256" "$O/compiled_sets.sha256"
```

Each timing run covers 14 dry and wet cases, 30 warmups and 300 advancing frames apiece. Require Apple M4 Metal, one ordered set of five pass hashes, both contention flags false and complete timestamps. Score full GPU spans at sorted ranks 150 and 285. Require p95 ≤7 ms for cloth and ≤8 ms for every other specimen at the proof pose and during the orbit. Inspect the live plate before promotion.

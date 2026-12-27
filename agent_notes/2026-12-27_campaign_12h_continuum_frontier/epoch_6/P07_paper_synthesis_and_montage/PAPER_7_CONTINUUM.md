# Continuum in Loft
## Reusing geometry and light transport across portraits, fractured solids and living worlds

**Paper 7 · 12-hour Continuum Frontier campaign · Epochs 1–6 · 27 December 2026**  
[Trace table](verified_results.csv) · [Evidence and provenance](evidence.json) · [Reproduction](#8-reproduction)

![Seven Apple M4 Metal portraits. A dark eye crop from the original baseline sits below the first resolved portrait. The last two panels show path-traced curls and the final speech pose.](H00_H12.webp)

**Figure 1.** The first three portraits keep the white shirt and blue studio, making the differences in shadow and strand coverage easy to see. The later portraits change the set, expression and lighting. The lower strip opens with M12.5 beneath its successor A02, then shows native-pixel details of each frame above. The hour labels denote the [campaign horizon](../../CAMPAIGN_LEDGER.md). The seven stops are design milestones, with Q01 and E08 both in Epoch 6. They are neither equally spaced captures nor a controlled ablation.

## Abstract

Can a renderer share geometric operations across a face, a seam and a fracture while leaving the image model open to revision? We study a Loft implementation that separates local geometry, visibility and light transport. Six binding-free WGSL modules and two Loft schedules live in the campaign workspace. The approach requires **0 new lines in `crates/`**. On Apple M4 Metal, seven section specimens share one ordered shader set and span **2.35–7.57 ms** in quiet median GPU time at 1024². For a mesh-free dressed head, two quiet f32 runs give **15.24 → 7.61 ms** with the same 52.25 KiB of binary inputs. The revised head still misses its 9 ms tail target. A separate 64-sample CPU experiment holds the face and its pigment fixed. A directional depth estimate reduces reverse-view blocker error by about 37.5%, yet sparse hair becomes more conspicuous. Across the last two epochs, only 11 of 46 traces clear both load controls. The strongest evidence supports reuse and a lower median for the analytic head. Sustained frame budgets and portrait quality remain open.

## 1. What the renderer shares

A curled hair can leave a pixel and enter it again. A ray through torn timber can similarly cross several occupied intervals separated by air. A single front depth discards information needed for either attenuation or a cross-section. The campaign kept the representations local to each problem and shared the operations with a precise contract. A caller can ask for occupied intervals, attach detail to a moving surface, or compare the first visible hits of unrelated primitives.

Three tests separate these claims. Changing the specimen or brief should leave the ordered shader hashes unchanged. Replacing a geometric search should preserve hit ownership against exhaustive traversal. Changing light transport should preserve primary geometry and pigment. Each has a different failure signal, so a visually attractive still cannot settle all three.

### From the first four epochs to the final design

- **Epoch 1.** [A02](../../epoch_1/A02_roster_multibounce_light_rig/REPORT.md) coupled indirect light to the materials around the face. The [visual audit](../../epoch_1/audit/CLAUDE_OPUS_EPOCH1_AUDIT.md) estimated that the share of very dark Elba face pixels fell from 14.2% to 0.4% in hand-placed crops. [D01](../../epoch_1/D01_certified_3d_overhangs/) made separated intervals and overhangs explicit.
- **Epoch 2.** D03 moved solid traversal into object space. The [V01 roster](../../epoch_2/V01_m13_live_roster/REPORT.md) exposed how expensive integrated hair could be. The preceding studies on [ordered fibre transport](../../epoch_2/P05_transport_papers/PAPER_5_ORDERED_DUAL_SCATTER_HAIR.md) and [moving radiosity](../../epoch_2/P05_transport_papers/PAPER_6_MOVING_BLOCKED_RADIOSITY.md) give the optical context.
- **Epoch 3.** [Ribbons](../../epoch_3/B04_ribbon_strand_groom/), [directional volumes](../../epoch_3/B05_directional_volume_groom/) and [swept curves](../../epoch_3/B06_swept_curve_groom/) exposed different trade-offs between coverage and individual strands. The Elba curl experiment in Figure 1 is B06.
- **Epoch 4.** [E06](../../epoch_4/E06_dressed_likeness/REPORT.md) combined a volume interior with selected curves. [D05](../../epoch_4/D05_smooth_volume_head/) and [N01](../../epoch_4/N01_distilled_motion/) supplied smooth implicit forms and motion factors. [M07](../../epoch_4/M07_section_transfer/) supplied the section query. [F04](../../epoch_4/F04_continuous_zoom/) supplied the registered camera.

The contribution here is the division of work between those methods, the tests of transfer and the measured trade-offs. We make no priority claim for quadrics, spherical harmonics, visibility buffers or path tracing.

## 2. Architecture

### 2.1 Six staged modules

The [Q02 manifest](../Q02_reusable_continuum_engine/stdlib/continuum/README.md) pins one file per operation under its local `stdlib/continuum/`. We rehashed each file against both the import manifest and the caller matrix. The table lists SHA-256 prefixes and the full-resolution **CPU** witnesses. The [evidence file](evidence.json) retains complete digests.

| Module | SHA-256 prefix | Operation | Replay callers |
|---|---|---|---|
| `implicit` | `412acc5778` | Restrict a metric quadric to a line, bound its support and join fields with analytic gradients | World, D06 |
| `section` | `f17e6b4559` | Sort signed crossings, recover spans and cull projected patches | World, M09 |
| `load` | `886a6ddc98` | Measure shortening in a rest chart and convert available slack into a pinned fold | Portrait, world, D06 |
| `corrective` | `db161883a2` | Decode rank-12 motion and seat opposing contact points | Portrait, D06 |
| `attachment` | `5c2c3aaa30` | Interpolate the same material point in a moving parent frame | Portrait, world |
| `water_film` | `968b9421e9` | Convert dose into coverage, capillary uptake, Fresnel response and highlights | Portrait, world, M09 |

For a ray $p(t)=o+td$, let $u=A(o-c)$ and $v=Ad$. A metric form becomes $q(t)=a(t-t_*)^2+m$, where $a=v^\top v$, $t_*=-u^\top v/a$ and $m=\lVert u+t_*v\rVert^2-r^2$. At level $h\ge m$ the candidate interval is $t_*\pm\sqrt{(h-m)/a}$. The [implementation](../Q02_reusable_continuum_engine/stdlib/continuum/implicit.wgsl) evaluates the minimum near the vertex to protect grazing contacts. The scalar has no distance guarantee. Bounding intervals prevent an unsafe step over thin material.

The [load model](../Q02_reusable_continuum_engine/stdlib/continuum/load.wgsl) applies the inverse rest chart to the posed chords to obtain $F$. With the first axis across the guide, available shortening is

$$
s=\max\left(0,\min\left(1-\sqrt{\lambda_{\min}(F^\top F)},\ 1-\lVert Fe_1\rVert\right)-\tau\right).
$$

Here $\tau$ is slack taken up before buckling. Rigid motion gives zero. Compression along a different axis cannot drive a fold across a stretched guide. An asymmetric wave with clamped ends uses two arc-length corrections at 24 midpoint samples. This is a kinematic prescription without a stress equilibrium solve.

The staged [section code](../Q02_reusable_continuum_engine/stdlib/continuum/section.wgsl) still exposes two conventions. The small event list moves forward from outside and admits eight raw events. The M09 atlas uses decreasing signed distance toward its traversal direction. In an 8×8 tile, 63 candidates fit after the header. Overflow invalidates the partial list and triggers full traversal. The [migration replay](../Q02_reusable_continuum_engine/checks/m09_replay.json) preserves all 21 M09 linear image hashes, and [four D06 views](../Q02_reusable_continuum_engine/checks/d06_replay.json) change zero bytes.

### 2.2 Two engine forks

The real-time [`continuum_hero_engine.loft`](../Q02_reusable_continuum_engine/stdlib/engines/continuum_hero_engine.loft) adapts the geometry callback from `realtime_aaa` and the visibility and resolve order from `dual_tlas_engine`. Both [portrait](../Q02_reusable_continuum_engine/portrait.loft) and [world](../Q02_reusable_continuum_engine/world.loft) call `continuum(geometry, visibility, g::screen, g::present, ..inputs)`. The callbacks own tables and transport. One [resolve](../Q02_reusable_continuum_engine/stdlib/engines/resolve.wgsl) keeps the nearer depth, retains the incumbent on equality, combines lighting in linear space and writes the display. The p95 design targets are **8 ms for portraits and 12 ms for worlds**.

The progressive [`continuum_cinema.loft`](../Q01_cinema_vs_fast_portraits/stdlib/engines/continuum_cinema.loft) forks `cinema_pathtrace`. Each pixel owns five 16-byte rows for beauty, blocked light, indirect light, volume walks and fibres. At 1024² this layout requires 80 MiB. The primary raster stays fixed while the sample pass repeats. Development follows linear accumulation. The [Q01 integrator](../Q01_cinema_vs_fast_portraits/transport.inc) uses disc lights, multiple importance sampling, two GGX lobes, refractive interfaces and fibre scattering. Paths have at most eight vertices, with roulette after three.

**Scope of reuse.** W06 carries the Q02 schedule under `continuum.loft`. F05 links the same file. D08 shares the staged implicit, load, corrective and resolve code. E08 has a different `water_film.wgsl`, and Q01 retains the earlier D06 implicit and corrective files for its control. E08 and R06 have separate portrait shaders. The [final audit](../audit/EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md) recommended the common schedule and resolve, plus load, attachment, implicit, membrane and transmission. It held section, corrective, water film and Cinema for further work. These are recommendations. P07 installs nothing in the root library.

## 3. Measurement and provenance

We rebuilt every recorded frame span from its required timestamp pairs on **Apple M4 (Metal)**. For frame $i$, $T_i=(\max_j e_{ij}-\min_j b_{ij})/10^6$ ms with ticks in ns. Overlapping passes make a sum of pass medians unsuitable. Each span matched both `gpu_frame_ms[i]` and `frame_stamps[i].gpu_ms`. Serial continuity and unique timestamp intervals were checked per trace. No frames were trimmed.

| Epoch | Profiles | Frames | Quiet | Contended | Representative trace | p50 / p95 ms |
|---|---:|---:|---:|---:|---|---:|
| 1 | 18 | 765 | 3 | 15 | A02 Elba, 1024² | 16.045 / 18.175 C |
| 2 | 27 | 1,140 | 2 | 25 | V01 Elba, 1024² | 35.604 / 38.377 C |
| 3 | 17 | 1,020 | 3 | 14 | B06 Elba coils, 1024² | 14.124 / 16.800 C |
| 4 | 23 | 1,380 | 0 | 23 | E06 Elba, 1024² | 7.936 / 9.120 C |
| 5 | 26 | 1,560 | 8 | 18 | E07 slot 0, 1024² | 7.393 / 8.554 C |
| 6 | 20 | 2,280 | 3 | 17 | E08 Elba, 1024² | 12.807 / 14.673 C |
| **Total** | **131** | **8,145** | **19** | **112** | | |

**Table 1.** Q and C denote quiet and contended. These examples differ in camera, motion and precision. They do not form a speedup series. The inventory includes 126 `metal/*.json` files and five Epoch 1 `renders/profile*.json` files. A separate [pre-campaign M12.5 profile](../../../overnight_continuum_shape_3x4/wave_c/lane_35_m12_5_lookdev_rescue/renders/profile_m12_5_hero_dark_elba.json) gives 17.271 / 18.731 ms Q over 45 frames. It is excluded from the totals.

We use the arithmetic median and one-based rank $\lceil0.95N\rceil$ for p95. For even samples the [CLI](../../../../crates/loft-cli/src/lib.rs) also reports a lower middle value, retained as `cli_p50_ms`. We recomputed contention using the [profiler](../../../../crates/loft-cli/src/profile.rs) rule $\max(L_0,L_1)>1.10$ ms. All flags agree. The [runner](../../../../crates/loft-native/src/lib.rs) discards four control draws and stores the 17th sorted value of the remaining 32 for each load check. Only these two summaries survive in the profiles. We transcribe them exactly. The individual control draws cannot be reconstructed.

**Quiet describes the two controls only.** The files omit the host-exclusive receipt, command line, resolution and scene overrides. Dimensions come from the corresponding stills or a documented single-actor protocol. Each row names its size witness. A profile describes a workload and may span different poses from the still. Epochs 5–6 contain 3,840 frames across 46 files. Of 35 flagged files, 29 exceed the threshold only before the run and six at both ends. The pattern cannot establish the cause. None supplies three quiet 300-frame f32 blocks per arm.

## 4. Geometry and authoring results

### 4.1 Seven section specimens on one program

[M09](../../epoch_5/M09_fast_universal_sections/REPORT.md) selects a directory row for each specimen. The expanded WGSL has SHA-256 prefix `7acdda965a8b`. All eight M4 traces, including the first cheek attempt, have the same five ordered pass hashes. Their combined fingerprint is `f03f0d3c914f`. On the CPU, [249,152 sampled comparisons](../../epoch_5/M09_fast_universal_sections/metrics_m09.json) with unrestricted traversal found zero visibility disagreements. The maximum recorded pair error was 0.0000611 mm.

| Specimen | Selector | p50 ms | p95 ms | Metal still |
|---|---:|---:|---:|---|
| Cheek, recheck | 0 | 7.570 | 8.160 | [Dry](../../epoch_5/M09_fast_universal_sections/metal/spec0_cheek_dry.webp) |
| Armor | 1 | 4.308 | 5.247 | — |
| Fork | 2 | 4.872 | 5.797 | — |
| Rock | 3 | 4.349 | 5.393 | — |
| Cloth seam | 4 | 3.530 | 4.568 | [Dry](../../epoch_5/M09_fast_universal_sections/metal/spec4_seam_dry.webp) · [Wet](../../epoch_5/M09_fast_universal_sections/metal/spec4_seam_wet.webp) |
| Flange | 5 | 2.347 | 2.586 | — |
| Torn wood | 6 | 4.333 | 5.303 | [100 µm](../../epoch_5/M09_fast_universal_sections/metal/spec6_splinter_dry.webp) |

**Table 2.** Each row uses one quiet 60-frame half-precision trace at 1024². The first cheek run was 7.599 / 8.262 ms C. Even the quiet recheck misses the 8 ms cheek p95 limit. M07 used a different framing and all six traces were contended, precluding a cloth speedup claim.

The [D07 geode](../../epoch_5/D07_split_geode/REPORT.md) uses two opposite inequalities on a single rest-space height function. Within a bilinear cell, ray substitution gives a quadratic. Both fracture lips follow the same roots, so the cut can admit light as the halves separate. At closure, the CPU test found no leaks on 65,536 sampled directions. The [open geode](../../epoch_5/D07_split_geode/metal/open.webp) measured **7.382 / 9.482 ms C** over 60 frames at 1024², half precision. The asset is 32,704 B. Including the scene and three WGSL files gives **54,914 B = 54.9 kB = 53.63 KiB**. During [opening](../../epoch_5/D07_split_geode/metal/cracking.webp), the rim looks too thin.

### 4.2 A mesh-free, zero-GNM head

[D06](../../epoch_5/D06_tiled_zero_gnm_hero/REPORT.md) combined surface search, shading and hair in one trace pass. [D08](../D08_fast_zero_gnm_hero/REPORT.md) bounds depth per tile, stores a 16-byte hit and separates key visibility, skin shading and hair. On smooth interior tiles it solves alternate columns and transfers a tangent prediction to the next ray. That ray corrects against its own field. Outlines and apertures keep the more expensive ordered search.

| Apple M4, 1024², requested f32 | Frames | Load before / after ms | p50 ms | p95 ms | Target p95 ms |
|---|---:|---:|---:|---:|---:|
| D06 bare C | 60 | 2.917708 / 0.681208 | 13.012 | 14.348 | 6 |
| [D06 dressed Q](../../epoch_5/D06_tiled_zero_gnm_hero/metal/hair_1_profile.json) | 60 | 0.746541 / 0.683333 | 15.241 | 17.342 | 10 |
| D08 bare Q | 120 | 0.687916 / 0.682625 | 6.221 | 8.600 | 6 |
| [D08 dressed Q](../D08_fast_zero_gnm_hero/metal/prof_dressed.json) | 120 | 0.681625 / 0.684291 | 7.612 | 10.063 | 9 |

**Table 3.** The quiet dressed median ratio is $15.2405205/7.6119165=2.0022$ and the p95 ratio is **1.72×**. Restricting D08 to the exact first 60 clock values shared with D06 gives 7.6415 / 9.907 ms and a **1.9944×** median ratio. The first recorded serials differ (10 and 30). The sculpt also changed. This is an observed end-to-end comparison between revisions. It cannot isolate a pass or establish identical imagery. **18 of 120** dressed D08 frames exceed 9 ms.

![Per-frame GPU spans. D06 stops after one second and D08 after two. The separate F05 plot shades the last three seconds of its five-second cycle because they have no measurements.](FRAME_SPANS.webp)

**Figure 2.** Every point is one required timestamp envelope. The panels have separate scales and load classes. Dashed lines indicate the respective D08 dressed and F05 p95 targets. The isolated spikes remain in the statistics.

The two binary files match byte for byte across revisions. An 8,192 B head and 45,312 B rank-12 weights give **53,504 B (52.25 KiB)**. D08 uses neither a geometry mesh nor GNM data. A display triangle presents the result. Counting the additional 6,029 B of refit code and 923 B of lid code as authored shape gives 60,456 B. [Allocated tables](../D08_fast_zero_gnm_hero/metrics_d08.json) total 54,077,568 B. Against the exhaustive version of the **new** shape, [CPU replay](../D08_fast_zero_gnm_hero/hit_parity.json) matched owners on 13,631,488 primary rays with maximum depth deviation 0.0049591 mm. That test cannot validate facial anatomy.

### 4.3 Six compact character briefs

[R06](../R06_llm_brief_hero_gallery/REPORT.md) accepts structured, LLM-authorable JSON for dimensions, skin, groom, costume, environment and lights. It preserves the four [R05](../../epoch_5/R05_hero_brief_compiler/REPORT.md) inputs byte for byte and adds two. Visibility stores a triangle identifier and barycentrics before material evaluation. On the mature man, [CPU instrumentation](../R06_llm_brief_hero_gallery/costs.json) counted 456,829 material evaluations for 1,094,373 depth wins. Six distinct clay depth digests and a [byte-identical return to slot 0](../R06_llm_brief_hero_gallery/restore.json) support geometric variation and reproducible switching.

| Slot and subject | UTF-8 bytes | R05 p50 / p95 ms C | R06 p50 / p95 ms C |
|---|---:|---:|---:|
| 0 · Mature man | 1,853 | 12.759 / 17.007 | 6.768 / 7.913 |
| 1 · Silvan scout | 1,910 | 8.289 / 9.503 | 7.779 / 8.893 |
| 2 · Orc warlord | 1,798 | 8.255 / 9.254 | 6.708 / 7.532 |
| 3 · Elder, 74 | 1,852 | 8.565 / 11.355 | 6.922 / 7.803 |
| 4 · River pilot | 1,449 | — | 7.156 / 7.973 |
| 5 · Indigo dyer | 1,482 | — | 6.907 / 7.744 |

**Table 4.** All at 1024². R05 used 60 frames at requested f32, R06 used 120 at half precision. All ten files are contended. The R06 **6.71–7.78 ms** median range is descriptive. Dividing these columns would confound precision, scene, sample window and load. R06 has one WGSL source (`ccca001850ac`) and one ordered set of 16 pass hashes (`ea0999b84239`). R05 had a distinct 13-pass set. Every R06 document is under 1.9 KiB. The compiler also reads 66,586,889 B of shared data, including GNM-derived anatomy, and produces 301,833,108 B of tables for the gallery.

## 5. What changes when transport changes?

### 5.1 A fixed-head experiment

The [Epoch 5 audit](../../epoch_5/audit/EPOCH5_ADVERSARIAL_VISUAL_AUDIT.md) proposed testing how much of the portrait deficit survived more complete lighting. Q01 held E07's camera, posed geometry, hair bindings and pigment fixed. Its [primary checks](../Q01_cinema_vs_fast_portraits/primary_checks.json) record zero mismatches over 2,074,272 opaque samples in four views. The main views use Elba at +28° and the 78-year-old at +8°. The reverse views at −39° and −37° cover native crop unions. [Bare and dressed D06](../Q01_cinema_vs_fast_portraits/analytic/README.md) provide two separate analytic controls.

**CPU reference.** Four full 1024² films each contain sixteen four-sample batches, split into two 32-sample streams. The [batch records](../Q01_cinema_vs_fast_portraits/raw_film/README.md) for the two E07 main views count the last attempted subsurface walk per path. Of **6,676,626 recorded exits, 4,772,366 (71.48%)** travelled more than 1.9 mm. Another **2,512,479** attempts lacked a usable exit (27.34% of attempts), which biases the estimate dark. Travel is accumulated path length. It does not measure lateral displacement or the fraction of energy lost by a 1.9 mm screen filter.

**Reverse-view prediction.** We reconstructed the 3–40 mm blocker component from both signed deletion buffers in each saved socket-and-fold mask. The [directional predictor](../Q01_cinema_vs_fast_portraits/directional.py) takes nine depth samples per light. It subtracts the 1.5 mm response from the maximum softened longer-range response, clamps at zero and weights by pigment, exposed fraction, cosine and incident illumination. For each RGB channel we refit $g=\sum xy/\sum x^2$ on the two forward views, where $x$ predicts missing light and $y$ is its magnitude. The signed correction gains are −1.073, −1.132 and −1.131.

| Reverse crop | Mask pixels | Zero-prediction RMSE | Directional RMSE | Error reduction |
|---|---:|---:|---:|---:|
| Elba | 54,358 | 0.015463 | 0.009671 | 37.46% |
| Elder | 55,736 | 0.069901 | 0.043630 | 37.58% |

**Table 5.** Reduction is $1-\mathrm{RMSE}_{fit}/\mathrm{RMSE}_{zero}$ on the isolated scene-linear RGB component. The [initial brightness fit](../Q01_cinema_vs_fast_portraits/lessons.json) increased Elba reverse error by 3.83% and prompted the directional design. Reverse data therefore informed method selection. These exploratory reductions do not predict whole-image RMSE or perceptual quality. Hair, bounce and walk contributions overlap.

**Device evidence.** The archived Metal stills include [Fast](../Q01_cinema_vs_fast_portraits/metal/elba_fast.webp) and [Cinema](../Q01_cinema_vs_fast_portraits/metal/elba_cinema.webp). The brief and final audit label Cinema **16 spp**. Neither capture arguments nor an embedded sample count survive. Both Q01 timing files are labelled Fast. Cinema latency is unmeasured. The final reviewer scored the full 64-spp CPU frames 7.0 and 7.2 out of 10. These fall below the proposed 7.9 threshold, but the [blind ballots](../Q01_cinema_vs_fast_portraits/review/ballot.csv) are empty. The pale scalp and sparse strands at the temple remain visible under the stronger rim.

### 5.2 Transfer to E08

E08 precomputes mid-range visibility and one diffuse bounce. Summing 96 cosine-weighted rays per active vertex over four speech stops and two subjects gives **57,996,288 bake rays**. Each 56-byte half-precision record contains nine RGB spherical-harmonic coefficients and open fraction. The [43,400,000 B bake](../E08_cinema_distilled_flagship/bake.json) excludes fibres and assumes zero neck yaw. Key and rim each use 64 density slices at run time. Two skin diffusion scales reach 4.83 mm. In a [CPU ablation](../E08_cinema_distilled_flagship/REPORT.md), Elder lid luminance was 0.076 with full lighting, 0.071 with bounce removed and 0.089 without either mid-range term. Occlusion and bounce move the result in opposite directions. E08 also changed the sculpt, framing and lights, so it provides no direct validation of Q01's fitted gains.

## 6. From a portrait to a world

![Six live Metal studies. Elba in speech and Cinema, a paired R06 panel of the Elder and dyer, the cathedral with a backlit wyvern, splinters and the analytic head.](EPOCH6_SHOWCASE_GRID.webp)

**Figure 3.** The two R06 portraits share one panel. All seven images come from Epoch 6 `metal/` WebPs. Compare the light through the wing with its reflection, the hood trim with the loose strands, and the analytic head's mouth with the E08 lip contact. The gallery preserves each original field of view. Its timings describe separate profile files.

### 6.1 Shared depth and transmitted light

[W06](../W06_flagship_living_world/REPORT.md) places an indexed scout, analytic cathedral and flying wyvern in one eye-depth comparison. Membranes attenuate light in 12 spectral bands before conversion to RGB. Only visible water triggers mirror traversal. The [CPU controls](../W06_flagship_living_world/path_controls.json) report zero residual direct light with the shutter closed and no delay on the tested first-clear frames. Removing the flight geometry from the reflection changed 34,850 pixels, none above water. Overlapping membranes share the first sheet depth, an approximation where layers separate.

At 1536×1024, **6.84 and 11.70 ms are two medians** for the portrait and wide cameras respectively. Both runs are contended. The wide p95 exceeds 12 ms. No net reflection speedup can be inferred relative to V04.

### 6.2 A continuous 200,000× change in field width

[F05](../F05_crisp_200kx_zoom/REPORT.md) registers a split in the arch to M09's tapered sections. The nominal film width is $W(u)=20{,}000\,(200{,}000)^{-u}$ mm for $0\leq u\leq1$. Local rays start on the same focal plane in 4 µm units. When ownership changes, four extra subrays estimate coverage. In the [CPU pin sweep](../F05_crisp_200kx_zoom/pin.csv), all 1,025 settings retained wall 8548. The maximum $\sqrt{\Delta x^2+\Delta y^2}$ was **0.000000855 px** at the solved pin and the two offset probes reached 0.000310 px. This measures numerical registration at selected locations. It says little about aliasing across the rest of the image.

[Metal frames at 20 m](../F05_crisp_200kx_zoom/metal/z_20m.webp), [2 mm](../F05_crisp_200kx_zoom/metal/z_2mm.webp) and [100 µm](../F05_crisp_200kx_zoom/metal/z_100um.webp) establish the visible endpoints and an intermediate view. The file named `prof_roundtrip` ends at 1.9833 s. Under the [specified automatic clock](../F05_crisp_200kx_zoom/f05_crisp_200kx_zoom.wgsl) that corresponds to approximately 0.385 mm, before the 2.5 s turnaround. Its consecutive 40-frame medians are 7.983, 8.860 and 18.286 ms C. **There is no verified cost for the 100 µm endpoint or the return leg.**

### 6.3 Remaining Epoch 6 profiles

| Arm | Film | Frames | Precision | p50 ms | p95 ms | Load |
|---|---|---:|---|---:|---:|---|
| Q01 Elba Fast | 1024² | 60 | f32 | 7.395 | 8.716 | C |
| Q01 Elder Fast | 1024² | 60 | f32 | 9.619 | 11.112 | C |
| Q02 portrait | 1024² | 120 | half | 7.202 | 8.270 | C |
| Q02 portrait `_quiet` | 1024² | 120 | half | 8.108 | 9.317 | C |
| Q02 world | 1536×1024 | 120 | half | 9.196 | 10.215 | C |
| Q02 world `_quiet` | 1536×1024 | 120 | half | 9.009 | 9.978 | C |
| E08 Elba | 1024² | 120 | half | 12.807 | 14.673 | C |
| E08 Elder dry | 1024² | 120 | f32 | 11.031 | 12.570 | Q |
| E08 Elder wet | 1024² | 120 | half | 11.148 | 15.332 | C |
| W06 portrait | 1536×1024 | 120 | half | 6.837 | 7.746 | C |
| W06 wide | 1536×1024 | 120 | half | 11.701 | 13.145 | C |
| F05 partial zoom | 1536×1024 | 120 | half | 9.136 | 20.142 | C |

**Table 6.** Together with Tables 3 and 4 this covers all 20 Epoch 6 traces. The precision column follows the device report, where f32 means requested f32. The Q02 `_quiet` files have before-controls of 2.917167 and 4.308666 ms. The filename has no role in classification. E08 Elba's successive 40-frame medians are 13.261, 13.865 and 8.928 ms. This variation cautions against interpreting a single median as steady state.

## 7. Failure log and limits

The [Epoch 5](../../epoch_5/audit/EPOCH5_ADVERSARIAL_VISUAL_AUDIT.md) and [Epoch 6](../audit/EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md) audits are subjective still-image reviews. Under their combined visual and timing criteria, **0/12 and 0/7 lanes passed**. The reviewer gave the D07 open geode 7.7/10 and both E08 Elba and W06 wide 7.6/10. These are individual frames. No blind study establishes a population preference or temporal quality.

| Observation | Consequence and discriminating check |
|---|---|
| **E08 Elder** has dotted tracks from scalp to brow and cheek to neck in [dry](../E08_cinema_distilled_flagship/metal/elder_dry.webp), [wet](../E08_cinema_distilled_flagship/metal/elder_wet.webp), [f32 clay](../E08_cinema_distilled_flagship/metal/elder_clay_f32.webp) and [mode 0 clay](../E08_cinema_distilled_flagship/metal/elder_clay_mode0.webp). They are absent in the [CPU clay](../E08_cinema_distilled_flagship/proof/bare.webp) and [Metal Elba “v”](../E08_cinema_distilled_flagship/metal/elba_v.webp). | The audit localized 12 of 14 marks near vertices 6788–7090. Compare Metal pose, normal and curvature values with CPU replay around that loop. The cause remains unresolved. Elba is clear of this seam, with visible forehead sheen and isolated stubble tips. |
| **D08** retains a narrow mouth, thin lids and a jaw ridge. The final clay rating was 5.6 against a 6.0 goal. | Solver agreement cannot establish facial plausibility. Test a revised mouth and lid volume in clay before another lighting pass. |
| **R06** separates the scout and orc most clearly. Several other faces still share the brow, nose and mouth. | Six unique depth buffers establish variation. Test recognition across poses and wardrobes before claiming six independently recognizable identities. |
| **W06** resolves the wing silhouette and boot wakes. The jaw reads as a burn in the [portrait](../W06_flagship_living_world/metal/portrait.webp), and reflected edges still step. **F05** retains abrupt splinter ends. | Compare membrane transmission with the opaque control at the same pose. Inspect the zoom through its full cycle, including the macro turn. |

The most useful next performance test is three independently recorded 300-frame f32 runs per arm, covering the complete five-second cycle after 30 warmups. Preserve ordered shader hashes, host contention receipts and exact overrides. Reject invalid blocks, retain their records, and evaluate the median of three rank-285 spans. For a causal D06/D08 comparison, freeze the same sculpt and vary the solver alone. For Q01, lock a fresh reverse pose before fitting and collect blinded preferences.

## 8. Reproduction

The [CSV](verified_results.csv) contains each Epoch 5–6 trace, including rechecks, with the original JSON path and file SHA-256. [`evidence.json`](evidence.json) adds the earlier epochs, a separate baseline, ordered shader pairs, source digests, crop rectangles, fitted residuals and clock-window checks. All stored paths are relative to the Loft checkout root. The lane reports describe the CPU work at handoff. The later device files supply the timing evidence.

From the checkout root on this Mac, with the campaign and M12.5 archive present, run

```bash
P=out/campaign_12h_continuum_frontier/epoch_6/P07_paper_synthesis_and_montage
bash "$P/run.sh" rebuild.py --check
```

The [wrapper](run.sh) takes the shared light slot and runs the [verifier](rebuild.py) and [compositor](plates.py) through `agent-build --light --cpu-cores 1 --max-wait 25`. It uses the local uv environment, NumPy 2.5.4, Pillow 13.0.0, libwebp 1.6.0 and macOS fonts. `P07_ENV` may point to another installed uv environment. Byte comparison requires matching dependencies and unchanged inputs. Without `--check` it rewrites only P07's generated tables and figures. The pictures use full-frame reductions and labelled crops, with no retouching, denoising or color correction. WebP quality is 95. No GPU work is required.

The committed [campaign baseline](../../CAMPAIGN_LEDGER.md) `9e770cd1` through Epoch 5 checkpoint `458d4730` has an empty `git diff 9e770cd1..458d4730 -- crates/`. Epoch 6 stages the library in lane directories. P07 changes no tracked file. The shared working tree contained separate uncommitted changes in `crates/loft-passes/src/cache.rs` and `lib.rs`. The zero-line claim concerns the architecture and this delivery, without attributing those edits to the campaign.

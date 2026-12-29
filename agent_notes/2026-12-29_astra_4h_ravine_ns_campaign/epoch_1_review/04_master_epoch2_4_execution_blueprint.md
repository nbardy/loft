# Epochs 2–4 execution blueprint for Ravine and North Shore

**Astra E1-4 · 29 December 2026 · Epoch 1 decision record**

**Decision** — Spend the next build on visible structure and light transport. Fix the missing canopy surface area before increasing density. Move static geology, material filtering and one diffuse bounce to load. Keep a single moving water surface, two shadow draws and a stateless finish. Freeze the interface in §3 before four builders start.

| Release gate at 1280×720, M4 Metal, f32, det-only | North Shore v7 | Ravine Loft |
|---|---:|---:|
| Scored R6 → visual target | 6.0 → 7.5–8.2 | 6.3 → 7.8–8.5+ |
| Campaign success, independent score | ≥7.8 and ≥1.0 over the 6.5 stock anchor | ≥7.8 against the 8.5 approach |
| Measured R6 GPU frame p50 / p95 | 8.356 / 9.606 ms | 15.290 / 17.428 ms |
| Hard warm p95, worst tested view | **≤12.0 ms** | **≤15.0 ms**, including **gorge ≤3.5 ms** |
| Designed image payload, including host color | 72.02345 MiB | 72.02345 MiB |
| Unique nonblank ceiling, scene with all source dependencies | 4,065, plus scene alone <2,253 | **4,065** = 50% of 8,130 |

**Reading order** — The evidence and ten interventions are in §§1–2. Builders can start at §3.1 for ownership and signatures, §3.2 for the schedule and §§3.3–3.5 for the budgets. The orchestrator’s checks and release rules are in §§4–5.

7.5–7.79 on North Shore is an improvement milestone. A Ravine p95 above 15 ms and up to 16 ms is a repair candidate. Neither clears the campaign. 15 ms gives 1.67 ms of GPU headroom at 60 Hz. Verify presentation separately. Scores are judgments, and stock lacks a matched timing receipt. The contract can guarantee that a failed comparison blocks promotion. It cannot guarantee a future score or a speed win. Everything below marked target, budget or proposed is unmeasured. Epoch 1 used existing images, source, CPU arithmetic and saved receipts only.

**Evidence key.** Paths and line spans refer to the Epoch 1 working tree at HEAD `0f1bccbf` unless pinned below. `S:` means `git show 5bc5c4bb:scenes/north_shore_v6/<file>` with lines numbered from 1. `W:` means the working copy in that directory. `N:` and `R:` mean `scenes/north_shore_v7/` and `scenes/ravine_loft/`. `L:` means `stdlib/`. `G:` means `out/ravine_north_shore_goal/`. The working tree has independent changes in v6 and in `crates/loft-passes/src/cache.rs` and `lib.rs`. Preserve them. Measure zero campaign changes against frozen file hashes and the lane diff, with unrelated changes disclosed separately. Use the [campaign charter](../00_CAMPAIGN_CHARTER.md), [R6 report](../../2026-12-28_ravine_north_shore_goal_report.md#L30-L54), [scorecard](../../../out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md#L5-L44), [North Shore plate](../../../out/ravine_north_shore_goal/final_r6/NORTH_SHORE_SIDE_BY_SIDE.webp) and [Ravine plate](../../../out/ravine_north_shore_goal/final_r6/RAVINE_SIDE_BY_SIDE.webp). Inspect the six native `G:renders_r6/*cam{0,1,2}.png` as well.

## 1. Why stock North Shore v6 still wins

### Separate the photographed forest from the working tree

The 6.5 image is [the live view](../../../out/studies/north-shore-20261228/live.webp) at 960×540, time zero, procedural specimens, no optional CC0 packs. The [diagnosis, lines 3, 34–66 and 99–103](../../2026-12-28_north_shore_diagnosis.md#L99-L103) and `G:final_r6/GOAL_SCORECARD.json:732–734` tie it to the live preview. Cinema, full geometry, the lighting study and the current local rebuild are separate controls.

| Photographed implementation | Subsequent work already in W |
|---|---|
| `S:world.loft:26,45–93` orbits [0,1.35,−1.6], constructs the atlas, habitat, botany and attachment hierarchy. `S:main.loft:14–32,40–55` caches visibility, bed and probes, rasterizes 718,332 vertices, resolves visible materials, then exposes the sensor. | `W:world.loft:25–26,43–77,79–108` moves the target to [−.21,1.29,−1.6]. `W:main.loft:18–26,32–55,58–73` separates direct, gather, bed and probes and submits 758,652 vertices. `W:coverage.wgsl:11–17,45–68` fixes the diameter collapse and dephases the host sampling. |
| `S:bake_light.wgsl:15–33` uses four sun and four sky tests with plant light sampled 42 mm above the root. `S:realtime.wgsl:12–33` uses scalar sky visibility, a 9% direct floor, lamp visibility, integrated flame and a refracted bed. | `W:stations.wgsl:3–11`, `W:bake_direct.wgsl:12–29`, `W:bake_light.wgsl:46–79` use four stem stations and up to 24×2 gather directions. `W:realtime.wgsl:9–29`, `W:cache.wgsl:35–108` resolve triangle light, including secondary hits. `W:surfaces.wgsl:45–105,325–334` adds a common crown opening, creek air and the wave-based film. |

Stock has real defects. Its live versus full category disagreement is 30.57%. Branch hit retention is 22.3%, rising to 69.4% with stride two. Moss retains 36 of 49,681 full hits. Correcting the trial residues alone gives just 42 → 55 live hits. Fern visibility disagrees by ≥0.5 at 39.4% of full fern pixels. Changing sky direction handling alone affects 24.77% of the image. The study measured a 40.35 mm peak stone/mesh reference error before masking. These figures compare **stock variants**, never v6 against v7. See [diagnosis, lines 34–90](../../2026-12-28_north_shore_diagnosis.md#L34-L90) and [Ravine notes, lines 36–49](../../2026-12-28_ravine.md#L36-L49).

### Five structural upgrades, each paired with the reason for the loss

**N1 · Restore a readable creek bend and give the shrine a clear silhouette.** In stock, the water narrows behind the rock, reappears as a cool thread between trunks and leads past the flame. Pale sky gaps, repetitive uprights and a bright boulder still compete. R6 seals the gaps with oversized trunks, horizontal spokes and a log. Its low eye pushes the far water behind that bar. The brightest shape at thumbnail size is often the yellow moss and orange foreground reflection. Cam 2 shows the log closing the corridor and the shrine cut off at right.

- Both hero lenses are 43°. `N:site_common.wgsl:68–82,318–349` places the eye at [−1.28,1.52,5.45], with 20 trees of radius .58–.92 m, 16–27 m high, small lean and four extra gap fillers. `N:world_passes.wgsl:217–235` spans 3.93 m across X at z≈−3.7. `S:types.wgsl:27–37`, `S:geometry.wgsl:46–67,193–198` distinguish a torn snag, hero, mid, thin distant and backdrop trees. Stock also has a crossing log. `W:geometry.wgsl:220–228` gives a useful later correction along the bank.
- Keep the near left trunk, break the remote wall into tapered age cohorts, include a split snag, root flares, side saplings and short broken limbs. Run the log down the cut bank with one wet end. Expose at least two separated reaches and one diagonal reflection. Keep cam 2 an upstream study. Aim cam 0 flame at normalized (0.62±.04, 0.40±.05), roof width 14–18% of frame, air gap around both eaves. Set camera by projection after moving the blockers. Reject a brighter disconnected foreground patch in a 160×90 review.

**N2 · Rebuild the load-bearing rock, timber and lantern at their actual screen scale.** Stock spends irregular geometry where a viewer can resolve it. Its live shrine rock is 48×28 cells, its two hero boles 128×32 each, and the lantern 7,680 quads after decimation (`S:types.wgsl:30–36`, `S:coverage.wgsl:11–19`). The ledged mantle, continuous fracture, rounded mouldings, tapered posts and lifted roof corners carry believable weight (`S:geometry.wgsl:68–96,119–135`). Stock's 0.16 top/base core taper, bark cavity and snag differ from the v7 0.56 taper and generic tubes.

- `N:world_passes.wgsl:86–105,108–189,191–214,304–354` spends 16×12 per boulder, 20×14 per trunk, 1,400 quads on the whole lamp. Clamped polar angles leave open rings. The sampled 14- and 23-cycle flutes alias to 6 and 3 cycles on 20 samples. The normal omits the second component. The hex modulation switches by band, band 8 replaces a .19 m ring by .085 m, several faces lack a connecting surface, posts are straight boxes and the flame is a lit-looking solid. A post overlaps the flame in the close plate. At cam 0, projecting the near post corners onto the flame plane gives roughly +8 to +67 mm against −27 to +33 mm of flame at y=1.42, anim=0. That is a section estimate, not a pixel count.
- Weld shared rings, explicitly close the oil cup, roof underside and stone poles, cut a shallow seat in the crown and bevel weathered corners. Keep a chipped four-lobed eave. Rotate the post set until cam 0 and 1 retain ≥85% of the isolated flame core. Give the two nearest trunks 64 azimuths, 32 height bands concentrated at the foot. Suppress unresolved harmonics on distant rings. Carry metric axis/circumference, fissure mask and roughness into the page lookup. Use a short density integral inside the flame envelope.
- `S:world.loft:43–64`, `S:surfaces.wgsl:70–118,168–195,198–234,236–295` filter pigment, occlusion, height and slope variance by pixel footprint, close the bark seam on whole .256 m repeats and separate raw rock, moss velvet, polished carving and wet film. `N:world_passes.wgsl:425–482,512–541,544–609` layers world noise, scaled karst on the carving, six approximate contact spots and boosted green cover. Protect exposed mineral faces under the ledge. Change roughness with water and unresolved slope. Confirm ridges catch a reversed key and stay attached to the rotating log.

**N3 · Give every near spray a parent, an age and a three-dimensional section.** Keep v7's curved 6×2 serrated wings and improved water-edge detail. The stock advantage is a finer hierarchy of scale. 84 near fern slots, including empty candidates, have 24 rachis quads plus 36 separate two-wing pinnae. The remaining 684 slots are view cards. Stock also seats croziers in actual crevices, turns a juvenile toward the creek, attaches leaves to canes and lays debris on sampled triangles (`S:coverage.wgsl:17–19,32–61`, `S:geometry.wgsl:220–247,282–345,383–433`, `S:prototypes.wgsl:27–95,138–155`). At 5.42 m an 8 mm pinna spans roughly **one** 540p pixel. More vein noise buys little.

- `N:world_passes.wgsl:637–687,692–785,797–844,891–942` pushes roots off the shrine without reprojecting, approximates the log separately, pairs moss cards .48 turns apart, places some fern crowns at literal XYZs, and calls one taro blade a shrub. The 355 upper boughs start .65–3.50 m from a trunk before an extra push. The other 76 float .55–1.90 m above soil. Ten similar spokes per site make shelves. Vines and blooms need visible supporting twigs. `:1003–1007` changes spent fronds by tint.
- Seat roots barycentrically, weld four-sided branches to the actual taper, connect lateral cedar sprays, alternate salal leaves on canes, break fern fans into unequal upright, recumbent and broken fronds. Keep aged, drooping pinnae and small litter visible on the rock rim. Resolve near geometry first, then preserve projected coverage with broad distant sprays. Share bend, organ seed and accepted mask across passes. `L:botany/gorge_flora.wgsl:310–321,349–365` currently switches bough coverage abruptly and recomputes a close mask from a moving world-cell hash after `N:world_passes.wgsl:951–976` accepts a different cut.

**N4 · Use one sun opening, real indirect color and a locally occluded flame.** The stock frame has cooler trunks, dark undersides, restrained moss and a localized flame. Its fern/bark contrast is actually weak. Under matched full surfaces the original, mist-only, aperture-only and combined ratios were .83, .74, 6.03 and 2.30. Aim for 1.8–3.2 in the new landmark masks, retaining bark texture. The [original retrospective ROI](../../2026-12-28_north_shore_diagnosis.md#L17-L26) cannot be reused at a different camera.

- `N:site_common.wgsl:364–390` adds two Gaussians and a creek term. The opening is projected to y=0, whereas `N:world_passes.wgsl:918–922` clears boughs at y=1. That moves the same ray by `length(L.xz)/L.y ≈ .816 m`. `N:site_common.wgsl:396–415,419–441` uses soft cap/floor blockers and .045 m normal plus .035 m sun offsets, large relative to shoots. `N:water_and_finish.wgsl:320–380` stacks mist, distant haze, halo and warm grade. The scored stock path has range-based focus and AgX density (`S:main.loft:55`, `S:film.loft:1–8`, `5bc5c4bb:stdlib/engines/sensor_preview.wgsl:5–12`), while v7 smooths high-contrast edges with four neighbors.
- Project **every** donor, twig and mist sample to one crown plane at 8.7 m using `p.xz + L.xz*(8.7−p.y)/L.y`. Center the aperture on that projection of the hero fern. Let the actual shadow map gate the sun. Sample sky and bounce at each receiver. Trace short analytic flame-to-post, cap and plinth occlusion for local spill. One cool distance veil, with the strongest warm light inside the firebox. Test hue separately in light and shade. Fern transmission `(.32,.41,.055) × (7.20,5.85,3.65)` already has R/G≈.961 before the grade (`L:botany/gorge_flora.wgsl:378,492–501`, `N:site_common.wgsl:16–18`).

**N5 · Make the creek reflect this forest and meet this bank.** Stock's range-bearing probes and refracted bed retain a useful moving sightline despite its inconsistent probe lighting and sealed foam map (`S:main.loft:26–37`, `S:realtime.wgsl:17–21`, `S:cache.wgsl:11–35`, `S:surfaces.wgsl:21–33,326–331`). V7 depth-rejects foreground refraction and shares wakes. Keep those strengths. Its reflection uses sine trunks, noise and an unoccluded power-12/38 lamp ribbon. The orange foreground competes with the source. Mist sees opaque depth behind water. Its two .24 m spills shade with a .42 m curtain argument (`N:water_and_finish.wgsl:116–134,137–214,267–270`). Cobbles use height+.018 m irrespective of slope, open 6×6 ellipsoids and an unrelated bank field (`N:world_passes.wgsl:322–344`, `N:site_common.wgsl:276–297`).

Use the §3 bank, wave and depth contract. Move the two spills into the waterfall draw. Match launch height, darken the submerged foot and retain a few rough silver glints along the bend. A moved trunk must move its reflected hit. A blocked lamp must lose its reflection. Check the close water edge against R6 before accepting the new forest.

## 2. Why the 8.5 Ravine still beats the 6.3 rebuild

The [approach](../../../out/studies/ravine-20261228/approach.webp) reads in three distances. An irregular, dark near wall opens onto a sliver of warm shore under a pierced buttress. The water carries the eye around it to a small bright fall in deeper green. R6 has a much larger central curtain, yellow foliage on a white wedge, a smooth right ramp, nearly vertical bare culms and a leaf fan across the pool. Cam 1 exposes the flat flowers and repeated fern strips. Cam 2 exposes floating-looking stones, striped under-water highlights and the white plunge column.

The [study map, lines 21–31, 49–70, 79–86, 98–102](../../../docs/research/ravine_deep_study/README.md#L21-L31) covers 27 captured WGSL modules plus two JS modules. Reuse the relationships between passes. The capture includes 2.3724 GiB in buffer descriptors and 728.26 MiB in texture descriptors, with no clean comparative M4 latency. The browser workload includes underwater, lens, simulation and adaptive resolution work well beyond these three above-water shots. Compare image quality at the stated views. Claim no equivalent simulation, source-language compression or measured residency ratio.

### Five structural upgrades for the approach

**R1 · Reframe the fall, pierce the arch and close the high canopy with geometry.** `R:ravine_common.wgsl:21–25,111–155` fixes a 4.95 m drop, 49° vertical FOV and almost horizontal sightline. `R:ravine_gorge.wgsl:54–104` builds two walls, a back recess and a swept curved tube terminating at (1.22,−.82,−10.75). Its nonperiodic noise in the angle can split the seam. A tube amid blocking shelves does not by itself ensure a visible opening. `R:ravine_botany.wgsl:140–168,469–497` places six crossing limbs but leaves the crown almost empty. `R:ravine_water_and_post.wgsl:324–353` integrates 20 steps then adds a second view-aligned bloom over the distant wall.

| Landmark, top-left normalized UV | Reference by eye | R6 projected from source | Proposed projection |
|---|---:|---:|---:|
| Brink center | (.465,.483) | (.4925,.3303) | (.4649,.4826) |
| Pool impact | (.465,.646) | (.4920,.5841) | (.4640,.6461) |
| Window onto rear bank | near (.575,.63) | hard to distinguish | (.5756,.6237) through world (2.45,.65,−11.1) |

Keep eye (−.10,1.40,4.35) and FOV. Set hero look-at (.71,2.63,−14.8), lip y=3.14, same fall x/z and impact x/z. I projected with `uv=(.5,.5)+(.5625·dot(r,d),−dot(u,d))/(2·tan(24.5°)·dot(f,d))` for displacement d. Rebuild the notch, lip and recess thresholds together. Nominal speed for a horizontal 1.25 m throw is `1.25/√(2·3.14/9.81)=1.5623 m/s`. Update the spray source and folds in `R:ravine_water_and_post.wgsl:181–203` too. Keep fall center within .02 UV and visible height .14–.19 frame. Frame a real background patch through a chipped rock bridge. Require ≥24×16 pixels of contiguous rear bank inside the aperture at 720p, with near rim and ≥.75 m depth discontinuity still evident under a ±.15 m dolly. Bend two interleaved crowns across the upper wedge. Leave a sunward slit outside the sightline. Remove the extra bloom. Reject ≥4,608 raw sky pixels per view.

**R2 · Recover the missing leaf area, then spend it on multiple life stages.** The biggest geometry error is numerical. `R:ravine_gorge.wgsl:36–45` emits only (0,0), (1,0), (1,1), (0,1). The moss, litter and canopy paths send these corners directly to `gf_eval_frond_blade` (`R:ravine_botany.wgsl:17–26,194–213,428–439,470–497`). At t=0 and 1 the envelope in `L:botany/gorge_flora.wgsl:538–549` is about .0078 and .00076, and `4t(1−t)=0`. Before serration and the 1 mm half-width floor they get <1% of nominal half-width. **(25,200 moss + 360 litter + 5,440 canopy) / 47,950 quads = 64.65%** sample no interior width. That is a count of submitted cells, independent of visible pixel share. Even six-segment ferns and palms use only the outer wings (`:215–237,269–292`).

Rebuild near rachises, offset pinnae, cupped taro, torn pendant palms, petiolate vines, short velvet shoots and the mix of spent and living leaves. Use midrib and midspan vertices, or genuine untapered support quads at distance. Give 12–18% of adult fronds a lower resting angle, missing leaflets, curled tips and dry roughness. Preserve one unmistakable straw pendant on the upper right and thin twigs against the light. `R:ravine_botany.wgsl:40–77,481–490,509–534,560–585` currently offsets some moss roots ~5 cm from rock, floats sprays away from limbs, cuts shadows at 8 m versus a high-canopy floor of 13.5 m, forces palm/culm light and tints intact blades brown. Bind shoots to the same habitat as the velvet. Reallocate quads before increasing count. Measure visible area, parallax and blockers in clay.

**R3 · Make the canopy cast indirect light in three dimensions.** At present `R:ravine_common.wgsl:391–415` fabricates openness from slit, height, wall and plunge terms. `R:ravine_gorge.wgsl:377–400` takes a maximum of measured shadow and procedural beach dapple. The branch/culm lighting bypasses shelter again. `L:lighting/ravine_canopy.wgsl:85–106,112–153` supplies reduction and evaluation math. Neither R6 schedule fills a grid. Use the real occupancy → axial merge → lit donor → directional gather in §3. Remove the direct floors and fabricated bounce. A blocked arch must darken while a nearby mossy donor still tints the underside. The inherited M6 separation is described in [Part 1](../../../docs/research/ravine_deep_study/01_materials_canopy_gi_and_wind.md) and [Part 4, lines 115–127](../../../docs/research/ravine_deep_study/04_terrain_botany_water_optics_and_camera.md#L115-L127). The smaller first-moment representation below is a proposed approximation.

**R4 · Move correlated surfaces, the static vertex field and repeated wave evaluation out of the gorge draw.** `R:ravine_gorge.wgsl:179–278,281–293` repeatedly evaluates neighboring noisy surfaces for both views. `:308–329,356–378,405–451` evaluates water even on high dry walls, both sand and pebble on the floor, procedural karst elsewhere, then OpenPBR/DFG, full habitat and a moss overlay. `L:materials/wet_habitat.wgsl:224–294,452–524,600–686` includes two 3×3 pebble searches and further gradients. `R:ravine_common.wgsl:345–377` adds three 12-band ring calls. R6's only load pass is DFG (`G:renders_r6/check_ravine_loft.json:1`).

Bake surface channels together. Cache the indexed chart corners once, reconstruct a cheap wet dielectric at runtime and evaluate each flowing height once per grid point. Retire the scene's generic OpenPBR import and DFG bake when this path replaces them. Keep a wet/dry witness under two keys. The testable prediction is **9.256 → ≤3.500 ms p95**, a reduction of ≥5.756 ms. Median 7.588 → 3.500 saves 4.088 ms. A literal five-millisecond median gain requires ≤2.588, the stretch target. Separate page-only and combined timings with identical geometry. No evidence attributes the whole gain to page fetches alone.

**R5 · Bank the shore into the geology and tie the pool optics to the water surface.** `R:ravine_gorge.wgsl:47–52,123–158,340–354` already seats 48 of 72 stones with centers .06 vertical radii above the continuous bed. But 10.6×19.8 cm floor cells cannot follow 8 cm-radius contacts. Contact darkening loops over four large boulders then adds noise. `R:ravine_water_and_post.wgsl:63–77,80–128,157–159` projects a single arbitrary 3.4–7.8 m reflection sample and adds a power-34 waterfall lobe. The later waterfall is absent from the sampled image. `L:materials/creek_waterfall.wgsl:199–209,317–350` adds wake height without its slope, then synthesizes unrelated caustic phases. `N:site_common.wgsl:252–273` also uses unequal ring height/slope gains and a camera-dependent height term.

Use fixed contact sites, closed irregular stones, real upstream sand collars, thin downstream scours, a broken gravel line and one projected return from the moving fall. Share the same tabulated crest and derivatives with wet film, refraction, caustics and glints. Preserve the green depth gradient and faint warm sand legibility in shallows. Check a pulse at a rock under moving light. The inherited ideas come from M7/M8/M20/M22 and the [single-impact test](../../2026-12-28_ravine.md#L61-L74). The proposed solution is analytic wave forcing with a sampled surface, bounded reflection tracing and a local refractive Jacobian.

### What the existing color measurements can and cannot tell us

I measured the R6 native cam 0 PNGs directly. For a reproducible screen, use display RGB codes with max≥35, HSV saturation≥.25, R>B, G>B and hue 45°–135°. Sort hue and take index floor(n/2). Windows are half-open in native pixels. These are **diagnostic medians** from selected image patches. The release masks in §4 use host identity and sun visibility.

| R6 | Frame median | Shaded-looking patch | Bright patch |
|---|---:|---|---|
| North Shore | 79.15° | [126,312)×[474,565), 16,733 pixels, **84.76°** | [590,765)×[353,404), 8,631 pixels, **65.50°** |
| Ravine | 79.09° | [110,210)×[106,190), 5,653 pixels, **83.85°** | [844,1004)×[25,128), 14,229 pixels, **66.55°** |

The [R6 report, lines 48–54](../../2026-12-28_ravine_north_shore_goal_report.md#L48-L54) reports ~84° overall, 61–67° sunlit, a 2.5% bright gap and ~58% edge detail. A different threshold, all channels ≥220 in the top 144 rows, finds just 3,385 bright Ravine pixels or .367% of frame despite the obvious gap. Neither whiteness nor a color range measures unobstructed sky. The scorecard's .1005/.1543 and .0763/.1051 sharpness figures also compare different native resolutions. R6 Ravine and the reference both reach 4.45 bits of entropy. These metrics cannot settle realism.

## 3. Shared pass graph and ABI freeze

[Loft philosophy §6](../../../docs/PHILOSOPHY.md#L155-L183) governs both scenes. **Zero campaign changes and zero added LOC in `crates/`.** The compiler and one generic runner stay intact. Use ordinary authored targets, schedule dependencies and explicit WGSL imports. No runner extensions, text replacement, hidden shaders, weakened checks, third-party assets or changes to v6. Every builder owns a distinct file set. Keep scene constants, cameras, habitat placement and overrides local. Keep reusable math and the two independent bake programs under `stdlib/`.

### 3.1 File ownership and public functions

These names are **proposed deliverables**. Paths are relative to `stdlib/`. Freeze argument order, channel semantics, entry-point names and target extents together. Signatures below omit bodies. All vectors use world metres, +Y up, seconds, linear radiance and unit directions pointing **toward** the light or eye unless specified. Texture parameters are read handles. Only entry modules declare bindings. Each E2 worker can validate against the unchanged checkout without another worker's unfinished files.

| E2 builder | Sole write set | May use read-only | Incremental unique-line allocation |
|---|---|---|---:|
| A, botany | `botany/rooted_sprays.wgsl`, additive extension in `botany/gorge_flora.wgsl` | `botany/cambered_leaves.wgsl`, `lighting/ravine_canopy.wgsl` | 225 |
| B, indirect light | `lighting/canopy_grid.wgsl`, `lighting/canopy_bake.wgsl` | `lighting/ravine_canopy.wgsl` | 190 |
| C, surface pages | `materials/habitat_pages.wgsl`, `materials/habitat_bake.wgsl` | `materials/wet_habitat.wgsl` | 225 |
| D, bank, optics and AA | `materials/river_interface.wgsl`, `render/shore_resolve.wgsl` | `materials/creek_waterfall.wgsl` | 220 |

No worker edits `INDEX.md`, other workers' imports or schedules. One integrator updates the index after both consumers compile. Use one spelling per import, with unique prefixes below. Avoid duplicating unaliased imports through different paths. Preserve the old `gf_*` interface and old consumers' output. Keep self-contained entry modules and check imported fragments through their actual roots. [Library index, lines 209–239](../../../stdlib/INDEX.md#L209-L239) lists relevant precedents. `L:botany/pnw_prototypes.wgsl:1–56,108–159` expects ambient helpers, `trunk_relief.wgsl:3–14` expects `rnd/grain3`, and `branch_weld.wgsl:1–22` describes a collar. Reuse their construction where it fits. Avoid pulling an unresolved prototype or BLAS hierarchy into a standalone shader.

#### A · Rooted geometry and a single leaf sample

```wgsl
struct RsPoint { p: vec3f, n: vec3f, uv: vec2f }
fn rs_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn rs_shoot(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn rs_bough(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn gf_shade_cut(family: u32, uv: vec2f, rest: vec3f, n: vec3f, v: vec3f, l: vec3f, sunVis: f32, sunRGB: vec3f, skyOpen: f32, bounce: vec3f, seed: f32, cut: vec4f) -> vec3f
```

Positions are root-relative at rest. Interpolate a nondegenerate local frame. `cell` is local, zero-based. `rs_frond` uses 24 rachis cells (4×6) and 20 pinnae × two wings × two spans. Pin each pinna root to the curved rachis, including after wind. Use `cambered_leaf` with zero tooth frequency contribution on undersampled strips (`L:botany/cambered_leaves.wgsl:1–20`). `rs_shoot` uses three divergent two-segment shoots. `rs_bough` uses four two-segment lateral sprays with attached bases. Each returns stable chart coordinates. Keep age attached to the organ. Reduce span or omit paired leaflets on damaged stems using the same deterministic seed in both passes.

The scene applies one parent bend and child flex via `L:lighting/ravine_canopy.wgsl:417–457`, with identical sampled positions for shadow and color. Derive normals from the deformed tangents. Pass `cut=(coverage,vein,edgeAO,wear)` from `gf_foliage_cutout_lod` once. Supply real mesh coverage 1 and anatomical vein coordinates for resolved pinnae. Factor the existing shading body so the compatibility wrapper can reproduce its existing seed and cut. The new path uses rest pigment, stable seed in [0,1), directional sky and the accepted cut. Give front/back diffuse and transmission a shared energy budget. Avoid changing the scene's white point to rescue one family.

#### B · A real, bounded diffuse bounce

```wgsl
struct CgLight { bounce: vec3f, visibility: f32, moment: vec3f, opening: f32 }
fn cg_addr(c: vec3u, dims: vec3u) -> vec2i
fn cg_center(c: vec3u) -> vec3f
fn cg_fetch(t: texture_2d<f32>, sm: sampler, p: vec3f) -> vec4f
fn cg_sample(b: texture_2d<f32>, o: texture_2d<f32>, sm: sampler, p: vec3f) -> CgLight
fn cg_sky(g: CgLight, n: vec3f) -> f32
@compute @workgroup_size(8,8,1) fn cg_reduce(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(8,8,1) fn cg_return(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(8,8,1) fn cg_gather(@builtin(global_invocation_id) id: vec3u)
```

- `canopy_grid` owns the struct and five functions. `canopy_bake` owns the compute entries. World minimum (−7.2,−2.4,−21.6), pitch .30 m, dimensions XYZ 48×40×96, centers `lo+.30*(c+.5)`. Tile Z in eight columns, `addr=(x+nx*(z%8),y+ny*(z/8))`. Fine 384×480, coarse 192×120 for 24×20×48. One invocation owns a cell. Clamp XY to texel centers **inside each tile**, interpolate adjacent Z tiles manually. `cg_fetch` makes two level-zero bilinear samples per field, clamped to the box. Roots use `cg_fetch(Opening,Linear,p).w` inside the box and 1 outside. `cg_sample` fades to the open-boundary result (zero bounce, visibility 1, moment (0,.5,0), opening 1) over the last cell. Never wrap into another slice.
- Scene `inject_cs` rasterizes no camera image. It gathers rest-space rock, bed, walls, open arch, trunk capsules and parent-aligned crown ellipsoids into each voxel. Use the same site definitions as the mesh. Cull by bounds, use four fixed subcell offsets for fractional occupancy, and use opacity scaled by the preaccepted macro crown area in Rest (§3.5). Build ≤128 major woody/crown proxies from shared parent records. Use union opacity `1−Π(1−αi)` in stable host order. Compute color by front-to-back weighting with the same remaining transmittance. Write the mean premultiplied RGBA over four offsets (±.25,±.25,±.25) cell units with positive sign product. Use the material’s mean linear diffuse reflectance for this injection. Include the void under the arch. Exclude moving microleaf detail, flame, mist and water. This is geometry-derived voxelization with coarse proxies. A painted height gradient fails the moving-blocker test.
- Reduce eight fine cells in xyz bit order with `ravine_merge_octant_12path`. Validate all 256 binary masks. A half slab gives 2/3, a checkerboard 1 ([notes, lines 88–99](../../2026-12-28_ravine.md#L88-L99)). For occupied donors, trace eight fixed upper-hemisphere directions through coarse opacity from outside their own cell, using the same upper rays as gather. Multiply the mean transmittance by unit sky and the **already premultiplied** Vox RGB. Store this **premultiplied** outgoing diffuse radiance in `Exitant.rgb` and fine opacity in A. Empty donors return zero. This first bounce excludes direct sun, which remains live.
- Gather 16 fixed antipodal directions, eight upper equal-solid-angle strata `y=(j+.5)/8`, azimuth `2.39996323*j` and eight negatives. Use voxel DDA from the next cell to the box exit, ≤184 axis crossings fine, ≤92 coarse. Stop at T<1/256. Accumulate `C += T·Exitant.rgb` before `T *= 1−α`. Pack `Bounce=(mean C,mean final T)` over all 16 and `Opening=(mean(T·d),mean(T))` over the eight upper directions. Map these to `CgLight` in exactly that order. Resolve tied DDA crossings in X,Y,Z order, sampling only cells with positive traversal length. Keep sky independent of donor RGB. Evaluate `cg_sky=clamp(.5*opening+dot(n,moment),0,1)`. Offset queries .5 cell along the facing geometric normal near solid surfaces. Coarse cells cannot resolve a moss crevice, so page cavity and real contact geometry remain necessary. No per-frame volume rebuild.

#### C · Periodic pages and physical footprint

```wgsl
struct HpSample { albedo: vec3f, ao: f32, slope: vec2f, rough: f32, height: f32 }
fn hp_read(a: texture_2d<f32>, s: texture_2d<f32>, sm: sampler, kind: u32, chartM: vec2f, footprintM: f32) -> HpSample
fn hp_habitat(p: vec3f, gn: vec3f, heightM: f32, opening: f32, moisture: f32) -> f32
fn hp_lit(m: HpSample, n: vec3f, v: vec3f, l: vec3f, direct: vec3f, indirect: vec3f, wet: f32) -> vec3f
@compute @workgroup_size(8,8,1) fn hp_seed(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(8,8,1) fn hp_filter(@builtin(global_invocation_id) id: vec3u)
```

`habitat_pages` owns the struct and pure functions. `habitat_bake` owns the entries. Page IDs 0–4 are stone, bark, velvet, sand, pebble. World periods in order are 1.024, .512, .256, .512 and 1.024 m. `Raw` holds height in metres, pigment driver, cavity visibility and roughness to the fourth power. Use a common periodic relief field per material including vein/pit placement. Wrap the lattice before hashing. For nonperiodic inherited specimens blend four translated evaluations with a smooth periodic join. Lift dry albedo from the same driver and cavity. Retain large bedding breaks, bark displacement and carving on the mesh.

Each page has a 400×272 slot starting at (400·kind,0). Use levels 0–5 with side `256>>level`. Relative padded origins are (0,0), (260,0), (260,130), (260,196), (260,230), (260,248). Write a one-texel periodic gutter on every side and zero unused texels. Directly box-reduce the corresponding `2^level` square of `Raw`. Re-difference the filtered neighboring heights over twice the physical texel pitch. Put linear RGB and AO in `Pigment`, signed dH/du, dH/dv, filtered roughness⁴ plus unresolved slope variance, and mean H in `Relief`. Clamp the third channel before the fourth root. Constant height has zero tilt. The multiscale principle comes from [M1–M3](../../../docs/research/ravine_deep_study/README.md#L79-L81) and `W:world.loft:43–64`. This design needs no dependent reads from an unfinished atlas.

Use `fp=2·zEye·tan(fovy/2)/(720·max(.15,abs(dot(gn,V))))` and `lod=clamp(log2(max(1,256·fp/period)),0,5)`. Filter manually between adjacent tiles using `textureSampleLevel(...,0.0)` at `(origin+1+fract(chartM/period)*side)/atlasSize`. Fade unresolved slopes toward zero beyond level 5. One chart for bark/bed, at most two weighted planes for rock, a second material only in the transition. Wet coat uses the common waterline, a bounded GGX lobe with water F0≈.0204 and attenuated diffuse. No per-pixel DFG integration, cellular searches or full procedural moss synthesis. Use the same cheap habitat probability on geometric normals for velvet and root acceptance, based on mean level plus persistent wake, spray and the opening. Retain the continuous film response separately.

#### D · Discrete interface, optics and AA

```wgsl
fn ri_bank(xz: vec2f, center: vec2f, radius: vec2f, flow: vec2f) -> f32
fn ri_level(w: texture_2d<f32>, xz: vec2f) -> f32
fn ri_slope(w: texture_2d<f32>, xz: vec2f, footM: f32) -> vec2f
fn ri_caustic(w: texture_2d<f32>, bed: vec3f, l: vec3f) -> f32
fn sr_hit(img: texture_2d<f32>, eye: vec3f, vp: mat4x4f, p: vec3f, dir: vec3f) -> vec4f
fn sr_aa(c: vec3f, west: vec3f, east: vec3f, north: vec3f, south: vec3f, valid: vec4f) -> vec3f
```

`river_interface` owns `ri_*`. `shore_resolve` owns `sr_*`. `ri_bank` returns a metric height delta. Use a smooth collar around normalized elliptical radius 1, rising by .14 of the minor radius upstream and scouring by .07 downstream, compact support at 1.6 radii. Limit aggregate lift near clusters, calculate positions from the unperturbed bed first, and evaluate normals after displacement. Seat closed stones on that final triangulated support. Concentrate floor knots to ≤4 cm in the near contact strip. Keep channel, wake and scour axes in world XZ. Do not apply a unit grid stencil to a sheared creek chart.

`Wave` samples `xz=(−6.35,−19)+.05*(i,j)`. Pack surface height including grade, wake and rings, foam seed, young fraction and wake excess in RGBA. Choose long waves that the 10 cm rendered grid resolves. Keep sub-grid ripples as filtered optical slopes. Use even lattice nodes for geometry. For local cell fractions (u,v) split along 00→11. If u≥v use `(1−u)h00+(u−v)h10+v·h11`, otherwise `(1−v)h00+(v−u)h01+u·h11`. `ri_level` uses exactly this triangulation. Reject outside the rendered footprint before sampling. Extend the nearest wet level a short distance onto its bank for wick film. Height is camera-independent. Derive slope from symmetric differences of the same Wave heights at ±.05 m or a wider filtered radius. Include wakes and grade. No separate phase table. One event location and birth tick drive rings, foam, spray and plunge.

Trace from the surface to a refracted bed tap with positive range behind water and submerged world Y. For sunlight back-project the receiver to a trial entry point using Snell refraction (1/1.333), correct once, and project neighboring entries to receiver height. For the resulting XZ map F estimate J with centered differences. Use `clamp(1/sqrt(det(J)^2+.013+.0096·depth²),.25,3)` on visible submerged direct light only. Test flat water at .5 m depth for gain near .992. Apply Beer absorption along the transmitted path once. This is a bounded single-branch approximation to M8. It misses multi-path folds.

For reflections, `sr_hit` returns hit RGB and positive ray travel in metres, w=0 on miss. Use at most eight projected range comparisons and two bisections. Reject invalid W, out-of-frame UV, origin self-hit and inconsistent crossings. Require an above-water hit for reflection. Fade uncertain edges to local GI/sky. Test the same analytic fall sheet or visible firebox as a separate ray candidate, choose the nearest unobstructed hit, and use shared emission. The later transparent pass cannot be sampled yet. `sr_aa` uses W/E/N/S validity weights, rejects cross-range and medium taps and limits neighbor mix to .35 along the edge. Use explicit loads and stable spatial sample positions. A full history pair would add 14.0625 MiB at rgba16f. Keep spatial AA for this allocation. A later TAA experiment must price previous motion, separate medium tags and per-tap rejection first ([Ravine notes, lines 78–84](../../2026-12-28_ravine.md#L78-L84)).

### 3.2 One schedule, two scene roots

This is the proposed source contract for `R:ravine_loft.loft`. Use the identical schedule in `N:north_shore_v7.loft` with the substitutions directly below. Use explicit targets for the atlas sizes and dispatch against the resource name. See `scenes/optics_aaa/bench/main.loft:12–20`, `crates/loft-passes/tests/targets.rs:162–184`, `crates/loft-passes/tests/use_wgsl_and_fuse.rs:144–151` and `crates/loft-passes/src/frame_pass.rs:45–54,169–210,387–435,494–501`. This is an Epoch 2/3 specification. It has not been compiled.

```loft
use wgsl "../../stdlib/materials/habitat_bake.wgsl" as pg
use wgsl "../../stdlib/lighting/canopy_bake.wgsl" as gi
use wgsl "ravine_loft.wgsl" as s

param anim: f = 0 in 0..1
param cam: f = 0 in 0..2
param dolly: f = 0 in -0.15..0.15
param probe: f = 0 in 0..5

target Raw: rgba16f 1280x256
target Pigment: rgba16f 2000x272
target Relief: rgba16f 2000x272
target Rest: rgba32f 512x384
target Roots: rgba32f 256x128
target Vox: rgba16f 384x480
target Coarse: rgba16f 192x120
target Exitant: rgba16f 384x480
target Bounce: rgba16f 384x480
target Opening: rgba16f 384x480
target Wave: rgba16f 256x512
target SunShadow: depth32f 1792x1792
target WaterLayer: rgba16f view
target FlowZ: depth32f view

schedule Main {
  sampler(Linear, address: clamp)
  pass seed_pages on load writes [Raw as RawOut] {
    dispatch(pg::hp_seed, Raw)
  }
  pass filter_pages on load reads [Raw] writes [Pigment as PigmentOut, Relief as ReliefOut] {
    dispatch(pg::hp_filter, Pigment)
  }
  pass rest_sites on load writes [Rest as RestOut] {
    dispatch(s::rest_cs, Rest)
  }
  pass inject on load reads [Rest] writes [Vox as VoxOut] {
    dispatch(s::inject_cs, Vox)
  }
  pass reduce on load reads [Vox] writes [Coarse as CoarseOut] {
    dispatch(gi::cg_reduce, Coarse)
  }
  pass return_light on load reads [Vox, Coarse] writes [Exitant as ExitantOut] {
    dispatch(gi::cg_return, Exitant)
  }
  pass gather on load reads [Exitant] writes [Bounce as BounceOut, Opening as OpeningOut] {
    dispatch(gi::cg_gather, Bounce)
  }
  pass seat_roots on load reads [Rest, Opening, Linear] writes [Roots as RootsOut] {
    dispatch(s::roots_cs, Roots)
  }
  pass waves writes [Wave as WaveOut] {
    dispatch(s::wave_cs, Wave)
  }
  pass shadow_terrain reads [FrameUniform, Rest] writes [SunShadow] {
    draw(s::solid_shadow_vs, s::depth_fs, vertices: 509952, cull: none, blend: opaque)
  }
  pass shadow_botany reads [FrameUniform, Roots] writes [SunShadow] {
    draw(s::leaf_shadow_vs, s::leaf_shadow_fs, vertices: 266400, cull: none, blend: opaque)
  }
  pass sky reads [FrameUniform] writes [ColorHdr] {
    draw(s::screen_vs, s::sky_fs, vertices: 3, cull: none, blend: opaque)
  }
  pass gorge_pass reads [FrameUniform, Rest, SunShadow, Pigment, Relief, Bounce, Opening, Wave, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::solid_vs, s::solid_fs, vertices: 509952, cull: none, blend: opaque)
  }
  pass botany_pass reads [FrameUniform, Roots, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::leaf_vs, s::leaf_fs, vertices: 266400, cull: none, blend: opaque)
  }
  pass water_pass reads [FrameUniform, ColorHdr as Opaque, SunShadow, Wave, Bounce, Opening, Linear] writes [WaterLayer, FlowZ] {
    draw(s::water_vs, s::water_fs, vertices: 194310, cull: none, blend: opaque)
  }
  pass waterfall_pass reads [FrameUniform, ColorHdr as Opaque, SunShadow, Wave] writes [WaterLayer, FlowZ] {
    draw(s::fall_vs, s::fall_fs, vertices: 27744, cull: none, blend: alpha)
  }
  pass finish_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ, SunShadow] writes [Swapchain] {
    draw(s::screen_vs, s::finish_fs, vertices: 3, cull: none, blend: opaque)
  }
}
```

**North Shore substitutions** — use `"world_passes.wgsl" as s`, `terrain_pass` for `gorge_pass`, 311280 in both solid draws, 149856 in both botany draws, 110160 water vertices and 960 fall vertices. Fold `water_and_finish.wgsl` into that root as an import. Eliminate duplicated globals and parameter overrides. Keep each scene's common file, siblings and new `site_cache.wgsl` local. Share only the contracts in §3.1. The roots import those pure helper files, their required dependencies once and `L:core/frame_uniform.wgsl:4–16`. Bake modules import their own pure helpers. No scene imports a compute root into its draw root.

**Scene entry ABI** — same spelling in each root. Each signature below is a declaration pattern. Substitute each listed entry name for its exemplar, with the same types and attributes.

```wgsl
struct SurfaceV {
  @builtin(position) clip: vec4f,
  @location(0) p: vec3f,
  @location(1) n: vec3f,
  @location(2) uv: vec2f,
  @location(3) @interpolate(flat) key: vec2u,
  @location(4) rest: vec3f
}
@compute @workgroup_size(8,8,1) fn rest_cs(@builtin(global_invocation_id) id: vec3u)
@vertex fn solid_shadow_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f
@fragment fn depth_fs()
@vertex fn leaf_shadow_vs(@builtin(vertex_index) i: u32) -> SurfaceV
@fragment fn leaf_shadow_fs(v: SurfaceV)
@vertex fn solid_vs(@builtin(vertex_index) i: u32) -> SurfaceV
@fragment fn solid_fs(v: SurfaceV) -> @location(0) vec4f
@vertex fn screen_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f
@fragment fn sky_fs(@builtin(position) px: vec4f) -> @location(0) vec4f
```

- `inject_cs`, `roots_cs` and `wave_cs` match `rest_cs`. `leaf_vs`, `water_vs` and `fall_vs` match `solid_vs`, with matching `leaf_fs`, `water_fs` and `fall_fs` per `solid_fs`. `finish_fs` matches `sky_fs`. `key=(material or family, stable host or organ ID)`. Wind moves p, leaving rest fixed. Project from the same deformed point in both draws. Clip degenerate slots and the luminous flame out of the sun draw before rasterization.
- Reserve `@group(0) @binding(2) var<storage,read> loft_params: array<vec4f>`. Slots are sorted by name after three environment records, per `crates/loft-check/src/prog.rs:125–146` and `crates/loft-passes/src/pipeline/stage0.rs:112–138,157`. Read X of 3,4,5,6 as anim, cam, dolly, probe. Set time to 6·anim seconds. Interpolate adjacent camera poses continuously with a normalized basis, and translate eye and target by dolly along camera right. Keep `probe=0` beauty. Verify each slot with one impulse after linking. No pass reads frame time or index. Keep the entire load graph invariant to those four controls. E504 protects cached clock reads (`frame_pass.rs:374–376`).
- `@group(3)` bindings in **zero-based order per root** are `pg=[RawOut,Raw,PigmentOut,ReliefOut]`, `gi=[Vox,CoarseOut,Coarse,ExitantOut,Exitant,BounceOut,OpeningOut]` and `s=[RestOut,Rest,VoxOut,RootsOut,Roots,WaveOut,Wave,SunShadow,Pigment,Relief,Bounce,Opening,Linear,Opaque,WaterLayer,FlowZ]`. Bindings are per entry after reflection. `*Out` uses `texture_storage_2d<rgba16float,write>` except RestOut and RootsOut use `rgba32float`. `SunShadow` and `FlowZ` use `texture_depth_2d`, `Linear` uses `sampler`, other inputs use `texture_2d<f32>`. Use `textureLoad` only for 32-bit channels and depth. Never request float32 filtering. Explicit LOD 0 for hardware-filtered reads. See `crates/loft-runner/src/bindings.rs:7–16,35–52`.
- The first eight dispatches execute on the first submitted frame. Custom `on load` has different accounting from the R6 DFG initializer (`crates/loft-runner/src/initialize.rs:177–198` and `encode.rs:445–451,676–723`). Workgroup counts XY in order are 160×32, 250×34, 64×48, 48×60, 24×15, 48×60, 48×60, 32×16. Live Wave is 32×64. One writer per output texel including pads. No atomics, workgroup arrays, inter-workgroup dependence or implicit derivatives. A site or sun-design change that affects structural occupancy starts a fresh load.
- Sky fills every pixel with `(linear RGB,0)`. Opaque surfaces replace it with `(linear RGB,length(p−eye))`. This preserves metric range at full precision. Shadow, opaque and water depths clear to 1 on first write, then load. The first depth-tested opaque water draw also clears WaterLayer to transparent black. The color-only R6 water draw cannot rely on that clear. See `crates/loft-passes/src/bundle.rs:321–335` and `crates/loft-runner/src/attachments.rs:112–148`. Refit sun bounds around receivers and upstream casters, including crowns. Replace every literal 2048 in PCF with `textureDimensions`. Start normal bias at .6 shadow texel, cap slope bias at two, check against small stems. Preserve stable world-aligned taps.
- For both wet draws discard behind `Opaque.a>0` by comparing metric ranges. Use FlowZ for mutual occlusion. Water writes resolved RGB and 1. Submit overlapping sheets and spray in stable far-to-near order for the rig, reject alpha <.02, write straight color and alpha with `blend: alpha`. The stored result is premultiplied over black (`crates/loft-runner/src/command.rs:280–285,310–318`). Compose `wet.rgb+(1−wet.a)·opaque.rgb`. Recover nearest wet range from hardware z as `near·far/((far−z·(far−near))·dot(ray,fwd))`, with .08/64 m R and .08/55 m N. Apply coverage-weighted air to each medium, integration capped at first hit, 12 deterministic stratified taps, then edge-aware five-tap resolve and one linear film transform to the sRGB host. Nearest spray depth approximates layered air. Reject obvious sorting pops on the dolly. No pass samples its own attachment.

### 3.3 Resource ledger per loaded scene

One sample, one physical mip, no persistence or ping-pong. Count all load scratch for the entire run. No relying on transient aliasing. The 3D field is tiled into D2 images because that is the authored allocation supported here (`crates/loft-runner/src/storage.rs:25–50,109–127,345–355`). The shader performs f32 math even for explicitly half-width storage.

| Images charged once | Extent × format | MiB |
|---|---|---:|
| Built-in Vis64 even when idle | 1280×720 rg32u | 7.031250 |
| Built-in DepthBuf | 1280×720 depth32f | 3.515625 |
| Built-in ColorHdr, sampled later as Opaque | 1280×720 rgba32f | 14.062500 |
| Idle built-in shadow pair with no stock shadow pass | 1×1 depth32f + rg32u | 12 B |
| One native color target | 1280×720 rgba8 sRGB | 3.515625 |
| SunShadow | 1792² depth32f | 12.250000 |
| WaterLayer + FlowZ | 1280×720 rgba16f + depth32f | 10.546875 |
| Raw | 1280×256 rgba16f | 2.500000 |
| Pigment + Relief | 2 × 2000×272 rgba16f | 8.300781 |
| Rest + Roots | 512×384 + 256×128 rgba32f | 3.500000 |
| Vox + Exitant + Bounce + Opening | 4 × 384×480 rgba16f | 5.625000 |
| Coarse | 192×120 rgba16f | .175781 |
| Wave | 256×512 rgba16f | 1.000000 |
| **Image payload** | **75,522,060 bytes** | **72.023449** |
| **Remainder to 75 MiB** | **3,121,140 bytes** | **2.976551** |

`crates/loft-ir/src/precision.rs:37–44`, `crates/loft-passes/src/bundle.rs:241–242,286–295,595–615` and `crates/loft-native/src/lib.rs:13,144–151` fix the stock formats, allocation and native output. Assume no stock shadow verb and a single offscreen host target. Reconcile every actual allocation including hidden scene tables, uniforms, inputs, step ring, query buffers and rounding. Keep a separate Metal allocation capture outside timing. Report resource byte totals and observed peak separately. Do not certify a physical peak from these descriptor bytes. Extra drawables, capture readback, driver heaps and pipeline caches need a labeled scope. If scene resources exceed 75 MiB, try 1664² shadows (−1.6875 MiB) and repeat the caster test. The offline JSON check prepares a 64×64 plan (`crates/loft-cli/src/main.rs:24–31`). It cannot certify 720p bytes. A 2048² default alone adds 3.75 MiB and breaks the current allocation.

**Storage buffers per stage** — every compute entry uses 0 additional + 2 fixed = **2**. Every vertex stage uses 0 + 2 = **2**. Every fragment stage uses 0 + 2 = **2**. Group 0 binds input and parameter storage in all three layouts, even when a pass reads neither (`crates/loft-runner/src/encode.rs:173–188`). No vertex/index buffers. Compute storage **textures** in schedule order are 1,2,1,1,1,1,2,1 and 1 for Waves. Both raster stages use zero. The busiest draw reads seven textures and one sampler across its two stages. `crates/loft-passes/src/telemetry.rs:26–32,63–72` excludes external tables from table bytes and excludes textures from the storage-buffer count. Expect `max_storage_per_stage=0` there. A zero does not mean zero allocated memory. R6's 47.67/33.58 MiB figures are narrower authored-image sums. Use a common scope for all comparisons.

### 3.4 M4 allocations and the critical path

I recomputed linear-interpolated p50 and p95 from 45 rows in `G:renders_r6/prof_ravine_loft.json:116–578` and `prof_ns_v7.json:103–565`, indexing p95 at 41.8 zero-based. R6 numbers below are measured pass intervals. The proposed columns are planning limits on warm pass p95, including any preceding scheduling gap. The sky row for N currently includes a copy. R6 N spills share the water interval.

| Warm interval, ms | R6 R p50 / p95 | R budget | R6 N p50 / p95 | N budget |
|---|---:|---:|---:|---:|
| waves | included elsewhere | .65 | included elsewhere | .55 |
| shadow_terrain | 1.027 / 1.118 | .42 | .163 / .183 | .30 |
| shadow_botany | 1.422 / 1.616 | 1.60 | .647 / .809 | 1.15 |
| sky | in finish | .22 | .188 / .311 | .20 |
| gorge_pass / terrain_pass | 7.588 / 9.256 | **3.50** | 3.965 / 4.695 | **2.90** |
| botany_pass | 1.965 / 2.702 | 3.05 | .658 / 1.223 | 2.10 |
| water_pass | .812 / 1.610 | 1.65 | .550 / .674 | 1.25 |
| waterfall_pass | .117 / .536 | .42 | in water | .20 |
| finish_pass incl. AA | 1.813 / 2.419 | 2.28 | 1.929 / 2.756 | 2.10 |
| Sum of allocations | | **13.79** | | **10.75** |
| Reserve | | **1.21** | | **1.25** |
| **Whole GPU frame** | **15.290 / 17.428** | **15.00** | **8.356 / 9.606** | **12.00** |

Each load pass has **0 ms warm**. Proposed cold GPU checkpoints in ms are seed 50, filter 120, rest 50, inject 120, reduce 5, return 75, gather 350, seat 30, totaling **800 ms** before the first normal frame. Measure first submission separately from pipeline creation. A full gather can cost up to 542,638,080 cell steps (184,320 × 16 × 184), which motivates early extinction. Check cold latency explicitly. No amortizing a startup miss into 300 frames.

A sensitivity check replaces each R6 gorge interval by 3.5 in its own measured frame. `p95(frame−gorge+3.5)=12.524 ms` leaves 2.476 ms for the rest of the changes. This optimistic substitution removes all gorge variance. The [water study §6](03_water_contact_caustics_aa_blueprint.md#L317-L345) preserves relative variance and prices an additional 2.45 ms, yielding 14.718 at a **3.0 median**. Aim for ≤3.0 median and ≤3.5 p95 together. Measure frame percentiles directly. Adding individual percentiles does not predict a percentile of the sum.

**Integration decision.** Use the [botany study §2](01_foliage_moss_bark_silhouette_blueprint.md#L94-L122) for anatomy and parent ordering and the [water study §§2–5](03_water_contact_caustics_aa_blueprint.md#L45-L93) for contact and optical controls. The executable scope here is one root atlas, one Wave, direct sampling of ColorHdr, bounded ray tests and spatial AA. A second full-size thin-coverage target plus 3 MiB fall crops would put this layout at 82.055 MiB. Avoid a second vertex cache, a shadow-only population or a parallel set of similarly named APIs. A worker proposing a substitution must give the removed bytes, pass time, changed declarations and retained tests together.

### 3.5 Geometry, records and line ceilings

`Rest` stores 98,304 two-texel records. Address texel `k=2·record+lane` by `(k%512,k/512)`. Lane 0 is world XYZ and integer-valued packed `256·host+material`. Lane 1 is unit normal and chart cavity. Reconstruct metric chart coordinates and neighbors by patch index. Use the same two triangles per quad as Wave. The invocations for a record's two texels evaluate the same stable site independently and write only their lane. Initialize every unused record to zero. Evaluate displaced positions and finite differences only during load. Reserve 97,280–97,407 for the ≤128 major proxies. Interpret those pairs as center/radius X and radii YZ/opacity/material for crowns, or endpoints, radius and material for capsules by fixed host range. Derive macro acceptance, opening cut and surviving crown area **before** injection from stable parent IDs. Clip crown bounds at the grid only during voxelization. Include high-canopy geometry in the actual shadow projection. Where the upper crowns would lie above y=9.6, lower their branches into the sampled volume or conservatively project their overlapping opacity into the top cells. Test the result from underneath. Never place an opaque ceiling across the box.

| Chart order | Quads per chart × repeats, in order | Total quads | Distinct chart grid corners |
|---|---|---:|---:|
| R floor, walls, back, arch, primary rocks, stones | 176×224, 80×120×2, 64×64, 48×32, 32×24×18, 12×8×72 | 84,992 | 88,543 |
| N bed, shrine rock, other rocks, cobbles, near trunks, other trunks, log, limbs, lamp shell, posts, flame envelope, snag and saplings | 128×176, 48×28, 16×12×17, 10×8×96, 64×32×2, 20×14×18, 48×20, 8×8×56, 64×32, 8×8×4, 12×10, 10×8×12 | 51,880 | 56,840 |

Count `(u+1)(v+1)` records per patch with seam duplication. Copy seam coordinates by modular indexing and use shared pole IDs. Assign enough longitudinal rings for the collar, cap and underside within those counts. Compute chart normals across true neighbors. Use duplicated hard-edge normals where a ledge requires them. Derive root positions on the appropriate final triangle with barycentrics, including the same diagonal. Never resample the ideal continuous host after tessellation.

`Roots` holds 16,384 two-texel records, width 256. Use root XYZ and length, then geometric normal and a seed integer <2²⁴. Zero length explicitly rejects a trial. Store placement choices by stable index, derive family and parent by range, and choose a repeatable tangent around the normal. Give each cluster the same parent bend at the attachment. For major crowns use the preaccepted parents in Rest. For microgrowth use the newly measured opening to accept, reject or relocate within the same habitat. This order prevents a dependency from Roots back to Vox. Static outcomes and rejection counts are part of the receipt.

| Stable root range in order | R slots | N slots | Quads per slot |
|---|---:|---:|---:|
| Resolved fern or divided palm | 64 | 40 | 104 |
| Mid-distance 6×2 sprays | 900 | 500 | 12 |
| Velvet shoots | 1,536 | 600 | 6 |
| Parent-attached boughs | 768 | 480 | 8 |
| Tapered 4×6 culms, forks or canes | 160 | 96 | 24 |
| Cupped broadleaves | 240 | 220 | 12 |
| Trailing vine segments | 288 | 120 | 8 |
| Stemmed blooms | 128 | 80 | 12 |
| Curled litter | 512 | 256 | 2 |
| **Roots / quads / vertices per projection** | **4,596 / 44,400 / 266,400** | **2,392 / 24,976 / 149,856** | 6 vertices per quad |

Draw both projections from the same ranges. The water uses even indices 0–254 and 0–510 inclusive, giving 127×255 cells in R. N takes coarse X indices 20–92 inclusive across 255 rows. Clip the dry exterior using the same bank and range test. R falls have 3×32×48+16 cells, N two lots of 80. Count every submitted vertex, including rejected candidates. R has 1,774,764 total vertex invocations across all scheduled draws and N has 1,033,398. Confirm by summing the scheduled counts at review.

**Count entire dependency unions.** Apply `G:build_scorecard.py:96–138` to file lists, trim each line, discard empty strings and deduplicate once across the union, including comments. Recount raw lines separately. Follow transitive Loft and WGSL imports and literal template dependencies. Include the source of each referenced module in full. Record file names, revision, sizes and counts. No moving scene logic to uncounted includes, minification or subtracting deduplication twice.

| Epoch 1 local census, raw / unique | R | N |
|---|---:|---:|
| Scene directory | 1,922 / 1,456 | 1,925 / 1,393 |
| Scene ∪ four nature files | 4,179 / 3,131 | 4,182 / 3,064 |
| Including frame and, where used, DFG declaration, DFG shader and OpenPBR | 5,087 / 3,891 | 4,207 / 3,082 |

The R6 shared set alone has 2,257 raw / 1,696 unique lines. Its 3,735 R-plus-library nonblank figure in the scorecard is a different count from the union. Adding all E2 work to R6 would fail. Reserve 1,696 existing shared + 860 incremental + 40 for frame and leaf helpers, leaving **1,400 R / 1,350 N** local targets. Conservative sums 3,996 and 3,946 leave 69 and 119 lines. Remove superseded equations, old bindings, unused wrappers local to the scene and DFG dependencies. Never break public compatibility to hit the ceiling. If a reusable implementation grows, reclaim it elsewhere in that same dependency union.

For N report the 2,253 working-copy scene comparator separately. A broader lexical walk from `main.loft` follows named `use stdlib::` and `use self::` modules and quoted WGSL paths relative to each source, including variants. I get 65 files, 6,363 raw / 5,352 unique for S and 70 files, 6,821 / 5,726 for W. This is a source reachability estimate, including template alternatives and excluding hidden engine internals. Publish both compared manifests with the final run. Require N to beat stock on both like-for-like scopes. R's denominator of 8,130 is captured WGSL, with different tooling and functionality. State that limitation next to the achieved ratio.

## 4. Work orders and acceptance

Use elapsed minutes from the charter start. Proposed checkpoints are minute 45 for interface freeze, 115 for library handoff, 195 for the dual-scene review and 240 for the final evidence. Preserve the last fully measured revision if a queue or broken build consumes the reserve. **All live operations below belong exclusively to the orchestrator in later epochs.** No Astra worker acquires the GPU, runs a render, pays for a cloud job or changes the compiler. Only Markdown goes under `agent_notes/`. Put binary evidence and per-lane check receipts under `out/astra_4h_ravine_ns/epoch_{2,3,4}/<lane>/`.

### 4.1 Epoch 2 · four parallel Astra 6.3 Ultra builders

Before release to the four owners, capture HEAD, current hashes of tracked, staged, untracked and locally modified sources, baseline receipts, adapter and tool identity. Respect the dirty tree. Give each owner the exact §3.1 paths and its own output directory. For later implementation lanes use the project's Cambium workflow and carry the frozen working inputs into each lane. Never overwrite the live v6 files to recover S. Preserve each receipt under the primary checkout before retiring any ephemeral lane.

| Sole owner | Implement and return | CPU falsification before integration |
|---|---|---|
| A | Geometry, seeded cut and backward-compatible shading in §3.1 A. Document the cell ranges and a sample root frame. | Enumerate all six vertices per cell over 32 seeds, young/mature/spent and four phases. No NaN or inverted frame, attachment error ≤1 mm, normal length error ≤.002, visible midspan width ≥60% of specified width on intact shoots. Count intentional collapsed tips separately. At 5.49/5.51 and 15.99/16.01 m the same 256² UV probe must have ≤2 percentage points coverage jump. Require identical shadow/color acceptance with identical input. |
| B | Grid sampling and three compute entries. Preserve inherited octant math. Ship empty, filled, slab, checker and colored-wall fixtures. | Check all 184,320 fine and 23,040 coarse addresses bijectively. Test XY edges and adjacent Z across column 7→0. Check all 256 octants within .001 after half storage. Empty volume gives zero bounce, opening 1, mean upper moment Y=.5, sky 1 for +Y and 0 for −Y. Surround a central air cell with black opaque neighbors and require opening and bounce ≤.001. Move a full roof from above to below that receiver and require opening to rise ≥.25. Recolor a lit donor without changing occupancy. Opening must be identical and adjacent green excess must change. |
| C | Five correlated pages and the footprint-filtered material reader, habitat and light functions. Provide per-level coordinates and fetch counts. | Enumerate all 30 rectangles with gutters, no overlap or out-of-bounds access. Constant-height slope zero, flat roughness error ≤.002 for roughness .4, periodic copies agree within one half-precision ULP. A sinusoid's discrete central derivative must match its filtered reference within quantization error. Verify slope variance rises when a checker disappears. Test opposing incidence directions, bark seam and equal dry/wet relief phase. |
| D | Displaced contact, interpolated level, slope, caustics, ray crossing and five-tap AA. Publish footprint and miss rules. | Compare 10,000 fixed world points against the actual two triangles and half-rounded nodes. Require ≤.1 mm functional level difference against the identical mesh, separate error vs continuous forcing. Tilted plane interior slope within .002 of analytic after quantization at a .1 m stencil on a low-amplitude fixture. Flat .5 m caustic 1±.02. Reject invalid UV, dry launch, self and foreground hits. A masked opposite-color tap has zero weight. Constant-color valid neighborhoods must survive unchanged. |

Use the [canopy and page study §§2–3, 6](02_canopy_gi_and_material_bake_blueprint.md#L534-L542) for physical controls, especially colored donor versus aperture, relief versus unresolved variance and matched interior detail. Its extra solid atlas, additional moments and table chains are independent cost proposals. The shared build uses the single grid and direct-from-Raw levels in §3. Keep the seam and occlusion tests even when the representation changes.

**Handoff at minute 115.** Each owner finishes the whole change before validation. Check pure files that stand alone and entry import graphs. Use a temporary, uniquely owned offline fixture in each lane's output directory to instantiate signatures, include bindings and exercise each pass against the proposed schedule. A and D call the pure helpers in fixture entries. B receives a known filled Vox and C writes both page outputs. There is no clock in any fixture. Only on CPU, run the following pattern with actual file paths, after all edits in that lane.

```sh
target/lab/loft wgsl-check --forbid-holes --json "$root"
target/lab/loft check "$fixture" --offline --json --precision f32
```

Check sources and transitive imports for template holes, `dpdx*`, `dpdy*`, `fwidth*`, implicit-LOD samples, subgroup order, uninitialized lanes, frame clocks and nondeterministic features. No new storage buffer, atomics or workgroup memory. Keep short fixture values, max errors, raw/unique deltas and ABI changes in the handoff. Offline compilation establishes binding legality. CPU reference arithmetic establishes expected outputs. Only the later Metal readback establishes that the shader produced them. Integrator checks the unchanged R6 consumers for compatibility, merges A–D in order, resolves the index once and freezes the shared revision. A failing dependency goes back to its sole owner.

### 4.2 Epoch 3 · separate roots, one verifier, one orchestrator

| Time | Exclusive work |
|---|---|
| 115–155 | R builder owns only `scenes/ravine_loft/`. Implement R1–R5, load-site atlas and shared bindings. N builder owns only `scenes/north_shore_v7/`. Implement N1–N5 and the same scene ABI. Both include the §3.2 diagnostic modes. Each writes its entire tree before checking. |
| 115–155 in parallel | CPU verifier owns only the E3 evidence folder. Reconstruct chart offsets, placement, projection and memory from source. Prepare masks and the timing parser against existing R6 data. The orchestrator prepares the frozen stock comparison and review manifest. No worker changes §3.1 files. |
| 155–165 | Validate both import roots with the E2 WGSL command and both actual scene entry files with `loft check "$scene" --offline --json --precision f32`. Check every remaining legacy consumer affected by A. Verify the actual resource and line manifests. |
| 165–185 | Orchestrator alone captures cold, beauty, probes, controls, motion, live timings and repeatability. Store light and camera overrides, revision, binary and shader hashes with every run. |
| 185–195 | Independent Opus review on randomized plates and motion. Publish measured misses, sightline evidence and isolated cost deltas for E4. |

**Static release gates.** For each consumer require successful exit, no diagnostics, exactly 17 authored passes, eight `on_load` and nine `every_frame` in dependency order. Every `l0_static.passes[].det` is true, every `shmem_bytes` is 0, no extra storage bindings, ≤6 storage buffers per stage including fixed layout. Every read has its scheduled producer, all resources match size/format and the two draw counts per projection agree with §3.5. Validate all chart offsets against capacity and final indices. Barycentric root-to-triangle and log-to-moss distance ≤1 mm at rest. Closed stone seams ≤.1 mm, no missing lamp annulus, 0 disconnected near fronds and 0 unsupported visible blooms. For small bank stones place centers within ±.15 vertical radii of final support and require a real triangle intersection. Check against final mesh on both banks. Record rejects by family and exposed area. A pass that clips most slots fails the visible coverage test.

Require a byte-identical pre/post manifest under `crates/` and stock v6, including staged and untracked files. Check the campaign diff separately from pre-existing work. Require zero campaign additions, edits, deletions or generated artifacts there. No changes to gates, runner, source archive or scored references. Validate §3.3 and §3.5 with exact byte and line counts from the integrated sources.

### 4.3 Live Metal protocol for the orchestrator in Epochs 3–4

The following are **future command templates**. Use the pinned binary and the machine's managed exclusive slot. Run each bounded capture batch under `tools/gpu_lock.sh` and every scored timing under `--zero-contention`. The wrapper passes its remaining arguments to `agent-build --gpu` (`tools/gpu_lock.sh:7–15`). Verify the managed wrapper is present. Never compare shared or contended clocks to the exclusive run.

```sh
tools/gpu_lock.sh --zero-contention --cpu-cores 2 --mem 2 target/lab/loft profile "$scene" --precision f32 --variant det-only --size 1280x720 --warmup 30 --frames 300 --time 0 --set cam="$cam" --set anim="$anim" --set dolly=0 --set probe=0 --timestamps immediate --json "$receipt"
```

1. First isolate startup with a new load and `--warmup 0 --frames 2`. Verify eight active cold passes and none of those active on frame two. Record device load, first-submit pass times and whole-frame times separately. Confirm identical startup outputs across camera/time changes with probe fixtures. A changed camera must never rebake static geology. Test no stale wet pixels after a camera cut in a reused instance.
2. Repeat the archived 45-frame setup for continuity. Score 300 measured frames after 30 warmup at cam 0,1,2 and anim 0. Repeat hero at anim .5, then cam 0 anim 0 again. These are fixed-pose timings. The frame clock alone does not advance this shader. Measure a continuously changing sequence separately when the host can drive the slots. Use the slowest valid p95 across the scored receipts. Record adapter exactly Apple M4 Metal, backend, resolution, variant, f32, timestamp mode, control medians, frame counts and `contended=false`. Keep all invalid receipts, reacquire cleanly and label timeouts as missing. A CLI success exit alone passes no timing gate.
3. Parse `gpu_frame_ms` directly. Require finite positive samples, valid timestamps, matching frame counts and no dropped rows. Report both the historical linear p95 and CLI nearest-rank p95, gating on the larger. Map `gpu_pass_ms` via the ordered active plan, `frame_stamps[].timestamp_required` and zero placeholders for skipped work. Fail unexplained width or order mismatches. Cross-check active interval sums against frame time. `crates/loft-native/src/lib.rs:72–82` measures successive end deltas. `crates/loft-cli/src/profile.rs:17–58` emits the full pass list. `G:build_scorecard.py:288–315` computes only per-column medians and assumes direct label alignment. Do not mistake a cold column or shifted label for `gorge_pass`.
4. Preserve the same camera, geometry, exposure, sun, wet mask and anim across controls. Use the offline-frozen final chart with procedural surface evaluation, then pages only, then pages plus cached vertices, then shared Wave. Price each whole-frame and gorge delta and include the cost transferred into Waves. Isolate GI with constant neutral fields at identical direct visibility. Test a moved blocker and a moved trunk, plus the AA-on versus AA-off silhouette. Capture controls in separate evidence fixtures or snapshots outside the shipping directories. Run all scored receipts from the unmodified final build.
5. Require R `gorge_pass` p95 ≤3.500 ms and whole p95 ≤15.000 ms. Require N terrain ≤2.900 and frame ≤12.000. Report all other §3.4 misses and their draw on reserve. Measure actual displayed frame pacing over a continuous run before claiming sustained 60 FPS. Reprofile stock S under the same lab toolchain, size, time zero and variant, from an isolated revision if compatible. Keep stock's native rig. If stock cannot run the same configuration or loses determinism, publish the limitation. Claim “faster than stock” only after a matched clean p95 win. The 6.5 score contains no timing evidence.

### 4.4 Visual, physical and temporal gates

**Diagnostic protocol.** Use fixed overrides and separate captures, no extra targets in the timed build. For probe outputs bypass grade, AA and mist. To carry a byte through the sRGB output use inverse sRGB on its normalized code and validate a round-trip ramp. Keep the same accepted coverage, depth and range path. Detect water from the normal wet alpha, preserve its coverage even when it hides a label and flag any wet pixel separately. For underlying geometry diagnostics, read the opaque layer before wet compositing.

| probe | Contents | Decision |
|---:|---|---|
| 0 | Beauty with final grade | Timings, score and display hue |
| 1 | R class byte, G PCF sun fraction, B wet coverage byte | Sky, living tissue, exposure cohorts and wet exclusion |
| 2 | R,G low/high bytes of stable host, B absolute geometric N·L | Attachment, aperture, exposed/backlit separation and ROI alignment |
| 3 | RGB unit-scale diffuse bounce in linear display mapping, no sun | Green donor and receiver leak test |
| 4 | R opening, G cavity, B wet-film weight | Roof, contact and wet-band continuity |
| 5 | R,G packed first-hit range rounded to millimetres, B wet hit flag | Reproject features and test medium boundaries |

Assign class 0 sky, 1 mineral, 2 bark, 3 lamp stone, 4 flame, 5 soil, 6 spent leaf/litter, 7 bloom, 8–15 living family IDs plus eight following `L:botany/gorge_flora.wgsl:327–329`. Label velvet turf separately as 16. Stems inherit bark. Reserve 17 for nonliving clutter. Use the unrounded range sentinel internally for sky, and a separate wet flag for any positive wet coverage, including values below one byte. Tag wet pixels with at least one code in probe 1. Preserve the signed side of the leaf in the host manifest where available. Confirm no diagnostic changes the silhouette.

**Green in light and shade.** At native resolution pair each untouched sRGB beauty with its masks at the same camera/anim. Select living leaf tissue by class, omit wet overlays, dead blades, wood and petals, and measure turf separately. Erode class boundaries by one pixel. Define shade by PCF ≤.20, sun by PCF ≥.80 and |N·L| ≥.35. Split out transmission for reporting. For HSV hue discard only near-gray or unmeasurably dark pixels (S<.10 or max code <20). Report their count and fraction. No hue preselection. Use circular median minimizing total wrapped absolute distance in degrees, with the lower angle breaking ties. Publish pixel count, median, 10th/90th percentiles and per-family results. **Require 78°–86° in shade and independently 78°–86° in sun for both scenes** at cam 0,1,2. Require ≥512 valid pixels per cohort and ≥70% measurable among selected pixels. An undersized cohort is unverified. Also inspect a bright fern or palm crop to catch a yellow species hidden by abundant cedar. Correct direct/transmitted balance at the leaf, never recolor the complete frame by hue selection.

**Visibility and composition.** Count `class==0 && wet==0` over all 921,600 raw centers, before haze. **R <.5% means ≤4,607 pixels**, all views and sampled phases. Report the largest connected opening and top-fifth count. Inspect three depths of foliage at the former wedge. An opaque flat screen filling the hole fails. Verify the R1 brink, impact and through-window projections. Compare upper-canopy clay coverage to R6 with identical camera matrices, check spent ratios by accepted adult IDs, and require the pendant and separate leaflet shadows to survive a side step. For N1–N4 compare the isolated flame against the post-occluded mask, reveal two water reaches and read the roof and the fern without a highlighted foreground distraction. Use mean linear luminance ratio of the same hero fern and adjacent bark host masks, excluding sky, wet and lamp, to test the 1.8–3.2 aim.

**Physical witnesses.** Under a roof, changing only donor color must change bounce while preserving opening. Move that roof and require an opening change. Rotate the sun and check that wet relief changes highlight side without drifting pigment. Over submerged receivers require a localized moving caustic that disappears with the sun blocked. On a single impact, compare the ring crest, wet edge and displaced vertices over a cycle. No duplicate ring phase or rising dry halo. Require first reflected trunk, lamp and fall hits to follow the corresponding moved or occluded geometry. Record hit fraction and misses in the visible pool, including offscreen limitations. A fixed warm streak or white vertical column fails. Inspect cam 2 for intact pebble contact under grazing water. Verify AA does not erase v7's serrations or smear the waterline across rock.

**Motion and repeatability.** Capture each hero twice from fresh loads, plus A→B→A with B=(cam 2, anim .5). Compare decoded lossless RGBA and record same-machine hashes. Require zero changed bytes at identical settings. Verify a reused-instance cut separately where supported. Freeze anim and take 13 evenly spaced dolly poses from −.15 to +.15 m. Then freeze camera and take 13 anim samples from 0 to .2. Require nonzero motion at tips and waves, stationary roots, no popping visibility classes away from true occlusion, and zero one-frame flash of uninitialized targets. Compare a matched static interior using range reprojection, rejecting host changes, >2 cm depth discrepancies and wet pixels. Report p95 absolute linear-luma residual against a matched R6 control. Target ≤.025 and no regression. Compare AA on/off on a thin silhouette sequence at equal framing. Require ≥20% lower temporal RMS on the traced edge with ≥90% of resolved leaflet coverage. Inspect disocclusions separately so a validity mask cannot conceal halos.

**Review set.** Save final stills as WebP q95, motion as SVT-AV1 MP4 preset 10 CRF 42, and pixel tests losslessly. Show native heroes, cam 1 details, cam 2 water/upstream, dolly, a 160×90 read and actual crops. Use `G:build_scorecard.py:501–534,696–723,792–817` for the historical controls. Match to 960×540 first, extract exactly 220×220, then bicubic to 512. R centers (.50,.44), (.24,.72), (.76,.74). N centers (.48,.54), (.56,.78), (.24,.62). Stock shrine (.50,.56). Add annotated landmark-matched windows after reframing and native 1:1 crops. Keep every original fixed window visible. Report the actual source dimensions. Measure texture contrast on matched material interiors using linear-luma RMS of Gaussian σ=.7 minus σ=2 divided by max(.02,mean luma). Target +20% over R6 without increased static flicker. Do not maximize sharpened noise.

## 5. Epoch 4 · decide on evidence and preserve a promotable revision

**195–205 minutes.** Orchestrator obtains independent Opus judgments before disclosing labels, prior scores or the intended winner. Present the same dimensions, ordering randomization and matched fields of view. Use separate ballots for the original hero comparison and full three-view robustness, as stock lacks the same three-view pack. Ask for a 0–10 overall score, preference, confidence, strongest remaining visual defect and its image coordinates. As a diagnostic also score composition/depth, geometry/scale, material/contact, light/color and water/motion equally. Never replace the independent overall number with a calculated uplift. Keep the historical scores distinct from the new blind anchors.

**205–223 minutes.** Assign four bounded corrections. R owner takes visibility, arch or attachment misses in R only. N owner takes silhouette, corridor or scale misses in N only. Shared owner takes the single largest measured transport, page, botany or water defect, in its frozen shared module only. Verification owner reproduces the failure and controls in E4 evidence only. Any ABI change requires a synchronized recheck of both consumers. Prioritize by the first failed observation.

| Observation | Controlled response |
|---|---|
| Det, byte repeat, binding, memory or LOC gate fails | Quarantine the revision. Resolve ordering, address/clear error, duplicated resource or redundant source. Recheck before judging color. |
| R sky or arch fails, or N shrine is illegible | Move a physical crown, jamb, log or camera. Rerun clay and projection masks before shading. |
| Direct hue fails while shade passes | Retune transmitted RGB and its direct energy split on the failed family. Preserve indirect, sun direction and film. |
| Gorge exceeds 3.5 | Split page-only, static geometry, Wave and caustic controls. Restrict the second chart to slope transitions and refractive work to submerged sunlit areas. A startup-ray change saves no warm draw time. |
| Botany or shadow overruns | Count rejected slots, overdraw and attachment area. Reassign hidden trials to silhouette gaps or reduce subpixel geometry with preserved coverage. Protect the visible canopy casters. |
| Water or finish overruns | Check screen footprint, early miss rejection, fog range and coverage first. Shorten searches only with witness hits retained. Any target or count change updates the ledger. |
| Score still trails despite passing metrics | Revisit the cited image coordinates at thumbnail, crop and in motion. Record a miss if no structural correction clears a fresh blind review. |

**223–240 minutes.** Freeze one revision. Repeat both offline graphs, resource audits, all views, clean timings, lossless repeats and independent blind review on those exact hashes. Store the final scorecard, manifests, references, masked counts, per-frame receipts, diagnostics and rejected runs under the evidence root. Include a row for every gate with baseline, target, observed value, artifact and pass/fail/unverified status. Report each scene independently. Declare dual-scene success only when both clear ≥7.8, N also beats stock head-to-head by ≥1.0, all hard gates pass, and no required evidence is missing. Preserve a good single-scene result even when its partner misses. Reserve the 8.5 claim for an actual independent result at that level.

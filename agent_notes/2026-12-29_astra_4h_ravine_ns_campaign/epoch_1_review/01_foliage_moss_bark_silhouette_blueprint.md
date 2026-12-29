# Foliage, moss and bark silhouette blueprint

**Astra E1-1 · 29 December 2026 · Epoch 1 design for both scenes**

**Build the silhouettes once.** Generate a compact table of opaque, two-sided rest triangles on load. Project the same bent positions into the sun and eye. Spend geometry on the edge of the mat, independent leaflets, axils and folded blades. Keep the interior of a cushion in the material. Keep the two scene layouts separate. All proposed changes belong to authored WGSL and Loft, with **zero changes to `crates/`**.

The first fix is a sampling error. In Ravine the 5,440 canopy quads, 25,200 moss quads and 360 litter quads all miss the middle of their tapered blade. **31,000 of 47,950 quads, 64.65% of the draw, sample only its two narrow ends.** Increasing their count makes more thin lines. North Shore samples a midsection but the whole fern still owns one pair of wings. Replace both paths.

| Decision or gate | Ravine Loft | North Shore v7 |
|---|---:|---:|
| R6 independent score → campaign target | 6.3 → 7.8–8.5+ | 6.0 → 7.8–8.5+ |
| R6 whole frame p95, M4 Metal | 17.428 ms | 9.606 ms |
| R6 paired shadow + botany p95¹ | 4.159 ms | 1.987 ms |
| Proposed beauty + shadow vertex invocations, including wood | 288,348 + 194,412 = **482,760** | 271,428 + 216,720 = **488,148** |
| Added resident table | 6.062 MiB | 5.639 MiB |
| Required steady-state p95, both draws together | ≤3.0 ms | ≤3.0 ms |
| Required whole-frame p95, 1280×720, f32, det-only | ≤15.0 ms | ≤15.0 ms |

¹ Recomputed from the 45 frame rows, including outliers, in [Ravine](../../../out/ravine_north_shore_goal/renders_r6/prof_ravine_loft.json) and [North Shore](../../../out/ravine_north_shore_goal/renders_r6/prof_ns_v7.json). R6 v7 charged its woody geometry to terrain. The new count and timing envelope explicitly include it. **Only the R6 GPU rows are measured.** The projections, color checks and budget arithmetic below use CPU math and saved images. No candidate code, compilation, GPU work or candidate scores in this epoch. The stricter limits in this brief govern over the charter's 16 ms and lower v7 score range.

## 1. Code-level root-cause audit

### Evidence and notation

Line numbers refer to the working files inspected in Epoch 1. The base HEAD is `0f1bccbf`, with scene and library files also present outside that commit. The following short names identify the exact sources throughout.

| Key | Source |
|---|---|
| M, study | [gpu20.wgsl](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl), [deep study part 4](../../../docs/research/ravine_deep_study/04_terrain_botany_water_optics_and_camera.md) §§1.1–1.5, 4.3–4.4 |
| R, G, C, RP | [ravine_botany](../../../scenes/ravine_loft/ravine_botany.wgsl), [ravine_gorge](../../../scenes/ravine_loft/ravine_gorge.wgsl), [ravine_common](../../../scenes/ravine_loft/ravine_common.wgsl), [ravine_water_and_post](../../../scenes/ravine_loft/ravine_water_and_post.wgsl) |
| N, S, NP | [world_passes](../../../scenes/north_shore_v7/world_passes.wgsl), [site_common](../../../scenes/north_shore_v7/site_common.wgsl), [water_and_finish](../../../scenes/north_shore_v7/water_and_finish.wgsl) in v7 |
| F, W | [gorge_flora](../../../stdlib/botany/gorge_flora.wgsl), [wet_habitat](../../../stdlib/materials/wet_habitat.wgsl) |
| P6, G6, V6 | [v6 prototypes](../../../scenes/north_shore_v6/prototypes.wgsl), [geometry](../../../scenes/north_shore_v6/geometry.wgsl), [coverage](../../../scenes/north_shore_v6/coverage.wgsl) |
| Report, score | [R6 report](../../2026-12-28_ravine_north_shore_goal_report.md) 18–26, 30–54, [scorecard](../../../out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md) 5–11, 19–44, [instrument](../../../out/ravine_north_shore_goal/build_scorecard.py) 96–110, 296–315, 418–459 |

The [Ravine reference](../../../out/studies/ravine-20261228/approach.webp) has bright gaps between substantial sprays, distinct strap leaves on a ledge, exposed broken stone and a clear waterfall. In [R6 cam 0](../../../out/ravine_north_shore_goal/renders_r6/ravine_loft_cam0.png), inspect the upper opening around (625,45), right palm (820,100), repeated fringe (270,160) and straight green edge on sand (1090,530). [Stock v6](../../../out/studies/north-shore-20261228/live.webp) shows layered woody understory and irregular trunk rims. [R6 v7](../../../out/ravine_north_shore_goal/renders_r6/ns_v7_cam0.png) has horizontal fans suspended among the boles, a dark comb at lower left, a conspicuous trunk at (175,210) and a bright blanket below the lamp. Preserve the creek corridor and the flame.

Separate three observations. The report's ~58% fine detail is the independent audit. The score's gradient RMS is 0.1005/0.1543 = 65.1% for Ravine and 0.0763/0.1051 = 72.6% for NS, at unlike native resolutions. On a common 960×540 grid (Pillow BOX resize of the RGB PNG, unchanged reference WebP, encoded Rec.709 luma, same first differences) I get **0.10346 / 0.15432** and **0.07616 / 0.10509**. Neither gradient ratio isolates plants. The reported aggregate 84° can coexist with a yellow sunlit tail. The instrument measures green RGB predicates and whole-image white above .97, with no sun/shade or top-sky diagnostic.

### What the capture establishes

In equations below, `S(a,b,x)` means `u²(3−2u)` with `u=saturate((x−a)/(b−a))`, including decreasing ramps as in M:29–31. In new WGSL use ascending `smoothstep` and `1−smoothstep` for descending transitions. Lengths are metres, angles radians except for labeled hue, +Y is up. All vector products are componentwise unless marked dot or cross.

* **Mesh boundary.** M:`Vertex` 955–969 supplies position, normal plus flexibility, tint plus material code and UV. `shadowLeaves` 977–984 and `geometry` 1070–1076 consume triangles. `botany` 2127–2139 shades opaque leaves. `terrain` 2064–2072 and `geology` 2080–2091 carry displacement separately to recover rest coordinates. M has no ordinary canopy graph, vine-growth solver, taro tessellator or fern leaflet generator. [Vegetation study 13–21](../../../docs/ravine/vegetation.md#L13) records that limit. The geometric constructions below are Loft designs. [Frame 3 draw census 45–55](../../../docs/ravine/architecture.md#L45) gives 80,521,515 botany and 4,178,862 moss **index references**, distinct from unique vertices. Replicating that workload would miss this brief.
* **Motion.** M:`branch`, `leafLoad`, `blade` 906–952 and study 132–148 use two times. For aerial moving leaves, `k=w²`, `flex=k` for kind 3, otherwise `.661k+.339w`. Shift is `air.xyz + flex*(wave + (−.002,.012,.004)*twist) + k*push`. At the node relative flex vanishes and common air displacement remains. `previous = shift_old−shift_now`. M:1074 turns N as well. A rigidly moving support must carry the child before its own flutter.
* **Species.** M:`leafColor` 2134–2139, 2230–2247 decodes `code=round(tint.a)&255`, `mat=4` if `(code&135)==129`, otherwise `code&7`. Palm 0 and bamboo 4 have longitudinal fibers. Fern 5 is **Asplenium**, a continuous leathery blade. For signed width `u=2uv.x−1`, `x=|u|`, `t=uv.y`, `a=fract(7.07 seed)`, M:2265–2281 uses `fan=t−(.076+.033a)(x−.18x²)(1.07−.341t)` and `phase=(41.4+19.2 seed)fan+.346 veins.x+.23u+.23 sin(21t+5 seed)`. M:2376–2399 puts sori on mature undersides and adds `.357 ridge+.29 spores` to thickness. Bamboo gets `.276+.19 near*rib` and roughness `.307+.135 seed` at 2468–2477. The hanging aerial root's papery peel and transverse lenticels use anisotropic domains (9.7,1.43,9.7) and (4.09,13.2,4.09) at 1824–1834. The waxy stem response at 1835–1841 uses `.317+.118 wax`. These are material clues.
* **Leaf light.** M:2304–2317 uses the signed UV determinant to recover a local frame. M:`cuticle` 2109–2125 sums three sky half-vectors with `exp(−[(4.46 H·T)²+(1.734 H·B)²]/max(.002,(N·H)₊²))`. M:2373,2480–2505,2527–2546,2575–2586 gives waxy transmission `Tλ=exp2(−(1.43,.787,1.52)(wall+.32 necrosis)fade) max(.061,.86−.36 thickness)` where absorption is active. With view-facing normal and signed `l=N·L`, direct is `.78 base*pigment*max(l,0)`, back is `(1.38,1.13,.58) base*Tλ [max(−l,0)+sat(−V·L)^5]`. Ambient samples ±.17 N on opposite faces. There is no hue guarantee in this model.
* **Fallen material.** M:`rachis`, `leafMargin`, `layLeaf` 773–805 vary left and right damage independently. Margin taper is `sin(πt)^(.58+.16curl)(1.24−.49t)`. Cupping includes a signed bank and quadratic edge roll. `drift` 1031–1068 is a floating-leaf path, 40×10 lamina plus 6×6 petiole quads. Its 2,616×192 vertices alone exceed 500k. Transfer the curvature to grounded litter.
* **Moss.** Study 170–174,187–199 gives the right division of labor. Check M:`habitat` 1446–1457, `shadeRock` 1572,1614–1626 and `shoot` 2697–2785 for details. Write `w=weather, L=large, m=micro, g=breakup.b−.5`. Then

```text
P = moisture + .51(w.r−.5) + .43(w.g−.5) + .32(L.g−.48) + .47(m.r−.5) + .16(m.g−.51) + .112g
scour = outwash*(.059 + .276 S(.73,.19,Ny) + .181 drips.r)
shear = .13 S(.34,.74,L.g) + .47(ridges.b−.48)
bed = S(.286,.479,P−.107wet−scour−shear) * S(−.057,.207+.09creek,waterline+.078w.g)
```

The rock takes tint.g and local wetness. Dry rosettes take squared root moisture and rain.wet at fixed scale 1.52. Height multiplies by `mix(.212,1.121,bed)(1−.243 stress)(1.09+.906 group)` with .27 mm burial. Low bed can still grow. Feather and spore return before habitat at M:2716–2717. The rock velvet shifts its tip sample by `.027(m.r−.51)(V−N(N·V))`. It cannot cross the silhouette.

M:2697–2733 expands nine 12-vertex leaves for indices 0–107. Angle is `6.283 seed+2.39996323 j+.611 phase`. Odd nodes use `bend=t²+(1−detail)/36`, the adjacent coarse chord. Roots below −.07 switch to an aquatic path. M:`feather` 2614–2662 uses 13 triangular rings plus 24 eight-vertex pinnae, 231 vertices starting at 108. For height `h=(.019+.062uv.y)size`, spine `C=P+h(base*s+fall*s²)−.00057N` and leaflet point `C+h span(arch*t+bend*t²+width(.128 rib*across+.069 outward))`. M:`spore` 2666–2695 starts at 339 with five sides, a hooked neck turning by `(1.145+1.141 salt)s⁵` and an eight-sample urn profile. M:`mossWind` 2599–2612 adds common air plus `(.041,.011,.057)flex*air.w`. M:`moss` 2786–2827 separates substrate axis from shoot normal and uses fourth-power grazing hair.

**Wood and rock.** M:`solid` 1016–1020 transmits a unit ring scaled to .071 coherence at collars and axial distance. M:2069–2071 wraps after interpolation. M:`shadeRock` 1759–1817 recovers `r=(fract(mat)/.94)²`, `join=1−S(.226,.939,length(tint.xy))`, builds across/along directions from the varying arc, and applies signed slope weights 1 and .532 with attenuation `flow*(1−join)*(1−.84 moss)`. M:`etchedPoint` 1345–1366 and 1899–1936 adjust a shading intersection. Neither that operation nor a shading normal displaces a mesh edge. Carry an explicit frame in Loft to avoid screen derivatives.

### Where Loft loses the form

| Path | Executed code | Consequence and replacement |
|---|---|---|
| Ravine crown, cushion, litter | R:`eval_botany_vertex` 17–26,171–175,194–213,403–439,469–500 passes only `corner` to F:`gf_eval_frond_blade` 518–557. G:`quad_corner_uv` 36–45 supplies only t=0,1 and x=±1. | At t=0 the inner clamp gives envelope .00779429. At t=1 it is .00075858. For the widest crown `W=2.35×.46`, tooth factor .75, actual half-width is **6.32 mm → 1 mm**. For the largest moss card it is **4.73 mm → 1 mm**. The entire arch term vanishes at both ends. Both margins get the same −.16 camber and never visit the +.24 rib. Four fronds per canopy cluster are four separate slivers. |
| Ravine ferns and palms | R:214–237,268–318 samples six longitudinal quads, one across. F:113–139,202–228 computes fern 24→11 and palm 28→10 pairs in fragment UV. | The frond arches, but both edges have equal rib height. The teeth also narrow a carrier that is then cut again. 180×10 repeats lack independent pinna normals, roll, parallax and transmitted shadows. Use a narrow stem and a local mesh per pinna. |
| Vine and limb continuity | R:136–169,238–267,319–366,440–498. F:230–255,562–589. | Vine rest offset at node zero is nonzero. Each segment restarts a six-leaf mask, yaw, seed and gust. Crown leaves start as far as ±.875 m sideways from an unbranched limb. A segment's axis defines both rings, so the next segment can disagree. Use one station frame and attach every child to a named parent station. |
| NS rosettes and shrubs | N:`eval_botany_vertex` 691–755,758–812. | 80×12 fronds do sample six rows and two wings. The 48 leaflets are still holes in a common surface. The 160 “salal” are single taro blades. A vine starts at an arbitrary air point. Replace with canes, alder shoots, pinnae and suspended petioles. |
| NS crown | N:`eval_branch4` 237–285 vs N:891–943. | 355 elevated and 76 low clusters each have ten two-quad sprays. Trunk radial offsets, a further sun-ray push or a free height define their centers independently of the 56 actual branches. Gust sampled using c1 and segment-local frames can split ring seams. Route light clearance through fork direction. |
| Moss | R:`moss_cluster_root` 40–78,194–213 picks no sandbank trial and no boulder 9–13 (C:313–317). N:637–689 uses two nearly opposite strips (.48 turns), moves some shrine roots off their rock, and invents a .23 m log, unlike N:217–234. | W:`ravine_moss_habitat` 600–637 and `ravine_shade_moss` 645–717 calculate pigment, gradients at 18.2, 55.6 and 94 m⁻¹ and rim. G:433–451 adds a slope boost through the mat. N:500–502,532–540,545–549,595–606 samples perturbed slope and adds up to .42 on boulders. Geometry never uses that field. Ground the mat and its tips together. |
| Bark | N:`eval_trunk` 191–215, `eval_nurse_log` 217–234, `fs_terrain` 425–454. R:546–552. | 20 angles sample frequencies 14 and 23 as −6 and +3. The normal keeps only .38 of the first angular derivative, dropping taper, flare derivative, lean and the second harmonic. The log's 9 on 12 also aliases. W:`ravine_bark_detail` 340–367 stretches XYZ along world Y even on a horizontal log. `ravine_bark_albedo` 372–397 mixes another noise into pale flecks at .42, independent of fissures. Remove this material path from both draws. |
| Karst | G:54–120,191–258 already displaces rock. N:86–106,304–319 uses a faceted 16×12 radial mesh. Both stop short of the poles. W:`ravine_karst_detail` 224–291, G:360–374 and N:545–555. | The enhanced cracks live in a fragment gradient. The height and gradient sums even have different coefficients. Reusing that normal as displacement would double relief and alias fine grit. The arch's nonperiodic noise on `ang*1.6` can split the wrap. Displace a band-limited shape once. |
| Visibility and light | R:503–544,566–585 vs N:945–1014. F:`gf_foliage_cutout_lod` 105–179,288–317 and `gf_shade_foliage` 330–355,367–422,479–509. | Ravine shadow uses 8 m, beauty ≥13.5 m overhead. NS uses 4.5/11.5 m vs camera range with a 9.5 m conifer floor. The conifer fill switches at `step(.55,lod)`. Shading then recuts at LOD zero with a different `floor(world*2.5)` seed. Moss can loop over seven shoots twice. Eliminate both cutouts, the moving 40 cm seed grid, forced sun floors, warm tip addition and double drying. |

### Existing parts to keep, with their limitations

Paths below are under [stdlib/botany](../../../stdlib/botany/). Import pure definitions once, in dependency order. Keep legacy public signatures for other consumers.

| Source | Use in the new path |
|---|---|
| [cambered_leaves](../../../stdlib/botany/cambered_leaves.wgsl#L5) 5–20 | `cambered_leaf` rolls by `roll(t−.20)`, ridge `.26(1−abs(x))−.19x²`. Preserve its midpoint. Its four-tooth wave needs at least eight intervals for extrema. Set teeth to zero on a three-row leaf. |
| [pnw_prototypes](../../../stdlib/botany/pnw_prototypes.wgsl#L7) 7–56,58–145,147–157,180–208 | Take the gravity integration, stagger, active growing tip, alder joints, cedar sweep and litter samplers. Its age is seeded. P6:10–50 uses eight explicit age prototypes and broader pinnae. P6:`model` 124–175 puts 24 stem quads first. Library alder and cedar append them after 480 and 440. Never cross those slot conventions. |
| [understory_shrubs](../../../stdlib/botany/understory_shrubs.wgsl#L10) 10–51 | `shrub_axis` gives lateral canes. `shrub_surface` organ 0 is a tube, organs 1–7 use alternating age-tilted leaves. Re-anchor analytic branch and leaf origins to sampled chords. |
| [branch_weld](../../../stdlib/botany/branch_weld.wgsl#L8) 8–53, [pipe_model](../../../stdlib/botany/pipe_model.wgsl#L13) 13–71 | Reuse `bw_curve`, collar charts and transported seams. Reduce pipe load analytically for one fork. The compute module declares buffers and a template exponent at 1–4,15. Do not import that pass. |
| [trunk_relief](../../../stdlib/botany/trunk_relief.wgsl#L3) 3–29 | Use cedar displacement, basal radius and forked seam. Exclude the broadleaf knot term at 31–47 for redwoods. |
| [forest_litter](../../../stdlib/botany/forest_litter.wgsl#L2) 2–30,37–74, [micro_sprigs](../../../stdlib/botany/micro_sprigs.wgsl#L3) 3–63 | Real triangular stems, six staggered blades, curved woody debris, shed fans, `sprig_sample` and eight-triangle `micro_sprig`. Pass vertex IDs 0…23. |
| G6:`bole_point` 46–57, `mantle_point` 119–151, `patch_surface` 268–281, `spray_site` 282–300,370–380, `rooted_colony` / `moss_site` 382–420 | Preserve basal displacement, plane-limited shoulders, the visible diagonal, air-facing roots, local support area and habitat rejection. Do not move the v6 BVH or illumination atlases. |

P6:149–164 gives 24+36×12 = 456 quads per full fern frond. Applying that to all 960 NS fronds costs **2,626,560** beauty vertices before other plants. V6:18–20,40–54,73–84,108–121 actually uses 84 near ferns at 240 quads and a spray atlas for many others. Borrow the cached 32-byte vertex fetch and decimate by organ. Preserve the local stem attachment separately from a leaf's own UV as P6:167–174 does.

## 2. Epoch 2 geometry and shading specification

### 2.1 One budget, including the second projection

Upgrade `stdlib/botany/gorge_flora.wgsl` additively. Put the pure 3D generators in its companion `rooted_sprays.wgsl` per the campaign file split. There is no third `flora_3d.wgsl` copy. Use one fixed-range dispatcher per scene at load, with separate handlers for each row. The steady draw has no species-dependent geometry generator. A **pair** is two triangles, always six submitted vertices. Count rejected trials, clipped objects, hidden backs and the entire shadow prefix. Fixed ranges give an upper bound independent of seed and avoid atomics, CPU uploads, readbacks and any new runner feature.

**Ravine Loft**

| Plant | Count × pairs | Pair range [start,end) | Pairs | Triangles | Beauty vertices |
|---|---|---:|---:|---:|---:|
| Forks | 22 × 4(8+2×5) | 0–1584 | 1584 | 3168 | 9504 |
| Crown | 12 × 10 × 25 | 1584–4584 | 3000 | 6000 | 18000 |
| Rim sprays | 32 × 4 × 25 | 4584–7784 | 3200 | 6400 | 19200 |
| Culms | 18 × 16 × 4 | 7784–8936 | 1152 | 2304 | 6912 |
| Bamboo sprays | 18 × 5 × 25 | 8936–11186 | 2250 | 4500 | 13500 |
| Palm fronds | 24 × (18+16×2) | 11186–12386 | 1200 | 2400 | 7200 |
| Near sword | 8 × 5 × (24+24×6) | 12386–19106 | 6720 | 13440 | 40320 |
| Mid sword | 40 × 5 × (12+12×2) | 19106–26306 | 7200 | 14400 | 43200 |
| Bird’s-nest | 18 × 7 × (8×2) | 26306–28322 | 2016 | 4032 | 12096 |
| Taro | 48 × (6+6×4) | 28322–29762 | 1440 | 2880 | 8640 |
| Vines | 40 × (24+6×7) | 29762–32402 | 2640 | 5280 | 15840 |
| **End of caster prefix** | **Below this row, eye only** | | | | |
| Leafy shoots | 600 × 9 | 32402–37802 | 5400 | 10800 | 32400 |
| Feather shoots | 200 × 17 | 37802–41202 | 3400 | 6800 | 20400 |
| Twigs | 140 × 6 | 41202–42042 | 840 | 1680 | 5040 |
| Curled leaves | 160 × 8 | 42042–43322 | 1280 | 2560 | 7680 |
| Shed fronds | 4 × 200 | 43322–44122 | 800 | 1600 | 4800 |
| Blooms | 46 × 16 | 44122–44858 | 736 | 1472 | 4416 |
| Micro-sprigs | 800 × 4 | 44858–48058 | 3200 | 6400 | 19200 |
| **Total** | | | **48058** | **96116** | **288348** |

The first 32,402 pairs cast, 64,804 triangles and 194,412 submissions. Total 160,920 triangles across both draws. The other 15,656 pairs receive light with local contact shading. The existing [schedule 17–39](../../../scenes/ravine_loft/ravine_loft.loft#L17) spends 575,400 invocations on these two draws. Keep the gorge at 347,136 per projection.

**North Shore v7**

| Plant | Count × pairs | Pair range [start,end) | Pairs | Triangles | Beauty vertices |
|---|---|---:|---:|---:|---:|
| Boles | 4 × 72×20 + 16 × 24×10 | 0–9600 | 9600 | 19200 | 57600 |
| Nurse log | 24 × 24 | 9600–10176 | 576 | 1152 | 3456 |
| Forks | 36 × 4(6+2×4) | 10176–12192 | 2016 | 4032 | 12096 |
| Cedar | 72 × 2 × 37 | 12192–17520 | 5328 | 10656 | 31968 |
| Redwood sprays | 72 × 2 × 25 | 17520–21120 | 3600 | 7200 | 21600 |
| Near sword | 8 × 5 × (24+24×6) | 21120–27840 | 6720 | 13440 | 40320 |
| Mid sword | 20 × 5 × (12+12×2) | 27840–31440 | 3600 | 7200 | 21600 |
| Salal | 20 × 4 × (9+6×4) | 31440–34080 | 2640 | 5280 | 15840 |
| Alder | 8 × (12+8×18) | 34080–35328 | 1248 | 2496 | 7488 |
| Vines | 12 × (24+6×7) | 35328–36120 | 792 | 1584 | 4752 |
| **End of caster prefix** | **Below this row, eye only** | | | | |
| Leafy shoots | 350 × 9 | 36120–39270 | 3150 | 6300 | 18900 |
| Feather shoots | 96 × 17 | 39270–40902 | 1632 | 3264 | 9792 |
| Twigs | 120 × 6 | 40902–41622 | 720 | 1440 | 4320 |
| Curled leaves | 64 × 8 | 41622–42134 | 512 | 1024 | 3072 |
| Shed fronds | 4 × 200 | 42134–42934 | 800 | 1600 | 4800 |
| Blooms | 24 × 16 | 42934–43318 | 384 | 768 | 2304 |
| Micro-sprigs | 480 × 4 | 43318–45238 | 1920 | 3840 | 11520 |
| **Total** | | | **45238** | **90476** | **271428** |

The first 36,120 pairs cast, 72,240 triangles and 216,720 submissions. Total 162,716 triangles. Move trunk, nurse log and branch ownership out of N:351–363 into the prefix, including their bark, shadow and moss shading. Do not also draw them as terrain. Retain the flame's shadow exclusion N:366–373. The [v7 schedule 22–43](../../../scenes/north_shore_v7/north_shore_v7.loft#L22) is authoritative over the older N:6–15 header. Terrain becomes 139,728 vertices per projection after the rock redistribution in §2.6.

The R6 shadow maps cover 32×36 m and 29×29 m respectively at 2048² (C:27–30,162–194 and S:139–148,419–442). A texel spans 15.6–17.6 mm or 14.2 mm and current bias starts around 45 mm. Keep broad crowns, boles and fern pinnae correlated across both passes. For the fine tail, use root occlusion at a scale below one shadow texel. The largest eye-only omissions are ground-hugging shed fans and small blossoms. Check their local darkening in side light.

### 2.2 Surface, topology and attachment rules

* Use `rnd` and `hash_u` from [value3:2–19](../../../stdlib/noise/value3.wgsl#L2). For ordinary site i in family f, use `seed=hash_u(sceneSalt ^ (f*0x9e3779b9u) ^ i)`, salts 1 and 2. Sub-organ k uses `hash_u(seed+131u*k)`. All additions are u32 wrap. H below is `rnd(seed+offset)` with a separate integer offset per listed variate in order. The explicit crown key in §2.4 overrides this convention. Never seed on a frame, camera, pixel, triangle corner or displaced world position.
* Consecutive corners are 00,10,11,01. Triangles are 012 and 023. A fixed grid of n across and m along uses `uv=((q%n,q/n)+corner)/(n,m)`. Carry a smooth tangent T along growth, B across it, N=T×B. Project B off T and normalize. When the reference is near parallel (absolute dot >.98), use the least-aligned Cartesian axis with X,Y,Z tie order. For tubes orient N outwards. Correct interpolated normals by hemisphere, with the local chart normal as the zero-length default. Guard all inverse lengths by 1e−12 squared. No reversed smoothstep, signed fractional powers, screen derivatives or back-face duplication.
* **Snap once to the actual triangle.** Clamp coordinates to valid cells before computing local (x,y) so the upper edge reaches 1. Let corners be A,B,C,D. For x≥y take `(1−x)A+(x−y)B+yC`, else `(1−y)A+xC+(y−x)D`. Apply exactly these weights to support positions, normals and interpolated habitat inputs, then normalize N. This matches G:36–45, N:54–60 and G6:269–276. On a tube with m segments use `j=min(floor(mt),m−1)`, `C*(t)=mix(C[j],C[j+1],mt−j)`. Use the sampled chord for roots on stems, including nodes at the tips. A separate evaluation of the smooth curve can miss a thin tube. Hold this rule under motion.
* **Folded leaf costing two pairs.** For base O, tip E, central ridge M and left/right margins W,Z, emit two four-corner patches `[M,O,W,E]` and `[M,E,Z,O]`. The four triangles share the base–ridge–tip line. Assign UV O=(.5,0), E=(.5,1), M=(.5,.48), W=(1,.48), Z=(0,.48). At a shared corner use area-weighted face normals from the same leaf, oriented toward N, with a distinct tangent from its own base to tip. Defaults are `Q=mix(O,E,.48), M=Q+.10ℓN, W/Z=Q±wB`. A **one-pair** small scale uses `[O,W,E,Z]` with W and Z raised by .07ℓN. This preserves a real width maximum even at the minimum budget.
* **Larger leaves.** For row s and signed x=2u−1, start from `cambered_leaf` or the shape-specific spine C(s). Use transported cross-section `Bφ=cosφ B+sinφ N, Nφ=cosφ N−sinφ B`, `φ=roll(s−.2)`. Set `p=C(s)+w(s)[x Bφ+(.26(1−|x|)−.19x²)Nφ+.11x²T]`. Use neighboring sampled points for along/across differences in the load pass, one-sided at endpoints. Preserve a finite narrow root/tip section on a rectangular grid (`w≥min(.00035,.015 wMax)`), or use the five-point fold above. Keep the leaf center column. On a library sample with a smaller span, apply the difference to the lateral and ridge terms, zero teeth. Translate the sampled rib foot to O for exact attachment. No extra silhouette mask.

### 2.3 Fronds, broadleaves, sprays and forest floor

**Sword fern.** Keep the near allocations for visibly different plants. R uses boulders 0,1,2,3,4,11,12 and one left ledge near z=−2. NS uses 3,15,0,1,2, two log saddles at longitudinal fractions .26 and .68 and one right bank plant. Use G6:370–378's outward half-space on cliffs. Pin the root in the upper exposed shoulder of its support, 2 mm inside. Keep NS roots out of the stone lamp footprint. Put R's 40 mid plants 18 left, 8 arch/back, 8 right and 6 broken-bank. Put NS's 20 in alternating groups of three on uneven banks including the upstream log approaches. Use five fronds at azimuth `2πH₀+2.39996323j+.24(Hⱼ−.5)`. For the cliff half-space use `±1.20` radians around outward instead, with five evenly spaced headings plus ±.09 jitter. Scale length by `(.72+.56H₁)(.74+.30Hⱼ)` m near or `(.38+.47H₁)(.74+.30Hⱼ)` m mid. Group old and young leaves by selecting one of five age strata per frond with `age=(j+Hⱼ)/5`. Preserve the old low skirt. Break up the repeated fan by rotating the whole rosette and fanning young axes more steeply. On the oldest frond (j=4) of three of every four plants use the dry variant, giving 15% spent. Reduce θ₀ by .25 rad, curl the terminal quarter down by `.16 length S(.75,1,t)²` and mark pinna k EMPTY when `rnd(seed+790+k)<.26`. Budget counts include empty slots. Keep one spent palm at upper right.

Use P6:`spine` 10–22's midpoint cantilever, in the site's local right/up/forward basis. Here t denotes the requested station.

```text
ds=t/8, θ=1.40−.72 age, load=1.7+4 age, (z,y)=(0,0)
for i=0…7
    u=(i+.5)ds
    κ=−load(1−u)² max(.35,cos θ)
    (z,y) += ds*(cos(θ+.5κds),sin(θ+.5κds))
    θ += κds
C(t)=root+length * basis * (.44*.17*(H−.5)sin(πt), y, z)
```

Make 8 (mid 4) intervals of a three-sided taper, radius `length*.0044*(1−.94t)`. Use the same station axes at both adjoining rings. For K=24 (mid 12) pinnae, allocate k=0…K−1, σ=+1 for even k and −1 for odd. Adapt [pnw_fern_pinna 40–56](../../../stdlib/botany/pnw_prototypes.wgsl#L40) by replacing 18 pairs with K/2.

```text
t=.061+.87*(floor(k/2)+.46+.31σ+.25H₀)/(K/2)
T=unit(C[j+1]−C[j]), B=unit(Y×T), N=T×B, ρ=.28+.56 sin(3.4t+6Hplant)
D=unit(σ(B cosρ+N sinρ)+(.46+.50t)T+(.22H₁−.14)N)
wing=unit(N×D+.78(H₂−.5)N) projected off D
ℓ=length*(.128+.054Hfrond)*(.86+.25H₃)*max(.0001,sin(πt^.72))^.58*(1−.35t)
```

Start at C*(t). Near leaves sample `cambered_leaf` on 2×3 cells with half-width `ℓ(.13+.043H₄)`, droop `.16+.22H₅`, roll `1.4(H₆−.5)`, teeth 0. Mid leaves use the fold with `E=O+ℓ(D−.22Y)` and `w=.21ℓ`. Their normals and underside actually separate. The 40 near and 200/100 mid fronds yield 3,360/2,160 pinna slots before dry losses. Modulate vein relief with projected size, never the number of pinnae on a moving camera.

**Bird’s-nest fern.** On R's left wall, arch and splash ledges use 10/5/3 pockets with seven uncut straps each. Set a=(j+H)/7, horizontal outward D at golden-angle turns, `ℓ=.42+.46a+.12H`. Use `C=O+ℓ[(.22+.73a)sD+((1.14−.32a)s−(.28+.65a)s²)Y]`, `w=.088ℓ max(0,sin(πs^.82))^.65(1+.085 sin(7πs+2πH))`, roll `1.12(H−.5)`, two wings × eight rows. Here and below apply the finite grid floor from §2.2. Forked veins and underside sori follow M's Asplenium response. These blades give large quiet areas between small pinnae.

**Taro.** Place 30 on the moist right shelf, 10 left and 8 by the arch foot. Ground a two-segment triangular petiole of radius .006→.003 m and height .19–.53 m. Its tip O meets the center of the U-shaped base. Use four cells across and six along. With D pointing creekward and slightly up, `B=unit(Y×D), N=D×B`, `ℓ=.34+.38H`, take

```text
w=.44ℓ(.53+.47 sin(πs^.68))*(1−s^1.7)
p=O+ℓ[(s−.18x²(1−s)³)D+(.27s−.55s²)Y] + w[xB+(.23(1−|x|)−.12x²)N]
```

Use a unit D and clamp s to [0,1] and the sine base to nonnegative. Subtract `.23w(0)N` from all points so p(0,0)=O in signed coordinates. Rounded basal lobes are behind the petiole. Avoid the full sheet at the lower-right beach.

**Bamboo and palm.** Keep R:`bamboo_culm_base` 115–124's strip and lean ranges but snap the base to the bed, sink by .06 m and remove its artificial height floor. Use `C(s)=O+(leanX s²+.22[sin(πs+phase)−sin phase],height*s,leanZ s²)`. Four sides × 16 intervals, radius `(.056−.038s)(1+.085[station even])`. Align material node rings to these eight bulges. Attach five three-interval triangular twigs to stations 8,10,12,14,16. Each carries eight alternating narrow folded blades with `ℓ=.18+.22H, w=.075ℓ, E=O+ℓ(D−.32Y)`. Use the §2.4 spray rule with a .35–.65 m twig. Attach 24 long palm fronds to upper culm stations, one per culm plus a second on six. Scale a 6×3-sided spine by 1.10–1.95 m, sweep .13, rise `.24 sin πs`, sag .52s². Use the sword placement rule with K=16, `ℓ=.26 length*(1−.48t)(.8+.35H)`, `w=.094ℓ` and double the mid-leaf droop. Color dry terminal fronds as separate organs.

**Vines.** Use 12 crown, 12 rim, 8 arch and 8 wall anchors in R, 12 attached lateral branches over the v7 banks. Use a continuous three-sided taper, eight intervals, radius .006→.002 m. With L=1.4–3.3 m (NS .8–1.7), `C=O+(.075[sin(5s+a)−sin a],−Ls,.058[cos(4s+b)−cos b])`. At stations j=1…6 set `D=(cosθ,0,sinθ)`, `θ=2πHplant+πj+.41j`. Attach one triangular petiole to `C(j/8)+.035D−.012Y` and a 2×2 cambered heart blade from there, length .09–.18 m (NS ×.65), half-width .37ℓ. Use the taro basal shift and downward inclination. Material V measures the full rope, leaf t restarts per leaf. Reserve the waterfall sightline by using shorter, outward falls on the inner tips.

**Pacific Northwest.** Distribute four rooted sprays per fork tip over the last four nonzero stations, two cedar and two redwood. Cedar uses `pnw_woody_spine(seed,s,.34)` and `pnw_cedar_arm` (library 58–70,108–145) sampled on three axial intervals with triangular section. For four arms take branch indices 2,7,12,17, shift the original arm base to C*, then use the arm root–tip chord as one tapered woody strip and six individually angled, raised one-pair scales at `.10+.145j`. For scale j use the chord direction, alternating hand and width/length law at library 130–139. This is 9+4×7 pairs. For redwood use a .55–1.15 m descending spiral twig with 8 alternating flattened, folded sprays, half-width .135ℓ, `ℓ=(.12+.12H)(1−.48s)`. Increase azimuth by .28 per node. These represent scale clusters at distance. Keep the sharp ends grouped by gravity, and use internal longitudinal fiber shading only where resolved.

NS bank salal uses 20 canes with four axes each, `shrub_axis` forks 0,2,5,8. Heading has .25–.60 m horizontal reach and .16–.56 m rise, arch .10–.23 m, leaf length .062–.142 m. Three tube intervals × three sides plus six `shrub_surface` leaves with two wings × two rows per axis. Retain its alternating tilt. Keep a finite root/tip width using the grid rule. Eight taller alders frame the upstream bank. Four triangular stem intervals plus eight `pnw_alder_joint` arms (indices 0,1,4,5,8,9,10,11), each two strip segments and four 2×2 cambered leaves at `.24+.245j`. Use 0.75–1.5 m shoot scale, .30 leaf aspect. Correct the origins onto the actual sampled stems as in §2.2. Keep NS free of large tropical taro.

**Debris and blooms.** `pnw_litter_element(0,…)` yields six-pair twigs with two bent triangular spans. Use kind 3 only for four high-readability 200-pair shed fans (library 180–206 and `shed_cedar_fan` 50–74), scaled to .22–.38 m. For each curled leaf use two wings × four rows, `ℓ=.075+.12H`, `w=.32ℓ max(0,sin(πs))^.72` with the grid floor and ±12% independent margin wear. Set the local vertical offset to `ℓ(.032(1−s)^5+.05s^6)+w(.18x sin(5.89s+a)+(.09+.19H)x²)`. Orient local Y to the support normal, lower the minimum sampled height to .45 mm, and sample the host on either side of long pieces so both ends agree with the bed. Bias half to the edge of the mat, one quarter to the log or arch and one quarter to damp deposited debris. Each flower uses six stem pairs and five folded petals of length .016–.035 m. Stagger blooms in small groups. Bark, litter, flower parts and deliberately dead fronds never receive the living chlorophyll tag.

### 2.4 Bifurcating four-sided boughs and the Ravine sky opening

**Fork construction.** Give each of the 22 R or 36 NS primaries two children. The fork point F serves both children, with a short embedded collar occupying their first two spans. R uses 8 parent and 5 child intervals. NS uses 6 and 4. Four sides everywhere. For R 0…15 retain the side, z and elevation of `canopy_branch_spec` R:140–155. Embed the base .12 m into the actual wall. Reach toward the creek 1.2–2.2 m. In NS use tree `i%20`, tier `i/20`, axial height `2.65+1.7 tier+1.05H` with the full curved center from N:206–209. Aim toward the creek with ±.66 rad yaw and 1.3–2.6 m reach. Select lateral headings ±(.46+.36H) around the parent, reach .65–1.50 m. Preserve S:364–390's sun corridor by trying initial yaw and ±.42 rad, maximizing minimum distance to the ray from (.32,1,.22) along normalized NS sun over the child stations. Break ties in listed order. Reject intersections with the line segment from S:72–80 eyes to `NS_FLAME_POS` within .20 m. Change the whole fork heading or shorten the offending branch before generating leaves. Never push a detached spray.

For endpoints O,E, D=E−O and U a unit transverse, use the station curve

```text
C(s)=O+sD+|D|{Y[.105 sin(πs)+.035 sin(3πs)] + .052 U sin(2πs+φ) sin(πs)}
```

Assign endpoints exactly at s=0 and 1. Evaluate interior tangent from neighbors, endpoint from one-sided difference, and at the main continuation use the bisector. Carry the seam from T to T′ via `v=T×T′, B′=B+v×B+v×(v×B)/max(1e−8,1+T·T′)`. Reproject B′ off T′ and normalize. At reversal keep the old transverse vector. This is the Bishop step in [pipe_model:45–56](../../../stdlib/botany/pipe_model.wgsl#L45). Use a root radius .13–.18 m in R, .08–.12 m in NS, fork radius .58 times root radius and continuous monotone taper. For `a=.40+.20H`, children have `r₁=rF√a, r₂=rF√(1−a)`, conserving area. Taper each to .008 m beneath a terminal spray. Pass the same station tangent, seam, radius and twist to F:`gf_eval_branch_ring4` 562–589 from both spans. Wrap k=4 to the exact k=0 position while keeping u=1 for interpolation. A common ring removes duplicate per-segment basis errors.

Use the larger child as a continuation with the last full parent ring at the fork, reaching its assigned pipe radius by the next station. For the lateral, use [branch_surface:31–52](../../../stdlib/botany/branch_weld.wgsl#L31)'s swept Hermite foot. A square with vertices ±rB and ±r(T×B) has support along angle θ of **r/(|cosθ|+|sinθ|)**. The original .975r circular foot can float over a face at 45°. Evaluate that fraction before the .975 burial, or intersect the actual two enclosing face triangles for a tapered collar. Put the lateral foot one station back on the parent where the collar has axial support, then blend to the child ring by the second child interval. Fade fiber amplitude by 1−join across this overlap. For a trunk, bury the first ring at the real displaced skin and start the axis inside. The collar intentionally overlaps buried faces. It makes no watertight union guarantee.

**Place the crown in the world.** With C:`rav_camera`, `rav_project` and `rav_camera_ray` 111–155, cam 0 has eye (−.10,1.40,4.35), target (−.15,1.56,−14.8), focal length 360/tan(24.5°)=789.948 px. Project a desired point at depth z once by `eye+d*(z−eye.z)/d.z` for ray d. At z=−10, the opening from x pixels 550 to 715 at y=0 spans x=−1.779…1.230, y≈8.085. At y=108 its narrow toe x=610…651 spans −.684….063 at y≈6.11. The R6 upper crown length jitter alone cannot guarantee this placement.

For parent numbers 16…21 use these fixed child endpoints in metres, in row order. Index i runs 0…11, left child column first within each row. Root each pair on the indicated wall at the pair's mean z and mean y−.42. Set the fork to their midpoint plus (−.82,.14,.18) for L or (+.82,.14,−.18) for R. Use the same arched sweep to each terminus. No runtime camera data enters the geometry.

| Parent | Side | Endpoint 2j | Endpoint 2j+1 |
|---|---|---|---|
| 16 | L | (−1.201,6.832,−8.2) | (−.619,6.193,−8.0) |
| 17 | R | (−.024,6.797,−7.8) | (.595,6.612,−8.1) |
| 18 | L | (−1.630,7.759,−9.8) | (−.680,7.912,−9.9) |
| 19 | R | (−.083,6.824,−10.2) | (.860,7.843,−10.2) |
| 20 | L | (−1.244,8.017,−12.0) | (−.534,7.189,−11.9) |
| 21 | R | (.110,8.519,−12.3) | (.567,7.867,−12.1) |

**Reproducible crown spray.** Each 25-pair spray has 3 triangular tube intervals and 8 folded leaves. At each endpoint Eᵢ put k=0…9 sprays. Rim uses four per child from its last four stations with its own seeds. Use the exact u32 `rnd` above. The following is the geometry scored in the projection check.

```text
s=4096+192i+12k, a=2π rnd(100+i)+2.39996323 k
D=unit(cos a,−.88+1.73 rnd(s),sin a), L=.59+.43 rnd(s+1), S=unit(Y×D)
C(t)=Eᵢ+L(tD−.17t²Y)   sampled at 0, 1/3, 2/3, 1    radius .011→.002
j=0…7, h=s+2+j, v=.22+.104j, O=C*(v)
A=unit(.56D+(−1)^j .84S+(1.16 rnd(h)−.60)Y)
B=unit(Y×A), N=A×B, ℓ=.28+.20 rnd(h+11000)
leaf tip=O+ℓ(A−.18Y), w=.31ℓ, fold from §2.2
```

**Measured CPU placement check.** I used the saved cam 0 PNG and reference WebP without resizing. Define encoded `Y′=.2126R+.7152G+.0722B`, `Sᵥ=1−min(rgb)/max(max(rgb),1/255)`, top third `0≤y<H/3`, bright neutral `Y′>.82 && Sᵥ<.18`. This is a new explicit proxy for the audit. Reference 239/172,800 = .1383%, R6 7,737/307,200 = 2.5186%, with 7,678 inside [550,715)×[0,108). A strict <.3% allows **921** at 720p. At least 6,816 bright samples must disappear.

I projected only the 960 folded blades (3,840 triangles) with the camera basis above in double precision, tested signed edge functions at pixel centers, and subtracted their union from the saved mask. At rest **367 remain (.1195%)**. With the §2.7 packed bend, chord-corrected leaf feet and A=1 on crown twigs and blades, seconds 0…6 leave **410, 350, 355, 396, 343, 357, 383** respectively (.112–.133%). The largest covered y coordinate across these samples is at most 135. The brink projects to (630.45,237.84). The rest residual has 47 isolated pixels and largest four-connected component 45. This is an overlap calculation on an old image. Replacing old branches may reveal new holes, and haze and AA can create new bright pixels. On the actual candidate, require both bright-neutral and raw `GorgePos.w<.5` miss fractions below .3% across the **whole** top third. Preserve the sightline in [608,654)×[238,408) and check silhouettes from cam 1 and 2. No sky recolor, black cap, screen-aligned hedge or denser fog counts as closure.

**Raised hero in the [parallel staging plan](04_master_epoch2_4_execution_blueprint.md#L74).** Changing look-at to (.71,2.63,−14.8) opens an unobserved upper band. For this rig redirect rim primaries 4, 6 and 9 to additional endpoint pairs i=12…17, using the same wall/fork construction. The pairs in order are (−2.055,7.380,−7.5) and (−1.671,7.976,−8.9) on L, (−1.043,8.844,−10.3) and (−.092,8.145,−9.1) on L, (.689,7.828,−8.4) and (1.462,8.425,−9.3) on R. Give these six tips ten sprays each. Multiply ℓ by 1.44 **only on these tips**, before computing w and fold. Of the remaining 26 rim tips in ascending branch then child order, give 16 three sprays and 10 two sprays. Take the last three or two stations. This redistributes the same 128 rim sprays as 60+48+20. Keep the additional 60 in the rim range. This is the recommended layout if integrating that rig.

A second CPU stress test transformed every new pixel center ray into the old basis at fixed eye. Floor its old projected coordinates (i,j). Test the old mask in bounds, and additionally mark the entire unseen strip with j<0 and 525≤i<740 as sky. This gives 7,256 old bright samples plus 10,815 assumed ones. The original 12 tips alone leave 8,370 at rest. With the six redirected tips and the other 12 unchanged, **360 remain at rest, then 433, 356, 346, 413, 341, 348, 413 at 0…6 seconds**. No folded blade reaches below row 181. This synthetic strip excludes any new side holes. Verify the candidate's actual depth over the entire frame and top third after any wall, lens, tilt or dolly change. The world layout is fixed across all views.

### 2.5 Moss that crosses the outline

**One support and one site field.** Evaluate the same function on the actual piecewise-linear surface in the material and at every candidate root. Use the interpolated geometric normal before wet or mineral normal mapping. Use a stable water datum `h=p.y−meanWater` (0 datum in R, S:`ns_water_mean_y` 168–173 in NS, using ascending complements for the two reverse ramps), distinct from instantaneous film depth. Plant survival should not blink at wave frequency. Keep C:`rav_water_state` 345–378 and S:`ns_water_surface_world` 234–274 for instantaneous soaking, wetness and submersion. Use the same underlying water grade and wake obstacles as the water lane. Do not make the root bake read lighting that depends on those same roots.

Here unindexed H is habitat and indexed Hᵢ are random variates. For p,N, `e=distance(p.xz,plunge.xz)`, `spray=exp(−(e/2.6)²) S(2.2,.1,max(h,0))`, set `μ=sat(.59+.25 exp(−.78 max(h,0))+.20 spray)`, fixed site opening `O=sat(.43+.25 N.y)`. This is a light-independent growth prior. Keep directional sky for shading. Let `m=W:ravine_moss_habitat(p,N,h,O,μ)` at W:600–637. It already contains weather, 1.85 and 6.4 m⁻¹ colonies, a slope gate and scour. Use

```text
g = wh_noise3_grad(4.1 p + (1.7,4.2,−.8)).x
eligible = S(.015,.14,h) * S(−.12,.18,N.y+.24(g−.5))
retention = 1 rock, .90 log, .48 root flare, .15 cobble, 0 shrine firebox
bank retention R = 1−S(.28,.84,rav_sandbar_mask(p.xz)+.31(g−.5))
bank retention NS = S(.16,.42,h) * S(.24,.66,duff+.26 exp(−.9 max(h,0)))
H = sat(retention * eligible * S(.035,.94,m.x+.22(g−.5)))
cover = S(.025,.92,H) * (.78+.22g)
```

For NS use the duff field N:500. For R restrict bank retention to the floor, never a boulder projecting over sand. Replace G:434–439, N:532–534,595–600 and the separate log cap N:444–453 wherever this path applies. Remove the additive top boost and the straight cutoff. Retain a few dry windows. Use W:`ravine_shade_moss`'s clump gradients where resolved, with a darker foot and lower-frequency cap. Replace W:692–694 by (.041,.075,.016), (.074,.133,.026), (.136,.216,.040) in linear light. Use `(.7+.3 m.y)` as crown strength and `1−.20H(1−m.y)` for local occlusion under shoots. Blend with the wet host by cover. Only moss-dominant pixels (cover≥.5) carry a live tag. Report the transition band separately. No circular lichen overlay on wood.

**Sampling and density.** R distribute each row's trials 40% to exposed boulders 0–3, 25% to 10–13, 15% arch, 10% wall ledges, remainder to the sand/duff transition. NS use 40% on boulders 0/1/3/15, 25% nurse log, 15% on 2/5/6/7, remainder on banks. Round cumulative boundaries down. Sample upper shoulders on the boulder charts, v=.12… .53. For R floor target `x=creekCenter(z)+1.15…2.15`, z=−9…3. NS uses bank offsets half-width +.12…1.3. Exclude NS boulder 0 within .47 m horizontally of the shrine base. Reject there and leave the slot empty. For wall ledges use N from the actual face. Log sampling must call the same curved tube chart as the log mesh.

Create clustered trials using `sprig_sample` within each host. Pick a center for each four consecutive shoots, with metric tangent-plane offsets `.028√H₁(cosφ,sinφ)`, `φ=2.39996323j+2πHgroup`. Convert the offsets back to local UV by solving the 2×2 Gram system of host tangents, reject singular cells, then resample the actual triangle. Put half the groups near margins. For this half, evaluate four fixed candidates per group and prefer high `4H(1−H)+.3(1−|N·V₀|)` for the **fixed** hero eye V₀. Use the other half for highest H. Prefer earliest on ties. Use only fixed rest coordinates. No visibility from the current camera changes a root.

For a uniform subchart proposal of area Aᵤᵥ, its local area weight is `a=Aᵤᵥ |∂P/∂u × ∂P/∂v| / trialsOnChart`, in m² per trial. For a triangle obtain the Jacobian as twice its physical area divided by the absolute UV determinant. Cap density before selection by `min(1,1480a)`, following G6:412–420. The four-way preference biases sampling. This factor just thins stratified clusters. Accept iff `H>.055` and `rnd(key+449)<min(1,1480a) √H(.58+.42g)`. All parts sharing a shoot use that one test. Initialize every slot of a rejected organ as EMPTY. The table counts trials, never guarantees live counts. Inspect accepted/rejected totals per host before increasing quotas. Prioritize 10–13 and both lips of the log if coverage fails.

**Actual shoots.** Use local X tangent, Y=N, Z=X×N. Set O to the sampled root −.00045 N. `D=unit(−Yworld+N N.y)` is downhill with a seeded tangent default on flat supports. Let `edge=4H(1−H)`, `scale=(.55+.93√H)(.75+.54H₁)`. Apply gravity to the tip, never to the foot.

1. Leafy tuft. Call `open_air_moss_tuft` for parts 0…8 (three stem faces and six leaf diamonds). Recenter its generated tangent offset from lines 5–8 on the actual sampled O. Preserve the local 6–22 mm stem height. For local point r, add `.30 edge*scale*hStem*s² D` with s the axial attachment fraction, same s at each leaf foot and stalk node. Vary the radial seed within the cluster.
2. Feather. Use M:2616–2636's `base,fall` above the surface. Specifically `trail=unit(tangent+.84(−Yworld+N N.y)), U=trail×N, b=H₂−.5, c=H₃`, `base=N(.78+.44c)+trail(.43+.22b)`, `fall=.24 trail+.42b U−(.36+.39c)N−.326Yworld`. Take h=(.019+.045H₄)scale, `C(s)=O+h(base*s+fall*s²)`. Three triangular spans with radius `h(.021−.011s)` plus eight one-pair opposing leaves. At `s=.16+.105j` take C* and the local twisted lateral from M:2631–2635. Let ξ=rnd(key+62), salt=fract(135.273ξ+.61803j), axis=unit(base+2s fall), lateral rotate the projected U around axis by 2.519bs+.586c+.28. Use M:2651–2656 with alternating signs for along, tip at t=1 and margins at t=.5 with width .836. The lowered, trailing tip is what breaks the straight lip.
3. Micro. Call `micro_sprig(O,N,H,(.009+.013H₅)scale,key,vertex)` for vertices 0…23, preserving its phyllotactic tufts, occasional stalk/capsule and low forms. Form 0 has leaves at rising nodes but no stalk in [lines 21–28](../../../stdlib/botany/micro_sprigs.wgsl#L21). For exposed sites allocate triangles 0,1 to a narrow tapered stem through the top node, and seat triangles 2…7 on its chord by translating their bases. Use the same seed and height. Preserve form 1's closed capsule. Treat the mineral and dry low forms 2,3 as untagged debris. Keep all eight triangles of one trial together.

For foliage moss, `rim=(1−|n·V|)^4`, `I=vis Sun(.16+.84 sat(N·L))(.286+.591|n·L|+.194 rim)` where N is the support axis and n the small blade normal. `C=albedo*(.32+.68 tip)*[(.70+.30H)Efront+I]/π + .016 rim*skyOpen` with the last term achromatic. Use the same wet factor as the mat. A 20 mm shoot at 2 m projects to about 7.9 px in R, so demand actual parallax and depth here. At 12 m it projects to 1.3 px. Spend those trials nearer the observer.

### 2.6 Displaced redwood and broken karst

**Redwood mesh.** S:`ns_tree` 318–349 supplies basal radius R, height H, lean and seed. Use 72×20 on IDs 0,1,6,16, and 24×10 elsewhere. For station v, `t=v(.22+.78v), h=Ht` per G6:46–57. Keep N:206–209's centerline including sway. Let `a=2π fract(u)`, `e=(cos a,0,sin a)`. At the seam compute the same angle 0 for both positions and pass separate u=0 and 1 to the material.

For near boles use the existing [cedar_fluted_bark_displacement](../../../stdlib/botany/trunk_relief.wgsl#L3) exactly, `(δ,f)=cedar_fluted_bark_displacement(a,h,R,id)`. This includes the buttress. Remove the old flare and 14/23 terms. The helper uses `b=clamp(round(28R),7,18)`, phase `bα+1.6sin(3α+.28h)+4.8drift`, split seam `min(|sin(phase/2)|,|sin(phase/2−1.14fork)|)` and incisions 18–30 mm before girth scaling. Pass basal R at every station. Use

```text
r=max(.32R, R(1−.44t) + (1−.40 S(.78,1,t))δ)
P(a,h)=center(h)+r e
N=outward_unit((P[h+]−P[h−]) × (P[a+]−P[a−]))
```

Use adjacent **mesh** stations, periodic angular neighbors and one-sided ends. Axial T is the first difference reprojected off N. Preserve `f` to drive shadowed groove color. Four or more samples resolve the carrier's ≤18 cycles. Narrow cracks and upper octaves are not fully resolved at this spacing. For 24-sided far boles use `α=a+2πrnd(id+73)`, `δ=R[exp(−h/max(.08,1.75R))(.27+.19cos(5α))+.041cos(6α+.28h)+.018cos(9α−.18h)]`, `f=.5−.5cos(6α+.28h)`. Keep higher frequencies in the normal field.

The log uses N:224–226's curved center, 24×24, frame perpendicular to its actual tangent. With longitudinal fraction t and angle a, `r=.28−.07t+.035exp(−8t)+.012cos(6a+3t)+.006cos(9a−2t)`. Use `f=.5−.5cos(6a+3t)`. The upper attachment chart and eye pass share this formula. Embed ends into their hosts, and apply the wet strip and moss field to log and flared roots. Keep the foot dark on the lee side. No world-Y streaks across a fallen log.

**Shredded fibers.** Axial coordinate z is cumulative **rest** centerline chord length. Use u around the wood with the seam duplicated, increasing in the direction of positive B. Explicitly orient B toward increasing u, e.g. for vertical trunks at +X, B=+Z and T≈+Y, so B=N×T. Reverse the angular chart of tubes built with the opposite convention. Reorient the tangent after wind. Material coordinates remain fixed. Use actual local radius r for metric slope and a per-object **constant** reference radius R₀ to count strands. For log use .25, for boughs the root radius of that axis. Do not round a changing radius along one trunk.

The following two compact-support profiles replace the independent r1/r2/r3 warp and pale flecks in W:340–397. Apply the same relief to log and bough charts, with no knots. For bands i=0,1 take (pitch,amplitude)=(.036,.0026),(.010,.00062) m. For each compute

```text
m=max(4, round(2πR₀/pitch))                 integer along the whole chart
φ=2π rnd(key+17i), d=.006 sin(2.1z+φ)+.002 sin(6.7z−φ)
d′=.0126 cos(2.1z+φ)+.0134 cos(6.7z−φ)
q=m(u+d/(2πR₀)), k=positive_mod(floor(q),m), x=fract(q)
c=.24+.40 rnd(key+31k+i), w=.12+.09 rnd(key+47k+i)
b=(x−c)/w, F=max(0,1−b²)², F′=−4b max(0,1−b²)/w
ψ=2π rnd(key+59k+i), v=sin((4.1+6i)z+ψ)
E=.32+.68 S(−.7,.8,v)
E′=.68*6t(1−t)/1.5*(4.1+6i) cos((4.1+6i)z+ψ), t=sat((v+.7)/1.5)
heightᵢ=amplitude E F
gBᵢ=amplitude E F′ m/(2πr)
gTᵢ=amplitude (E′ F + E F′ m d′/(2πR₀))
```

Both value and slope vanish at a cell edge, so randomizing k cannot create a jump. For near-vertical plates vary the two centers independently. For horizontal logs the same cuts follow the log. Use an analytic footprint `p=depth/[focalPixels max(.20,|N·V|)]`, with positive forward depth. Attenuate each gradient by `1−S(.24,.50,p*m/(2πr))`, holding that weight constant for local shading. With `g=Σ(gBᵢ B+gTᵢ T)*filterᵢ`, use `n=unit(N−(1−join)(1−.84 cover)g)`. These are derivatives in the local cylindrical approximation. Coarse deviations already live in the mesh normal. Set `ao=1−.42 f`, `albedo=mix((.144,.083,.045),(.045,.027,.016),f)*(.91+.18E₀)*wet.y`, roughness `.76−.16 wet.x`. Apply AO to indirect light. Filter E₀ toward its mean .66 when unresolved. Do not feed a second broad color noise, rotated lichen mask or circular knot into the result. Limit fresh fibrous glints to the exposed shoulders. Check the wrapped seam, the 4-sided collar and the log in a grazing-light depth crop.

**Karst and boulder rim.** Keep cliff placement in C:270–296 and host anchors in C:300–324, S:182–203. Allocate R IDs 0,1,2,3,11,12 at 40×32 and the other twelve at 32×16, preserving 13,824 pairs. Allocate NS IDs 0,1,2,3,15,16 at 32×20 and the rest at 16×12, total 6,144 pairs. NS terrain pair boundaries become 0, 12,288, 18,432, 21,888, 23,288 for ground, boulders, cobbles and shrine. For an n×m budget use m latitude rings at `v=j/(m+1), j=1…m`, m−1 full bands and the last n pairs for opposite cap triangles, one triangle per pole per sector. Snap each pole to one exact vertex. Sample lower and upper caps by barycentrics. No open tiny rings, unused triangles or changed counts.

For unit radial d in the boulder chart, start from site axes (R `spec.w*(1.16,.72,1.06)`, NS `b.radii`). Use G6:131–142's raked half-space bound K on `d=(sin(πv)cos(2πu),cos(πv),sin(πv)sin(2πu))`, with v=0 at the top per G and N. Set u=0 at poles and evaluate wrap positions at fract(u). Form `P₀=center+axes*d*mix(1,1/max(.55,K),.58)`, rotate the offset about the center according to site yaw (R zero, NS b.yaw), and use the ellipsoid outward radial `D=unit(d/axes)` rotated identically. For wall and arch keep their existing macro P₀ and use inward-to-gorge or outward arch D respectively. Replace G:97's nonperiodic noise argument by `grain3((5.8t,1.6cos a,1.6sin a))`. Do not add both old boulder noise stacks to the new support. Set

```text
phase=3.35P₀.y+.22P₀.x−.18P₀.z+.78(wh_noise3_grad(1.12P₀).x−.5)
bed=.5+.5 sin(π phase), seam=max(0,1−4.2 abs(2 fract(.5 phase)−1))²
joint=wh_ridge_sq_grad(3.55P₀).x
Δ=.045(bed−.5)−.034 seam+.023(.5−joint)
P=P₀+D*S(.04,.32,abs(P₀.y−meanWater))*clamp(Δ,−.055,.035)
```

Fade the **change from the old host** by the same waterline gate at wake-bearing stones, including the switch to K, and retain the existing submerged profile. Protect the NS shrine pad by fading back to the seated support within horizontal radii .34–.50 m. For an existing wake stone let w be the waterline gate and use `mix(Pold,P₀+D*clamp(Δ,−.055,.035),w)` once. Use central neighboring differences of the final P for the normal. Keep the old shading's 12.8/48 m⁻¹ residual gradients and material-lane filtered crack detail. Suppress its duplicate large slopes on displaced faces. The macro profile changes depth and shadow. Unresolved cracks belong to residual shading. Use this same host evaluator for roots, terrain, shadow, bank contact and static canopy occlusion.

### 2.7 Motion and two-sided lighting

**Wind.** Use the existing six-second clocks C:32–36 and N:945–966, `t=6 anim`. Store the two coefficients of a sinusoid, so a leaf can inherit the motion of an exact point on a sampled rachis. Let A∈[0,1] be desired flexibility and p the rest position. The following identity puts all position-dependent trigonometry in the load pass.

```text
K=(.73,.21,.43), b=(.9,.12,.4), φ=K·p
W=(C,S)=A(cos φ,sin φ)                         free point, quantized as §3.2
(c,s)=(cos(2.2t),sin(2.2t))                    common clock
p′=p+.041 b (S c−C s)
v=.041 K (C c+S s)
T′=unit(T+b(v·T)), N′=unit(N−v(b·N)/(1+v·b))
```

Before quantization this is `p′=p+.041 A b sin(K·p−2.2t)` with the Jacobian and inverse transpose for locally constant A. The denominator exceeds .96. Vary A smoothly over long stems, retaining this local normal approximation near joints. This reduces [ravine_wind_gust_ext and rooted bend:369–458](../../../stdlib/lighting/ravine_canopy.wgsl#L369) to a shared low-frequency mode. Fix trunk, log, fallen material and moss bases, A=0. On a primary use S(0,1,s), reaching 1 at the fork on R crown parents, .55 on other branches. Inherit the seated parent's amplitude on children. Crown terminals, stems and leaves take A=1 as in the CPU check. For free fronds use `.68(.661s²+.339s)` at rachis stations. For attached leaves start at the interpolated stem A and grow toward `min(1,A+.23)` by leaf t². Rooted straps and petioles start at zero. Limit tip motion on moss to A=.024.

**Attachment correction.** Use a single W per tube ring, evaluated at its axis. At a child foot, replace the free W above by the same §2.2 barycentric or chord interpolation of the parent's **already quantized** W values. Then quantize the result once. Evaluate from pure station formulas, with no cross-invocation loads. Reuse these exact words at a shared ring. Displacement is linear in W, so the foot stays on the moving chord for all t up to one requantization, bounded by `.041|b|√2/(2×511) < .057 mm`. A and phase interpolated separately do not have this property. For moving collars spread the correction from the seated foot to the free ring over the same Hermite collar interval. Keep root offsets inside the support. If a temporal lane needs previous positions, evaluate the same expression at the actual previous anim and previous camera and reject history on cuts. Never put a previous-frame counter in the seed.

**Lighting contract.** The scene provides V, L (unit vectors toward eye and sun), solar RGB, visibility, sky direction, sky openness and two indirect irradiances `E±`. For leaves orient geometric N toward the sun **only for shadow bias**. View-facing `n=signNonzero(N·V)N` controls reflection. Preserve the original abaxial bit `N·V<0`. Compute `E±` with the canopy lane at `p′±.17n` and normals ±n, no direct sun term. With R6's analytic field, sample the field once at p′ and evaluate [ravine_eval_canopy_light:112–149](../../../stdlib/lighting/ravine_canopy.wgsl#L112) twice with sun visibility zero. Add v7's `ns_lantern_light` to incident irradiance before pigment. When real canopy visibility arrives, remove the second analytic shaft attenuation from leaves. Preserve front/back visibility, actual cast shadows and ambient occlusion. Use the R6 9-tap PCF for hero foliage, its four-tap form for softer distant visibility beyond 10 m (C:173–215, S:419–465). Interpolate the **result** across 9–11 m if changing kernels. No forced .54 palm sunlight or amber tip addition.

Use separate palettes per organ, leaving variation in luminance, chroma and transmitted light even after the final hue bound. These values are **proposed linear reflectances**.

| Living tissue | Base RGB | thickness τ₀ | transmission weight β | cuticle scale |
|---|---|---:|---:|---:|
| Sword pinna | (.050,.112,.018) | .39 | .83 | .56 |
| Asplenium | (.038,.092,.016) | .53 | .62 | .86 |
| Taro / salal | (.042,.102,.022) | .58 | .59 | .94 |
| Palm / bamboo | (.063,.132,.021) | .276 | .86 | .80 |
| Vine leaf / alder | (.052,.116,.025) | .36 | .78 | .61 |
| Cedar / redwood | (.033,.074,.015) | .68 | .40 | .34 |

At the blade's **own** UV set x=2u−1, s=v. For an n-cycle secondary phase, filter its amplitude by `wₙ=1−S(.20,.48,n*p/max(ℓ,.001))` using the footprint p from §2.6. Use blade width for a transverse wave. Use `rib=1−S(.018,.095,|x|)`, `vein=wₙ[1−S(.01,.09,|fract(phase)−.5|)]`. For Asplenium use M's phase in §1 with stable `veins.x=rnd(key+88)`. For other broad blades use `phase=(7.5+4.3H)(s−.16|x|(1−.54s))+.19x`; for palm, bamboo and needles use `6.8|x|+.23sin(7s+3.1H)`. Reduce transverse amplitude on narrow, unresolved blades. For fern sori use `a=fract(7.07H)` and `sori=underside*S(.44,.671,a)*S(.22,.42,s)*S(.96,.83,s)*S(.069,.173,|x|)*S(.731,.476,|x|)*vein`. Add broad, coherent senescence only on explicitly dry organs. Let `τ=τ₀+.19 rib+.09 vein+.29 sori`, `ρ=base*(.83+.28H+.15s)*(1+.12vein−.18rib−.24sori)`. Compress direct peaks before the display stage through absorption and measured visibility, without red tip bias.

```text
aλ = exp2(−(1.43,.787,1.52)τ) * max(.061,.86−.36τ)
l = n·L, f = sat(−V·L)^5, q = sat(vis)*abs(l)
R = ρ*(E+ + sat(vis)*Sun*max(l,0))/π
T = β ρ aλ*(E− + sat(vis)*Sun*(max(−l,0)+.42f))/π
J = unit(V+skyDir), Bt=unit(n×Tangent)
cut = exp(−[(4.46 J·Tangent)²+(1.734 J·Bt)²]/max(.002,sat(n·J)²))
spec = cuticleScale*skyOpen*cut*(.042+.48(1−sat(V·J))^5) * skyRGB
radiance = AO*(R+T) + spec
```

Reproject the tangent off n. Guard a zero half-vector with n. This uses one anisotropic sky lobe and one shared canopy query in the analytic case. Morphology controls self-shadow and filtering. There is no per-fragment search for pinnae or moss tips.

### 2.8 A hue bound that survives the actual finish

F:378,493–501 multiplies the fern transmission (.32,.41,.055) by .66 and warm sun. C:18 supplies (4.60,4.15,3.25), S:17 supplies (7.20,5.85,3.65). With visibility, incidence, forward lobe and AO one, all other light zero, no mist or dither, at image center, applying RP:245–251,355–358 or NP:245–248,371–385 and the sRGB transfer gives the following CPU counterexample. It isolates a mechanism and makes no claim about a pixel's actual illumination.

| Path | Encoded RGB before correction | HSV hue | New 8-bit RGB for q=1 | Hue |
|---|---|---:|---|---:|
| R | (.90062,.91589,.42571) | 61.87° | (200,241,117) | 79.84° |
| NS | (.96762,.96845,.62048) | 60.14° | (224,253,165) | 79.77° |

**Tag living surfaces, carry the original radiance.** For the R6 graph only, in the existing opaque rgba16f color alpha write `2+q` for living tissue, 1 for other opaque surfaces and keep clear values unchanged. Here q is incident sun load above, including backlighting. For mat and shoot use `q=sat(vis)*sat(N·L)` with substrate N. Do not write this tag into depth, `GorgePos.w`, `WaterLayer.a`, `WaterPos.w`, a transparent blend or temporal validity. RP:110,124,255–265 reads only gorge RGB. Change RP:277–293 to use the center GorgeColor.a only when `GorgePos.w≥.5 && WaterLayer.a==0`. NP:`fs_sky_copy` 62–73 copies RGBA on a hit and supplies alpha one for sky. NP:155–159,179,233–238 overwrites water with alpha one. Read central `HdrColor.a` at NP:274. Keep this metadata unfiltered across spatial AA and any history path. Shade water, sand, fire, flowers and woody material normally. On blended water edges report the mixed population separately.

**Integrated range-in-alpha graph.** The [master schedule §3.2–3.3](04_master_epoch2_4_execution_blueprint.md#L300) stores metric range in **rgba32f** ColorHdr.a. Preserve that range for water and AA. Use the low nine mantissa bits of the blue f32 channel in the opaque writers only. Here q is continuous for shading. The presentation target loses at most 2/255 degree from q rounding. For finite nonnegative radiance use the following before the opaque store and after the unfiltered center load respectively.

```wgsl
let flags = select(0u, 256u | u32(round(255.0 * clamp(q, 0.0, 1.0))), live);
let b0 = select(rgb.b, max(rgb.b, 1e-8), live);
let encoded_b = bitcast<f32>((bitcast<u32>(b0) & 0xfffffe00u) | flags);
// In finish, read the center before any filtering or blending.
let bits = bitcast<u32>(opaque.b) & 511u;
let marked = opaque.a > 0.0 && wet.a == 0.0 && (bits & 256u) != 0u;
let tag_alpha = select(1.0, 2.0 + f32(bits & 255u) / 255.0, marked);
```

Every opaque material, including nonliving solids, must write this encoding. Sky has zero range. Water and falls write a different target. Each normal blue number changes by at most 511 ulps, below .0061% relative, apart from the explicit 10⁻⁸ black floor. Linear radiance readers need no decode. The diagnostic miss is `Opaque.a==0`. Verify all 257 codewords, a black live sample and untagged solids survive the real attachment and `textureLoad` round trip before accepting this ABI. It requires single-sample, unblended 32-bit color through the center fetch. Never apply this packing to a half-width, blended or resolved color target. Keep both encodings mutually exclusive.

**Last operation on tagged pixels**, after AA, mist, halo, exposure, tone curve, saturation and dither, just before the linear swapchain return at RP:358 and NP:385. Measure HSV on the lossless sRGB codes at presentation. Clamp mapped linear input to [0,1]. Define componentwise

```text
E(x) = 12.92x                       if x≤.0031308, else 1.055 x^(1/2.4)−.055
L(x) = x/12.92                      if x≤.04045,   else ((x+.055)/1.055)^2.4
c = E(mapped), Y′=dot(c,(.2126,.7152,.0722)), q=sat(tag−2)
H* = 84−4q, k=(H*−60)/60, b=.9278−.2126k
D = floor(255 max(0,min(max(c)−min(c), Y′/b, (1−Y′)/(1−b))))
if D<3 use D=0                       // explicit neutral, track the count
if D==4 use D=3                      // no feasible integer j for D=4
lo=(3D+9) div 10, hi=(13D) div 30   // unsigned integer division
j=clamp(round(kD),lo,hi)
B=clamp(round(255Y′−.9278D+.2126j),0,255−D)
out8=(B+D−j, B+D, B)
return vec4f(L(out8/255),1)
```

For green maximum, blue minimum and integer chroma D>0, `hue=60+60(G−R)/(G−B)=60+60j/D`. Thus `.30D≤j≤13D/30` gives **78–86°**. Encoded luma is `(B+.9278D−.2126j)/255`. The two gamut terms keep channels in range without independent channel clipping. The rounding changes encoded luma by at most half a code in exact arithmetic. Only D=1,2,4 have no legal j among positive 8-bit chromas. With D=0 the result is neutral, with undefined hue. I checked all 252 retained positive D values against 1,025 q values (258,300 combinations). The integer interval was never empty, with extrema 78° and 85.7143°. The equation constrains the red/green difference even for a strong transmitted peak. Output **linear** RGB to the sRGB target, with no second dither. Verify actual adapter rounding in the captured lossless output. Do not claim an exact hue for gray, a mixed medium or a compressed plate.

## 3. WGSL interface and load-to-draw contract

### 3.1 Ownership and concrete signatures

Use the additive **gorge_flora** route. Keep F's old public functions and constants unchanged. Put `gf_leaf_light`, `gf_display` and their lighting data below the existing helper definitions in F. Put geometry and packing in `stdlib/botany/rooted_sprays.wgsl`. Both are pure, with no scene constants, shader entries, parameters, shadow maps or storage declarations. The scene owns the fixed ranges, anchors, camera, wetness queries, site evaluation and entries. Leave bark fiber evaluation and the common mat field with the surface owner. One implementation of each function is shared by both scenes.

The signature blocks omit bodies. They specify WGSL types, parameter order and units. Use the following local data. Only `FloraVertex` crosses a storage boundary.

```wgsl
struct FloraVertex {
    p: vec3f, tag: u32,
    normal_oct: u32, axis_oct: u32, uv16: u32, attr: u32,
}
struct RsPoint { p: vec3f, n: vec3f, uv: vec2f }
struct RsSite { p: vec3f, n: vec3f, tangent: vec3f, habitat: f32, area: f32 }
struct RsBlade { root: vec3f, tip: vec3f, wing: vec3f, up: vec3f, len: f32, width: f32 }
struct GfLight {
    eye_dir: vec3f, sun_dir: vec3f, sun_rgb: vec3f, vis: f32,
    sky_dir: vec3f, sky_rgb: vec3f, opening: f32,
    front: vec3f, back: vec3f, footprint_m: f32,
}
struct FloraVary {
    @builtin(position) clip: vec4f,
    @location(0) world: vec3f,
    @location(1) normal: vec3f,
    @location(2) axis: vec3f,
    @location(3) uv: vec2f,
    @location(4) params: vec3f,
    @location(5) @interpolate(flat) tag: u32,
}
```

Use the campaign's root-relative `RsPoint` API for local organs and one world translation at pack time. Supply axis as the rest forward or growth direction, wing as its orthogonal right, distances in metres. Four-corner input is binary, axial subdivisions live in the cell decoder. The fold's corner number follows §2.2. Its axis lengths come from the blade descriptor. The following signatures are sufficient to separate reusable forms from quotas.

```wgsl
fn rs_fold(b: RsBlade, side: u32, corner: u32) -> RsPoint
fn rs_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32,
            cell: u32, corner: vec2f) -> RsPoint
fn rs_mid_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32,
                cell: u32, corner: vec2f) -> RsPoint
fn rs_nest(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32, uv: vec2f) -> RsPoint
fn rs_taro(axis: vec3f, wing: vec3f, len: f32, uv: vec2f) -> RsPoint
fn rs_shoot(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn rs_bough(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn rs_limb(a: BranchEnd, b: BranchEnd, face: u32, corner: vec2f) -> RsPoint
fn rs_pack(pt: RsPoint, axis: vec3f, tag: u32, wind_cs: vec2f, params: vec3f) -> FloraVertex
fn rs_bent(p: vec3f, wind_cs: vec2f, seconds: f32) -> vec3f
fn gf_leaf_light(tag: u32, uv: vec2f, n: vec3f, axis: vec3f,
                 params: vec3f, light: GfLight) -> vec4f
fn gf_display(mapped: vec3f, tag_alpha: f32) -> vec3f
```

* `rs_frond` decodes [0,24) tube faces and [24,168) by `pinna=(cell−24)/6`, `uv=(vec2f(local%2,local/2)+corner)/(2,3)` in mathematical notation. Mid decodes [0,12) and [12,36) by quotient and remainder modulo two. Share the spine and pinna evaluator. `rs_shoot` is one 17-pair feather with support N, tangent and prescribed height. The 9-pair and 4-pair families reuse their library functions directly. `rs_bough` is a 25-pair crown twig with caller-supplied D, S, L, s from §2.4. Its first nine cells are stem, then `j=(cell−9)/2` and remaining bit is wing. Apply the raised-rig multiplier at descriptor construction, before the fold. `rs_limb` takes **world** station records carrying identical ring tangents, seams, radius and accumulated arc. Use `branch_surface` only at the corrected lateral foot. The two side conventions and this world-space exception belong in comments by those calls.
* Keep the table-layout tag distinct from the surface alpha. `gf_leaf_light` returns linear RGB and 2+q. One exhaustive organ switch maps the living variants to §2.7 parameters, passes working chart and thickness into one evaluation and routes all nonleaf cases to their own handlers. `gf_display` takes the normalized display tag after the graph's decode and returns linear display RGB. Opaque coverage is one. The normal shader path never calls either F cutout. The parallel plan's compatibility `gf_shade_cut` is unnecessary for these meshes. Retain that entry only for consumers of actual masked cards.
* Scene-local declarations can use the same names in separate shader roots. For the surface owner, `rs_habitat` returns (H,cover,m.y,g), `rs_bark` returns (gB,gT,E₀). Inputs `opening` and `moisture` are the growth inputs in §2.5, `chart_m` below is **(u,z in m)** with first component normalized, `radii` is (r,R₀). In the integrated material bake, let `hp_habitat` supply m.x consistently. Evaluate §2.5 at rest with the same static `Opening` on both sides of the root/material boundary when the grid is available. The §2.5 prior supplies O on R6. For a .512 m tile use the height profiles once in the page generator with `R₀=.512/(2π)` and repeat by `n=max(1,round(2πR₀object/.512))`. Read chart `(.512 n u,z)` and scale the transverse page slope by `.512n/(2πr)`. Keep the coarse mesh furrow f. Charge the page path **or** the analytic slope once. Never reapply both.

```wgsl
fn rs_habitat(p: vec3f, gn: vec3f, h: f32, opening: f32,
              moisture: f32, retention: f32) -> vec4f
fn rs_bark(chart_m: vec2f, radii: vec2f, footprint_m: f32, key: u32) -> vec3f
fn sample_host(host: u32, uv: vec2f) -> RsSite
fn rest_corner(pair: u32, corner: u32) -> FloraVertex
fn load_flora(vi: u32) -> FloraVertex
@compute @workgroup_size(64) fn grow_flora(@builtin(global_invocation_id) id: vec3u)
@vertex fn leaf_shadow_vs(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4f
@fragment fn leaf_shadow_fs()
@vertex fn leaf_vs(@builtin(vertex_index) vi: u32) -> FloraVary
@fragment fn leaf_fs(v: FloraVary) -> @location(0) vec4f
```

`rest_corner` owns one ordered range dispatch as in §2.1. Use one handler for each row. The handler divides by its row's constant stride, identifies the site, then resolves the organ and corner. Invalid indices are an explicit EMPTY result in release and a failed count diagnostic. Never silently choose a fern. In the R6 graph retain R:503–524 and N:945–970 entry names. R beauty instead returns G:`GorgeOut` 31–34 with `(vec4f(rgb,tagAlpha),vec4f(p′,1))`. NS returns the single color. In the integrated graph both use the signatures above, with §2.8 range encoding. The shadow pass needs only clip position and an empty depth fragment. Both draws are `cull: none`, opaque, depth-tested, no `discard`.

**Dependency order.** Import [value3](../../../stdlib/noise/value3.wgsl), cambered_leaves, forest_litter, pnw_prototypes, understory_shrubs, micro_sprigs, trunk_relief, branch_weld and F once in the geometry module's scope, then the new functions. This supplies `LeafPoint`, `rnd`, `grain3`, `wood_sorrel_leaflet` and `shed_cedar_fan` before use. Avoid an F ↔ rooted_sprays cycle. Use a single bare composition for these ambient helpers, respecting [the schedule import rules](../../../docs/spec_cards/schedule.md#L17). Replace the direct F import at [R master 14](../../../scenes/ravine_loft/ravine_loft.wgsl#L14) and N:22. Update v7's `gf::` uses on this path together. If NP remains a separate root, import F there for grading. Do not duplicate it when NP is merged. Do not import the parameterized pipe compute module or v6 scene templates. Keep helper libraries free of resource bindings. Use existing R parameters C:32–36 and v7 overrides N:25–26 in the current graph. In the merged graph follow the master parameter layout. No clock, eye, viewport, animation or probe may reach load-time code.

### 3.2 Vertex packing and addressing

| Byte | Word | Specification |
|---:|---|---|
| 0–11 | p | Rest world XYZ, f32. No half-float world positions. |
| 12–15 | tag | Low 8 bits organ, next 16 low bits of stable organ key, high 8 age or wood reference radius. All three corners of a triangle agree. |
| 16–19 | normal_oct | Unit rest N, octahedral SNORM16×2. |
| 20–23 | axis_oct | Octahedral growth T or moss substrate N in low 20 bits, motion in high 12. |
| 24–27 | uv16 | `pack2x16unorm` on the blade chart, or (circumferential u, rest arc / 32 m) on timber. |
| 28–31 | attr | Low byte reserved for motion. Three UNORM8 organ attributes in high bytes. |

Stride **32**, alignment 16. Reuse [v6 oct_xy and oct_normal 14–21](../../../scenes/north_shore_v6/types.wgsl#L14) with `pack2x16snorm` and inverse, for N, including positive sign at zero. Reorthogonalize the interpolated axis against the normal for anisotropy. Keep the independent support axis for moss. Before packing check the range of every channel. No clamping the 0/1 angular seam across a triangle. Duplicate corners must use identical world arithmetic even across that wrap.

**Axis and motion bit layout.** Apply the same octahedral map to the axis. For each of its two coordinates and W components use `sn(x)=u32(i32(round(511 clamp(x,−1,1)))) & 1023u` in mathematical notation. Let (x,y) be the encoded oct axis and (c,s) the encoded W. Write `axis_oct=x | (y<<10) | (c<<20) | ((s>>8)<<30)`, `attr=(pack4x8unorm(vec4f(0,params)) & 0xffffff00u) | (s & 255u)`. Recover s by `((axis_oct>>30)<<8) | (attr & 255u)`. For each 10-bit extract k use `(i32(k ^ 512u)−512)/511` in float after signed subtraction. Unpack the three UNORM attributes from yzw. Only the latter three travel to the fragment. The shadow stage can omit N and UV.

Use private organ codes 0 EMPTY, 1–10 sword, nest, taro, salal, palm, bamboo, vine leaf, alder, cedar, redwood, 11 moss, 12 bole, 13 log, 14 limb, 15 culm, 16 dry, 17 bloom, 18 live rachis or petiole, 19 aerial rope, 20 mineral. No collision with F's old identifiers because a legacy ID never enters this dispatcher. Give live stems the parent leaf's coefficients with τ₀ increased by .18 and β halved. For these store parent species in the top byte, otherwise use round(255 age) for leaf tissue. For wood encode `max(1,round(255R₀/1m))`, decode by 1/255 m and compute the circumferential count from this same R₀ at every sample. The actual static site radii are below 1 m. Use a full u32 seed for placement before truncating, then the same decoded key for all fragment calls.

* Leaf parameters are (AO, ℓ/2.50, full width/1 m), `AO=.72+.28 S(0,.60,v)` at rest for a free blade. Use interpolated centerline arc instead of zero on stems. Preserve the same A on all width samples at one station.
* Moss parameters are (H, wet prior, tip). Take wet prior as μ in §2.5. Modulate with actual water/wet film at shading. Wood parameters are (f, max(1/255,r/2.5 m), join). For dead litter and flowers use A=0, AO=.78→1, length and width as for a leaf. Use a darker dry albedo (.116,.060,.021) and roughness .82. Keep any dead material still attached to a living axis on its parent's A.
* Decode W with the same expression in both vertex entries. Clip all EMPTY corners at (2,2,2,1) with defined zero varyings and finite default normal before any normalization. The shadow path can read p, tag, axis_oct and attr only. The beauty path reads and unpacks once per invocation. The independent paired triangles of a micro-sprig may differ in tag, never within one triangle.

### 3.3 Dispatch, address proof and schedule substitution

Use [v6 main:7,56–65](../../../scenes/north_shore_v6/main.loft#L56)'s two-v4 allocation precedent and [smoke_use_wgsl:9–22](../../../scenes/smoke_use_wgsl.loft#L9)'s read/write aliases. The Loft row declares the physical stride. Only the typed WGSL struct reads the bytes. [caustic_splat:6–13](../../../stdlib/render/caustic_splat.loft#L6), [its two buffer declarations](../../../stdlib/render/caustic_splat.wgsl#L5) and [the optics bench](../../../scenes/optics_aaa/bench/main.loft#L12) show a one-time producer and later render reads.

```wgsl
@group(2) @binding(0) var<storage, read_write> FloraWrite: array<FloraVertex>;
@group(1) @binding(0) var<storage, read> FloraRead: array<FloraVertex>;
```

Let Q be the total pairs, S the caster prefix length, Q₄ the start of the micro tail. Invocation q=id.x immediately returns for q≥Q. For q<Q₄ write corners 0…3 to `4q+c`. Otherwise write six independent slots at `4Q₄+6(q−Q₄)+c` using local micro vertex `6((q−Q₄)%4)+c`. Every row is written once including rejected sites. For draw index vi set q=vi/6, c=vi%6 using integer arithmetic. Read `4q+[0,1,2,0,2,3][c]` before Q₄, the six-slot expression otherwise. Thus the two regions meet at 4Q₄ without overlap, and exclusive upper bound is `4Q₄+6(Q−Q₄)`. Avoid evaluating an unsigned tail subtraction under the wrong branch. Use identical dispatch addressing for both eyes and the sun.

| Quantity | R | NS |
|---|---:|---:|
| Q, S, Q₄ | 48058, 32402, 44858 | 45238, 36120, 43318 |
| Workgroups of 64, excess threads | 751, 6 | 707, 10 |
| Storage rows, last valid index | 198632, 198631 | 184792, 184791 |
| Payload bytes | 6356224 | 5913344 |
| Logical reads if 32 B per invocation | 14.733 MiB | 14.897 MiB |
| R6 authored image sum + this table only | 53.732 MiB | 39.219 MiB |

The logical traffic is an upper count of shader payload, excluding transaction granularity and cache effects. Do not infer bandwidth or duration from it. Position/tag are together in the first 16 bytes. Zero atomics, zero workgroup memory, no f16 arithmetic, no holes, two triangles per group of six draw IDs. The schedule fragment below uses the **integrated** imports of the [master graph](04_master_epoch2_4_execution_blueprint.md#L184) and its `s` alias. Insert the struct outside Main and the table and producer after the gather. Replace the two botany draws in place. Intervening sky, solid, water and finish dependencies stay in their original order.

```loft
struct FloraRow { a: v4, b: v4 }
# Within schedule Main
table(Flora, row: FloraRow, capacity: 198632)
pass grow on load reads [Rest, Opening, Linear] writes [Flora as FloraWrite] {
  dispatch(s::grow_flora, 751)
}
pass shadow_botany reads [FrameUniform, Flora as FloraRead] writes [SunShadow] {
  draw(s::leaf_shadow_vs, s::leaf_shadow_fs, vertices: 194412, cull: none, blend: opaque)
}
# Existing sky and solid here
pass botany_pass reads [FrameUniform, Flora as FloraRead, SunShadow, Bounce, Opening, Linear, Pigment, Relief, Wave] writes [ColorHdr, DepthBuf] {
  draw(s::leaf_vs, s::leaf_fs, vertices: 288348, cull: none, blend: opaque)
}
```

NS substitutes 184792, 707, 216720, 271428 respectively. Read only actually used entries. In the R6-only graph omit the load reads, use pure rest host functions at load and R6's eye/shadow inputs plus FloraRead. Use R6 targets and names as in §3.1. FrameUniform is a draw input. Never read the write alias in a later pass. R6-only pass counts including the existing DFG initializer become 9 R and 8 NS. No extra steady-state draw. All branches referring to a site must derive the identical accepted root. Derive the log and trunk host using pure samples, never a read of a neighboring workgroup's output in grow. Keep major trunk, crown and fork placement upstream of occupancy. Use the same fixed macro sites to construct the ≤128 `Rest` proxies at load, with amplitude zero at the rest pose. Compute micro acceptance downstream of opening. This breaks the only potential cycle.

**How this stricter combined vertex and time gate changes the master proposal.** Its R two draws at 266,400 each total 532,800. The N solid count includes timber. Its per-pass time allocations also exceed this brief if both are spent. For this plan substitute §2.1's rows **as a unit** for that root-count table and both draws. The campaign's 104-cell fern and 6-cell tuft do not index a 168/36-cell fern or 17-cell feather. Freeze the row ranges together with the functions. Keep the `RsPoint` names once. Replace `Roots`, `RootsOut`, `roots_cs` and `seat_roots` with this single table, aliases and producer. Keep all other group-3 binding indices stable. Retire the two unused slots without dummy declarations. Retain the full `Rest` host atlas and the other GI passes. This costs one additional storage buffer at grow and in each botany vertex entry, none in the fragment stage. Retain separate geometry and sky occupancy diagnostics.

* The count 347,136 R / 139,728 NS in §2 is the **R6 solid graph**. In the master graph use its higher density floor, cliff, shrine and stone allocations with §2.6's rock distribution. R retains 84,992 solid pairs. NS uses `128×176 + 6144 + 96×10×8 + 64×32 + 4×8×8 + 12×10 = 38,776`. All woody stems, saplings and the log are represented in the flora table. Remove the parallel stem/limb/snag calls. Each master solid draw becomes 509,952 / 232,656 vertices. Counting `m(n+1)+2` corners per capped rock gives 87,937 / 41,393 distinct solid chart records, both below the proxy reservation at 97,280. With unchanged water, falls, sky and finish from that plan, the two complete schedules submit **1,724,724 / 1,064,586** vertices respectively. The 500k limit here is specifically botany.
* Master §3.3 starts at 75,522,060 bytes. To preserve its 75 MiB allocation remove 524,288 bytes of Roots, and use 1536² depth32f in place of 1792², saving 3,407,872 bytes. Add the exact cache bytes above. That gives **77,946,124 / 77,503,244 B**, or **74.335 / 73.913 MiB** of accounted images plus cache. Only 697,076 / 1,139,956 B remain for other resources at that target. Validate actual storage, allocator overhead and residency. Refit bounds and derive PCF offsets from texture dimensions. For unchanged extents the R texel grows to 20.8×23.4 mm, NS 18.9 mm. Start normal bias at .6 texel, cap at two. Compare the edge of a pinna and a branch crossing a receiving wall against the 1792 control. A failed shadow comparison blocks accepting this substitution.
* [Schedule determinism and bindings 27–40](../../../docs/spec_cards/schedule.md#L27) and [physics provenance 32–37](../../../docs/spec/README.md#L32) are separate constraints. Whole-WGSL writes are unsuitable inputs to a typed Det physics consumer. Keep Flora entirely within these render entries. Require **every pass** in the actual offline receipt to report det true and require repeatable frame hashes. If a target version rejects provenance, stop that path at integration and keep the same §2 geometry functions and ranges on the master root atlas, evaluating vertices at draw time. Retest the timing gate. Never mark a pass nondet, waive a check, or change Rust.

## 4. Cost prediction and acceptance for later epochs

### 4.1 What the 3 ms budget buys

I paired columns 1 and 3, zero based, **per frame** of the two 45-frame raw profiles linked at the top ([R pass names 116ff](../../../out/ravine_north_shore_goal/renders_r6/prof_ravine_loft.json#L116), [N 103ff](../../../out/ravine_north_shore_goal/renders_r6/prof_ns_v7.json#L103)). The capture reports Apple M4 (Metal), f32 requested, `contended:false`. The campaign reports 1280×720. The profile files do not establish the camera and animation overrides. GPU frame F equals the row sum to within 4×10⁻¹⁵ ms. Let B be that paired botany sum, G column 2. Sort the chosen 45 values and use index 22 for p50 and .2 times index 41 plus .8 times index 42 for p95, following [build_scorecard 291–315](../../../out/ravine_north_shore_goal/build_scorecard.py#L291).

| Milliseconds, p50 / p95 | R | NS |
|---|---:|---:|
| Measured F | 15.290 / 17.428 | 8.356 / 9.606 |
| Measured B | 3.438 / 4.159 | 1.320 / 1.987 |
| Measured F−B | 11.644 / 13.580 | 6.912 / 7.900 |
| Replay F−B+3.00 | 14.644 / **16.580** | 9.912 / **10.900** |
| Replay F−B−aG+2.45+.15, a=.25 R and 0 NS | **12.351 / 13.817** | **9.512 / 10.500** |

The last two rows are counterfactuals. They preserve the observed nonbotany covariance, hold botany constant, and omit variance of changed passes. For that final row set engineering targets **.65 ms shadow, 1.80 ms beauty, .15 ms incremental finish**, leaving .40 ms inside 3.00. In R, a 2.60 ms replacement with terrain unchanged still gives 16.180 p95. The 25% reduction assumes the other lane actually saves that fraction of G. With that reduction and 3.00 ms all-in, p95 becomes 14.217. Greater savings may be necessary when water, AA, GI, pages and denser hosts land. NS retains the old solid cost in the replay even though the new plan moves timber into B. The extra headroom there must cover this change, material and lighting costs. These inputs cannot establish M4 shader time. No sum of independent pass p95s establishes frame p95.

The hot path removes procedural placement evaluations in both projections, all trigonometric alpha searches, all shadow-fragment material work and the second beauty cut. It adds a cached fetch, one sinusoidal bend, normal adjustment on the eye path, extra real facets and two-sided irradiance. In particular NS submits 197,748 more botany invocations than R6, partly transferred from terrain. Increased filled area and small-triangle setup are the performance risks. Profile **paired** shadow and beauty timestamps and the incremental finish cost using a matched grade-on/off control. Record both p95(B) and p95(B) plus a conservative measured grade increment. Require the latter ≤3.0 and directly measured p95(F)≤15.0. Price any extra coverage, depth or live growth pass here as well. Budget the replacement load producer at 30 ms cold in the master graph, test cold separately and report maximum first-frame latency. Never average it away.

If the paired gate misses, identify the bottleneck from a depth-only draw and a constant-radiance control. For setup cost, remove one ordinary rim spray per tip in the original R6 rig (32×25×12 = 9,600 invocations), or one per remaining ordinary tip in the raised rig (26×25×12 = 7,800). Preserve the tested cross-canyon tips. NS can drop the second cedar per tip first (72×37×12 = 31,968). For fragment cost, keep the actual folds. Sample the grid once for unresolved leaves, evaluate opposing hemispheres from that one moment and use the four-tap shadow beyond the 9–11 m transition. Check direct and underside masks. After any cut recompute ranges, S, Q, Q₄, dispatch and capacity together. Never reduce the submission number without changing the family ranges. A quality loss or missed p95 is a failed candidate.

### 4.2 Evidence to collect

1. **Static and deterministic.** Later builders run `loft wgsl-check --forbid-holes --json` and `loft check SCENE --offline --json` on both roots as authorized by the [charter](../00_CAMPAIGN_CHARTER.md#L5). Confirm no changes attributable to the campaign under `crates/`, zero shmem, no shader holes, no screen derivatives, fixed loops and all passes Det. Reconcile the last valid slot, first/last of each family, EMPTY count, finite data, tag uniformity, UV seams, support-host identity, distance of the rooted center to its prescribed triangle and normal orientation. Target rest anchoring within .1 mm of the specified buried point and moving gaps below .25 mm or half the supporting radius, whichever is smaller. Check equal rest and deformed coordinates at every shared station, both projections and both sides of the angular wrap. Any unexpected zero-area triangle fails. Count deliberate rejects separately.
2. **Structural ablations.** Save aligned beauty, unlit clay with uniform albedo, solid depth, normal, material/site ID, accepted root and sun visibility views. Switch microshoots off while keeping cover fixed. In each close scene at least three distinct attached clusters must break a rock, bank or log outline by ≥2 px and disappear in the depth difference. A normal-only difference fails. Test a rotated key on a bole and log with color fixed. A flute must change both the outer profile and shadow while narrow fibers stay registered along the axis. Compare a near frond edge-on and at ±.15 m dolly. Distinct leaflets must occlude one another, reveal an underside and remain attached. Repeat without cuticle to isolate wax. Confirm the bare branch, yellow blanket and pale knot/fleck population are gone without deleting useful mineral contrast.
3. **Sky and composition.** Evaluate §2.4 at cam 0, anim 0, 1/6, …, 1 and across the dolly. Require ≤921 raw sky pixels **and** ≤921 bright neutral pixels in the whole upper third per 720p hero. Report both counts and the largest connected opening separately. Protect the fall, notch, open arch, right-bank sand and patches of transmitted sky. In NS check the direct ray to the flame, broken creek reflections and an unblocked sun patch, especially at cam 2. Never use haze as the occluder. If the camera changes, reproject all measurement boxes by landmark first.
4. **Color.** At full resolution capture the unfiltered geometry ID and continuous q alongside the lossless 8-bit presentation. For each living family and moss-dominant mat split q≤.15, .15<q<.60 and q≥.60. Report pixel counts for all three, neutral counts, alpha/water exclusions, pre/post Y′ and chroma percentiles and the min, median and max HSV hue over every chromatic sample. Require 78–86° in every populated group. Require both sun and shade in the scene. Check tag recall against the independent organ IDs and cover mask. An empty bin caused by missing lighting, an untagged class or bleaching to gray fails. For pre-lock chroma ≥8 codes demand ≥95% still chromatic. Compare the ungraded blade to the final with sky, water and fire as negative controls. Inspect for halos at thin branches and wet edges. Use adapter bytes before any WebP encoding.
5. **Legibility and motion.** Compare both whole frames at matched 960×540 and matched landmarks at native size. Review true 220×220 crops enlarged to 512 px, with source center and dimensions logged. Use R crown (625,110), palm (820,110), fern (270,160), bank (1090,530) and NS bole (175,210), log, salal/fern, shrine and moss rim. Clamp origins to stay on-image. Inspect regular spacing, curled tips and silhouettes through a 6 s sweep. Look for holes, detached feet, thin tips flashing on/off, grid repetition, one-pixel fireflies, shadow swimming and transition seams. Require separate human judgments against the references at cams 0, 1 and 2. Whole-image gradient RMS is a diagnostic only. The proposed +.7–1.0 or +.4–.5 require independent review. Those audit opportunities overlap.
6. **Live measurements belong to the later orchestrator.** Follow the repository's exclusive `agent-build --zero-contention` and `tools/gpu_lock.sh` policy. Keep f32, det-only, 1280×720, Apple M4 Metal and identical camera/anim overrides. Collect cold load separately, then at least 300 warm GPU frame rows per fixed representative view and the same motion sweep. Record revision, shader hashes, flags, load times, frame count, paired and full p50/p95, per-frame hashes, peak allocation scope and contention. Repeat after reload and reversing camera order. Identical inputs must reproduce hashes. Reject contended runs for timing comparisons. Only the new receipts and a fresh independent audit can substantiate the 7.8–8.5+ goal.

### 4.3 Code economy

[The R6 census](../../../out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md#L5) has scene raw / unique nonblank 1,922 / 1,456 and 1,925 / 1,393. Its four shared modules contribute 2,257 / 1,696 before cross-file deduplication. [The script 69–74,96–110,130–138](../../../out/ravine_north_shore_goal/build_scorecard.py#L69) names just those four and mixes nonblank and unique in some ratios. I recounted the direct scene-plus-four unions as **4,179 / 3,131 R and 4,182 / 3,064 NS**. The eight newly used source files in §3.1 including value3 add 549 raw / 464 unique on their own. Including those and frame_uniform, the corresponding controlled pre-edit sets are 4,753 / 3,611 and 4,756 / 3,544. Those figures exclude DFG/OpenPBR and any additional future modules.

To keep the twofold target against 8,130 captured unique lines, allow **4,065** per complete dependency union. Count every transitively referenced file in full including comments and inherited helpers, report the scene-only and direct-library sets separately, and deduplicate stripped nonempty lines once per scope. Replace R's obsolete placement/masks and N:191–286,351–363,615–1015, superseded material evaluation and repeated finish plumbing at integration. Preserve the genuine site descriptors. Reuse intact modules where they earn their cost. If the final manifest is too large, retire unreachable imports and duplicate paths across lanes. The master's 225-line incremental botany allowance cannot cover all newly reached dependencies by itself. Do not count source compaction, omitted dependencies or deletions from unrelated consumers as savings.

**Decision for Epoch 2.** Freeze the address ranges and support sampler first. Implement the shared fold, seated pinnae, tube stations and real shoots in one pass. Land the lighting equations and range-safe display decode with the same interface. The first decisive view is clay against sky with wind held fixed. If the frond fan, moss rug or smooth log still reads there, the missing work is geometric.

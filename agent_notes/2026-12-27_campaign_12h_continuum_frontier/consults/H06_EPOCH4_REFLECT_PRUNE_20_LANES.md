# Hour 6 · Epoch 3 reflection and Epoch 4 stack order

**Move the bone. Keep the skin free to slide. Make the same section work on a tree.**

Fund **D05, M07 and M05** as the shared work. Judge them by **E06** at conversational distance and **W03** from the ground. Give **N01** one chance to beat simple pose interpolation on an unseen compound expression. Those six start together. [The dispatch file](epoch_4_stack_order.json) gives the exact scenes, handoffs and cuts for all 20 ranks.

The strongest result of Epoch 3 is a change in what a shot can show. In Basalt Pass the viewer loses sight of the flame, yet the arch still sees it. On the deck the pilot’s hand reaches one object and casts its shadow on another. **Demand that same independence of camera and light on the face.** As the cheek rises it should shorten the visible lower lid, shade the wing of the nose and leave the temple quiet. If it takes a labelled 8× crop to see a better expression, stop.

| [W01 · Flame behind the horn](../epoch_3/W01_basalt_pass_torch_world/metal/hero.webp) | [W02 · Glove on the ankle plate](../epoch_3/W02_mech_deck_world/metal/sealed.webp) | [K01 · Backed armor in the river](../epoch_3/K01_walking_armored_rhino/metal/rear.webp) |
|---|---|---|
| ![Horn occludes the lamp while the arch stays warm](../epoch_3/W01_basalt_pass_torch_world/metal/crossing.webp) | ![Five fingers cast across the ankle below the blue shafts](../epoch_3/W02_mech_deck_world/metal/hero.webp) | ![Articulated armor and reflected legs in shallow water](../epoch_3/K01_walking_armored_rhino/metal/hero.webp) |
| [M02 · Facets across the cheek](../epoch_3/M02_cheek_return/REPORT.md) | [M03 · Margin, wet contact and iris](../epoch_3/M03_lid_contact/REPORT.md) | [V02 · Inspect the bridge and chin](../references/elf/tauriel_portrait.png) |
| ![Hard seams across the raw clay host](../epoch_3/M02_cheek_return/metal/clay_on_3q.webp) | ![Lid and meniscus on the globe](../epoch_3/M03_lid_contact/metal/eye_wet.webp) | ![Copper braid, luminous near ear and prominent tip in profile](../epoch_3/V02_tauriel_silvan_master/metal/profile.webp) |

*Existing Metal stills. The W01 and W02 headings open the other state. The last opens the supplied three-quarter reference.*

## What cleared the visual bar

I checked the [ledger](../CAMPAIGN_LEDGER.md), [H05’s 100 ideas](H05_CONTINUUM_MESOSCALE_SHAPE_100_IDEAS.md), [six H05 experiments](H05_MESOSCALE_TOP_LANES.json), all 13 Epoch 3 reports and the saved device evidence. The reports describe CPU replays and leave Metal open. The sibling `metal/*profile.json` files add **17 Apple M4 Metal traces of 60 advancing frames each**. The tables use `gpu_frame_ms`, ordinary median and sorted frame 57 for p95. **C** means contended. **U** means the trace reports `contended=false`. Only K01, V02 and M03 have U. These are observations, with no new runs or final timing certifications. Resolutions follow the shot records. Geometric counts below come from the authors’ offline checks.

| World · 1536×1024 | p50 / p95 ms | What to carry forward |
|---|---:|---|
| [W01 Basalt Pass](../epoch_3/W01_basalt_pass_torch_world/REPORT.md) | [6.25 / 9.41](../epoch_3/W01_basalt_pass_torch_world/metal/w01_profile.json) C | At crossing the horn wins at 1.535 m, ahead of the 1.859 m light. The warm underside of the arch survives. Use the common eye depth and separate lamp visibility. The fixed ochre sample cannot explain a moving red shield. |
| [W02 Mech Deck](../epoch_3/W02_mech_deck_world/REPORT.md) | [7.14 / 8.145](../epoch_3/W02_mech_deck_world/metal/w02_profile.json) C | A 250 mm foot drop, a legible glove shadow and sliding shafts share the set. At the sealed setting 0/262,144 test rays pass. Of 16 louver states, transmission starts at index 7. The orange hand shadow survives shutting out daylight. |
| [K01 The Crossing](../epoch_3/K01_walking_armored_rhino/REPORT.md) | [4.02 / 4.04](../epoch_3/K01_walking_armored_rhino/metal/k01_profile.json) U | The rolling joints read against a bright sky and the planted feet have reflections. All 64 oblique probes find lip → air → backing, zero sky leaks there. The 55.9 KiB scene, shader and bind payload drives a mesh-free body. Working tables cost 26.22 MiB. |

W02’s exact p95 is 8.144875 ms, shown to three decimals. W01 and W02 combine triangles with analytic solids. K01 earns the zero-mesh claim. Its strongest idea is the fold **behind** the plate. A broad dark slot at a joint reads as depth because the viewer can see what is inside. That is the reason to give M07 equal priority with the new head.

### Pick the groom by the silhouette

All nine entries below are **1024² frame p50 / p95 ms, C**. The links open the three reports. Different receivers, guides, cameras and lights prevent a controlled speed ranking.

| Groom | Heroine | Elba | Silvan | Decision |
|---|---:|---:|---:|---|
| [B04 ribbons](../epoch_3/B04_ribbon_strand_groom/REPORT.md) | 6.16 / 7.15 | 8.35 / 9.97 | 10.88 / 12.09 | Keep the [pale part](../epoch_3/B04_ribbon_strand_groom/metal/heroine_part_front.webp), long locks and copper weave. The part closes without a black seam. Soften the grouped roots and striped neck shadows. Its receiver is lighter. |
| [B05 directional volume](../epoch_3/B05_directional_volume_groom/REPORT.md) | 8.78 / 13.00 | 10.45 / 11.76 | 12.42 / 14.41 | Choose [Elba’s tight coils and silver over dark](../epoch_3/B05_directional_volume_groom/metal/elba_coils_front.webp). Reseat the temple first. Two links crossed and first-10-mm p95 clearance was 5.552 mm against 1 mm. |
| [B06 swept curves](../epoch_3/B06_swept_curve_groom/REPORT.md) | 13.31 / 14.57 | 14.12 / 16.80 | 8.89 / 10.77 | Keep re-entry for exceptional curls. Two passages of one guide cut rear transmission from 41.85% to 17.53% in replay. The 2.00 ms resolve belongs to Silvan alone. |

[**V02**](../epoch_3/V02_tauriel_silvan_master/REPORT.md) is the best integration evidence. [4.80 / 5.81 ms U at 1024²](../epoch_3/V02_tauriel_silvan_master/metal/v02_profile.json) buys a [finished portrait](../epoch_3/V02_tauriel_silvan_master/metal/hero.webp) with B04 braids, M01 relief, a clear ear window and thickness-dependent backlight. In the paired CPU views upper ear red rose 0.226 against 0.023 at the root. Preserve that gradient. The crown still looks combed into equally spaced rails. The bridge, projecting tip and lower jaw carry too much weight against the single reference. That judgment is directional. There is no matched profile photograph.

**Correct the timing story.** V01’s [Heroine](../epoch_2/V01_m13_live_roster/metal/m13_heroine_profile.json) records 64.96 ms median with 47.25 ms resolve. [Silvan](../epoch_2/V01_m13_live_roster/metal/m13_silvan_elf_profile.json) records 55.35 and 37.30 ms respectively. Both are contended. Retire the 8×, 13.5× and 23× comparisons and reciprocal-FPS headlines. V02’s 2.49, 0.73 and 0.48 ms ribbon, edge and order medians add to 3.70 on paper. Their GPU commands overlap. Likewise B05 Elba’s 4.39 ms inherited `shade_visible` leaves no measured “5 ms groom” by subtraction. Animated wind at V02’s default 29° also says little about a full head turn.

## Where the face still fails

| Prototype · 1024² | p50 / p95 ms | What the shape earned and what it exposed |
|---|---:|---|
| [M01 displaced Fair](../epoch_3/M01_human_mesoscale_continuum_shape/REPORT.md) | [7.09 / 11.39](../epoch_3/M01_human_mesoscale_continuum_shape/metal/m01_profile.json) C | [Off](../epoch_3/M01_human_mesoscale_continuum_shape/metal/clay_off.webp) → [on](../epoch_3/M01_human_mesoscale_continuum_shape/metal/clay_on.webp) gives the lower lid, cheek and lip unequal planes. Newly blocked nasolabial area grows from 0.88 to 13.39 mm² with expression. The [smile](../epoch_3/M01_human_mesoscale_continuum_shape/metal/smile.webp) still looks pinched. Retain the mobile pad. Cut the permanent bag under the eye. |
| [M02 cheek](../epoch_3/M02_cheek_return/REPORT.md) | [5.53 / 6.47](../epoch_3/M02_cheek_return/metal/m02_profile.json) C | Eight consecutive loaded stations show ≥0.536 mm reversal and ≥0.427 mm air. Against the equal-area graph only 79/65,536 sampled rays changed intensity by >0.01 at one adverse rake and zero at the other. Use the simple pad on a tie. Keep the return as a transfer test. |
| [M03 lid](../epoch_3/M03_lid_contact/REPORT.md) | [5.89 / 10.32](../epoch_3/M03_lid_contact/metal/m03_profile.json) U | 12 KiB of instance records. The upper lid takes 1.51 mm of the globe from light into shadow at half blink. No exposed globe at closure. The wet line has a physical seat. Six frames exceed 10 ms. Even this isolated eye needs attention in motion. |
| [M04 lips and alae](../epoch_3/M04_oral_alar/REPORT.md) | [5.36 / 5.91](../epoch_3/M04_oral_alar/metal/m04_profile.json) C | 58,240 B of records. [Both arcades](../epoch_3/M04_oral_alar/metal/lips_open.webp) appear through a 6 mm aperture and disappear on seal. Nasal radius stays ≥0.5728 mm. The outer lip still looks attached in pieces and the sill reads better in close-up than at 1×. |

**The hidden failure is the surface between features.** [D04](../epoch_2/D04_closed_volume_head/REPORT.md) matched its own neutral GNM outline within 0.413% of width at p95 across five views and kept seven air paths. Its 713 fitted balls meet at hard minima. Filtered normals concealed their joins. Under geometric normals a cheek becomes a fan of facets and the wing of the nose breaks into beads. Adding better lips to that surface makes the mismatch easier to see.

M02–M04 each reuse the same 101,584-byte GNM-derived bank without loading GNM weights at runtime. M01 uses displaced V01/C03 triangles. **For D05 and N01, remove GNM from construction and training as well as playback.** Keep the old assets as controls. Retain the useful ideas of semantic anchors and local expression channels. A small synthetic drive set earns no claim of full 383-channel compatibility.

### The 11 photographs overturn the easy likeness story

- [E03](../epoch_3/E03_skull_cage_likeness/REPORT.md) lowered Elba’s visible contour RMS from 3.59% to 2.48% of eye spacing, **31.0% better**. Hemsworth went from 2.59% to 3.66%, **41.3% worse**. His microphone view alone went from 1.22% to 3.89%. Shading gains were just 4.7% and 3.0%. The [seated comparison](../epoch_3/E03_skull_cage_likeness/seated.webp) still shows the recessed cheek meeting a fixed globe with a goggle-like rim. A smoothed all-photo refit cannot rescue the held result.
- [E04](../epoch_3/E04_carved_carrier_likeness/REPORT.md) removed up to **9.84 mm and 8.73 mm** of proposed edits through its production safety guard. These are observed attenuations in that rig. A universal GNM clamp has not been established. The cutters changed **0/39,297 and 0/38,951** boundary samples. The outer fit earned the contour change. Keep the cavity lessons. Stop spending identity freedom on cuts inside a fixed outline.
- Neither lane has a saved Metal profile or independent recognition verdict here. Their masks differ. Beards hide the jaw and no true side view measures projection. Bare studies separate the two skulls yet leave the most important question open. **Can a viewer name each person when the coat, hair styling and light change?**

## Permanent prune

| Stop funding | Keep and spend the saved time on |
|---|---|
| **V01’s 47 ms monolithic groom** and its mandatory full receiver | B04 long locks, B05 coils and beard, B06 only where a second crossing is visible. Reseat roots against the new head. |
| **E04 piecewise likeness cutters on clamped GNM** | Change skull support and tissue thickness before fitting the nostril or lid. Preserve contact safety. |
| **D04’s hard-union balls as close-up human skin** and smoothing that hides their seams | Its closed-volume semantics, separate teeth, air witnesses and ray ordering. Rebuild the bounds. |
| **Bald likeness showcases** or a different wig on the same face | Use dry clay briefly to find defects. Require both dressed people in motion, individualized sections and the winning groom for each. |
| **Verification bloat** including proof-only lanes, bigger sample counts after a visible failure, crop-only victories and mixed-load speed ratios | One predicted image change, one competing explanation, one adverse view, a real device shot and the checks that catch a bad join, leak, crash or false timing. |

These are permanent cuts to the approaches. Preserve the old evidence unchanged.

## Where new work earns its cost

### 1 · D05 and M05 — smooth support, separate contact

**Start with the strip of light crossing the temple.** Author broad ellipsoids from skull, jaw and tissue anchors. Give the orbital floor a clearance constraint. Fit the outer tissue over the floor with freedom to slide laterally. A complete raised ring around the orbit is an immediate rejection.

Use a compact field, inside negative, with local ellipsoid coordinate `uᵢ = Aᵢ(x−cᵢ)`.

```text
F(x) = 1 − Σ wᵢ max(0, 1 − dot(uᵢ,uᵢ))³
```

The kernel and its first two derivatives vanish at the boundary. Outside the supports F is positive. Require nonzero gradient on the skin and one connected intended envelope. This gives a regular C² carrier. **F has no unit-distance guarantee.** Over each ray segment between support entries and exits, the active terms form a polynomial of degree at most six. Use full swept ellipsoid bounds, skip sign-definite Bernstein intervals and subdivide ambiguous intervals including grazing cases. Reject unresolved work. The old power cells discard contributions the smooth field needs. Test a fixed-tree cubic smooth minimum of the same broad quadrics as a cheaper rival. Choose on moving clay, viable openings and full-frame time.

Use H05 #52 and #56 at the cheek, ala and lip junction. Excise the old wall only inside the replacement volume. On a shared collar blend compatible implicit sheets with `s(t)=t³(10−15t+6t²)`, including its derivative in the normal. Match the same occupancy along the collar and check regularity after blending. Keep opposing lip walls, fluid, globes and teeth distinct. **C² applies to continuous skin and its smooth joins.** A contact or an open air channel must remain distinct. Rebuild the two ear, two nasal, two lip and interincisal witnesses on the new pose.

M05 measures shortening in the material frame **before** relief. Subtract elastic take-up, spend the remaining arc on a tapered fold and allow tangential slip over bone. Reuse M01’s unequal pad and groove through M02 exactly once. Crow’s-feet branch under squint. A clench widens masseter independently. Two sternocleidomastoid insertions change the loaded side under head rotation relative to the chest, while platysma pulls a broad sheet under the jaw. Rigid motion adds no fold. The distinction between actor rotation and neck rotation is the cheapest decisive test.

**D05 design allocation in ms** — 3.25 macro intersections, 1.65 local sections, 0.65 pose, 1.20 shared key visibility and 0.85 skin and resolve total **7.60** against **<8**. Count the complete M02–M05 head. M03’s observed tail makes this ambitious. Run one pose, one interval traversal and one lighting path, sharing intermediates. Never concatenate three independent 1024² demos.

### 2 · N01 — train on 3D corrections with the camera absent

Generate **6,528 synthetic pairs** from 3 body plans × 16 identities × 8 trajectories × 17 states. Solve a denser constrained teacher for human, elf and tusked orc anchors. Store posed section points, folds, tendon paths, overhangs, free gaps and contact labels. The student sees only rest proportions and drives. Split identities **and whole trajectories** before fitting. Keep the combined asymmetric smile, squint, clench and counterturn on identities 15–16 sealed for the final test.

Compare direct interpolation, a rank-12 interaction basis and a **32 → 64 → 64 → 384** network. With biases the network takes 31,232 f32 values or **124,928 B**. Evaluate once per actor. The 96 guide slots each receive two local offsets, roll and width change. Subtract the neutral response, retain analytic topology and enforce contacts after decoding. Count neutral values, basis data, normalization, scales, remaps, padding and any predictor-specific lookups under **256,000 B**. The normal head assets are common to the three arms and must be listed separately.

Predict **≤0.25 mm** p95 3D error on loaded stations and **≥25% reduction** against interpolation per species. Require the lifted lip to reveal the same air, the tendon to stay attached and the eyelid to seal. Time input packing through projection and bounds update **<0.5 ms** in WGSL inside **≤10 ms** portraits. A basis that wins on fewer bytes goes first. If neither wins, ship the analytic response and close the student experiment. No learned component sits on E06’s critical path.

### 3 · E06 and V03 — put the new support under real hair

Reuse the E03 construction, with fresh supports. Freeze Elba **01 + (02–04)** and Hemsworth **01–03** for fitting. Retain Elba **05–06** and Hemsworth **04–05** only as previously exposed regression views. Keep masks, camera and nuisance fits fixed across comparisons. Group correlated exposures, respect occlusions and exclude beard edges from bone fitting. Absorb H05 M06’s useful identity work here. Fit up to twelve supported local offsets per actor after removing cage and pose motion.

- **Idris Elba.** A warm lamp should catch silver tips above a dark beard while the cheek crowds the lower lid and the smile reveals upper teeth. Use B05 cells and explicit fringe only. Rebind scalp and jaw roots, directors and shadows to the new skin.
- **Chris Hemsworth.** A cool doorway should separate the brow from a soft orbital pad. Wind lifts the B04 forelock. The beard follows the jaw into a half-smile without exposing teeth through a closed lip. Use the microphone angle to look for the old shelf.
- **Both.** Feed the posed skin’s camera and light depths to the groom in consistent units. Discard inherited V01 rig and receiver dependencies. Budget **7.60 + 3.40 + 0.80 = 11.80 ms** for head, groom and dressed integration as design targets. Grade each independently at **≤12 ms**. Require 4/5 independent four-way matches per person in the original and restyled shots, plus a separate ≥8/10 beauty mean. Unsupported curves or missing votes stay open.
- **V03.** Keep V02’s braid, exposed ear and cool background fixed for the first pair. Refine bridge, tip rotation and jaw taper against the supplied view. For **<6 ms**, derive a view-independent adaptive raster skin from the smooth cage with closed M03 and M04 returns. Give that surface to camera and lamp. Target 2.30 ms occupied skin and key, 2.85 hair and 0.60 finish. Check the 75° outline against the full implicit source. This fast path belongs to V03 alone and cannot certify D05’s analytic time.

### 4 · M07 and W03 — transfer the section, then walk beneath it

H05’s transferable unit is a guide in millimetres with a material frame, cross-section, backing, contact partner and swept support. Use **the same ordered hit query** to decide where skin closes, bark lifts and light passes. Authoring creates different loads. One compiled WGSL module reads numeric ranges. No domain switch or baked camera result.

| At 76° yaw under a reversed rake | The observation that earns the section |
|---|---|
| Cheek | The loaded upper bank returns over air at six consecutive stations or more. The final third fades. |
| Rhino | A 3 mm rolled edge exposes a gap and a backing fold. No sky in the 32 interior tests. |
| Tree fork | Twelve ridges divide 7 + 5 without a bullseye. Fissures end above cambium. A curled lip casts onto it. |
| Fractured rock | The thin strong bed projects over a recessed weak one. Lighting from below clears the undercut. |
| Cloth seam | 4% excess length at 6 mm pitch gathers between fixed pins and the allowance shadows the panel. |
| Intake flange | The seated core blocks light. A real slot opens by 45° and travels clear to 90°. |

All six must pass **one shader hash**, one specimen per 1024² frame, worst p95 **≤10 ms**. A single failure limits the transfer claim to the passing domains. In **W03**, put #93’s cambium floor, #94’s routed grain and #95’s hinged curl on one foreground buttress. Leave the far pillars broad and quiet. From 25 cm above water, slide below the lip, tilt into the sun and watch a K01 calf cut the beam. Look back through the other side of the arch. Every visible solid, including the animal, is analytic. This is the simultaneous **1536×1024, ≤12 ms** test.

## One implementation boundary

Follow [R02’s import pattern](../epoch_2/R02_continuum_recipe/REPORT.md). Stage proposed modules under each producing lane’s local `stdlib/continuum/`. The owning lane publishes a frozen version. Consumers take identical bytes. All schedules and resource bindings live in `.loft`. Keep the existing shape, surface, light and groom interfaces wherever they fit. No tracked edits, no Rust changes, no subject names or domain dispatch in common WGSL, at most seven storage buffers per stage.

| Owner | Export | Consumer test |
|---|---|---|
| M07 | `section.wgsl` orders material, air, owner and outward normal for a bounded ray. | D05 and W03 read the same bytes. A blocker off the camera ray still casts. |
| M05 | `load.wgsl` writes local guide changes from current pose and rest length. | D05 applies each movement once. N01 emits the same slots. |
| D05 | `implicit.wgsl` and a neutral anchor map supply the padded carrier. | E06 and V03 can change the support without rewriting groom or lighting. |
| E06 | `attachment.wgsl` binds roots, garments and cuffs to moving frames. | R04 changes a costume and restores it with no stale root. |

**What is new here.** The compact kernel, polynomial subdivision and pose bases are established tools. D04 supplies interval logic, E03 supplies bone placement, H05 supplies moving sections and R02 supplies the import pattern. The proposal is to use the same guide records as editable tissue, synthetic training targets and live ray inputs. An analytic pose and a learned correction can then compete on exactly the same head. The same decoder also has to survive six materials.

**Start concurrently.** Freeze the guide layout, mm-to-world conversion, depth convention and contact owners on one cheek first. M05 can exercise its strips on the frozen fixture while D05 fits the base, E06 fits the photos, W03 blocks the walk and N01 builds its pairs. Join on the actual exports before grading. A missing dependency stays open. Skip a failed optional optimization. Do not resurrect the pruned host.

## Ranked order · 6 + 6 + 8

All numbers here are **proposed moving full-frame p95 limits in ms**. Portraits and single specimens use 1024². Worlds use 1536×1024. Rank is priority. The [JSON](epoch_4_stack_order.json) specifies the competing arm, inputs, dependencies, deliverables and kill conditions per shot.

### 4A · Build and prove the shared shape

| Rank | Lane | Proposed scene | M4 ms | Deciding observation |
|---:|---|---|---:|---|
| 1 | **D05** | `d05_smooth_volume_head.loft` | <8 | A continuous temple highlight must coexist with the seven open paths and the moving lid. |
| 2 | **M07** | `m07_section_transfer.loft` | ≤10 | All six must survive a reversed light on one shader hash. |
| 3 | **M05** | `m05_sliding_folds.loft` | ≤10 | The loaded neck side must swap. Clench must move the jaw without a smile. |
| 4 | **E06** | `e06_dressed_likeness.loft` | ≤12 | Both actors must be recognizable after restyling. No averaging away a miss. |
| 5 | **W03** | `w03_root_cathedral.loft` | ≤12 | The calf, root underside and far vault must share a real sun path. |
| 6 | **N01** | `n01_distilled_motion.loft` | ≤10 | Beat interpolation on unseen combined motion under 250 KiB and 0.5 ms. |

### 4B · Push the winners through six different shots

| Rank | Lane | Proposed scene | M4 ms | Deciding observation |
|---:|---|---|---:|---|
| 7 | **V03** | `v03_silvan_profile.loft` | <6 | Reduce nose and lower-face curve errors ≥15% each while retaining the ear window. |
| 8 | **R04** | `r04_world_brief.loft` | ≤12 | A complete <4 KiB brief changes species, individual, wardrobe and set. Restore identical pixels. |
| 9 | **A05** | `a05_shield_return.loft` | ≤12 | An equal-luminance gray swap removes the red jaw lift. Closing the path kills it immediately. |
| 10 | **S01** | `s01_after_rain.loft` | ≤12 | The hoof breaks the reflection. Wet iron, sheltered hide and eroding chalk separate under one sky. |
| 11 | **F04** | `f04_continuous_zoom.loft` | ≤12 | Follow one W03 fibre from a 20 m field into its 0.1 mm split. Reject a cut or >1 px drift. |
| 12 | **C05** | `c05_three_ages.loft` | ≤12 | Order 25, 50 and 78 with matched hair. Keep the same person recognizable through the smile. |

### Epochs 5–6 · Reserve only, re-rank after review

| Rank | Lane | Proposed scene | M4 ms | Deciding observation |
|---:|---|---|---:|---|
| 13 | **M08** | `m08_speech_contact.loft` | ≤10 | Say “move”. The lips must seal, round and touch the upper teeth in order. |
| 14 | **K02** | `k02_membrane_flight.loft` | ≤12 | Unfurl a translucent wing. Its rib shadows must track across the calf. |
| 15 | **W05** | `w05_lamp_exchange.loft` | ≤12 | Trade one lantern between two people. Keep one grip, one emitter and moving finger shadows. |
| 16 | **B07** | `b07_hood_release.loft` | ≤10 | A hem catches a loop. Pay for B06 re-entry only where seeing two crossings matters. |
| 17 | **D07** | `d07_split_geode.loft` | ≤10 | Split a geode in lamplight. Its broken vein must align again when the slit closes. |
| 18 | **R05** | `r05_family_recast.loft` | ≤12 | Four adult siblings trade costumes. Each must remain identifiable by face and speech. |
| 19 | **A06** | `a06_colored_aperture.loft` | ≤12 | Overlapping panes tint the scout and stone at different depths. A shutter kills both colors. |
| 20 | **W06** | `w06_floodgate.loft` | ≤12 | Lift the floodgate. Light arrives before water. On closure the beam stops while the step drains. |

### What makes 4B worth running

**Keep the camera honest.** F04 follows the same fork from the whole nave to a torn fibre. At 1,536 pixels across, a 0.1 mm transverse mark covers 0.00768 px at 20 m, one pixel at 153.6 mm and 6.4 px at 24 mm. Continue into a 0.1 mm field by magnifying that same edge. Transfer unresolved slope variance into the lobe once. Preserve the gap and its blocker. Turning the light may move the glint. It must leave the torn edge in place.

**Keep the light honest.** In A05, change only the shield pigment, then interrupt each leg of the path. In S01, track one wet ridge and one sheltered strip beneath the same moving plate. A global grade cannot explain both. In C05, keep the follicles fixed until the ages read from lid exposure, cheek support and the recovery of the smile.

**Keep the authoring honest.** R04 extends R02’s 1,150-byte High Elf precedent to a whole scene description. Charge the original UTF-8 brief and every private input against 4,096 bytes, strictly below the limit. Publish generated bytes, shared assets and peak memory separately. A recipe that merely points at a hidden custom scene fails.

## Promotion decision

1. **Look first.** Hold the lens, exposure and pose, change one factor, and inspect the moving beauty at 1× plus one adverse native crop. For geometry use dry Lambert clay, geometric normals and actual hard visibility under opposite rakes. Keep the simpler representation on a visual tie. Stop on a failed shot.
2. **Measure only survivors.** Use Apple M4 Metal, f32, `det-only`, `det: true`, zero crashes, finite output and equal lossless replay hashes for identical complete state. Serialize through `tools/gpu_lock.sh --zero-contention`. Use `--live` for render and `--set` for profile. Advance the clock. For each arm take the median of three clean p95s, each rank 285 of 300 after 30 warmups. Use earliest GPU start to latest end. Record adapter, scene, overrides, hashes, frame count, p50, p95 and contention. Keep incomplete or contended results open.
3. **Report the weakest shot.** An actor, domain or camera that fails limits the claim to the survivors. The public tests are the two faces under changed styling and a walk from beneath the living bark into the sun. If those work, the campaign has earned both a human result and a transferable graphics library.

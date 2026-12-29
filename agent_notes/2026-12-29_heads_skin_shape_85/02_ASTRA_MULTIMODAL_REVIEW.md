# Human Heads — Chief Graphics Architect & Art Director Review

**Checkpoint:** `main @ e2d965e3` · **Baseline:** `b255e589` · **Renderer:** RTX 4080 SUPER, Vulkan, 1024²

## Executive verdict

**Overall visual quality — 5.9/10.**

This is a substantial engineering achievement and a genuinely encouraging improvement over the previous checkpoint. It is still immediately recognizable as a procedural CG character renderer.

The internal review is scoring individual technical accomplishments much more generously than their visible contribution warrants. The difference between these heads and Nobody is considerably larger than the checkpoint scores suggest.

Three fundamental problems dominate the result.

1. **Hair has individual fibers without convincing collective structure.**
2. **Faces have anatomical features without sufficiently convincing underlying anatomy and individual identity.**
3. **Skin has considerable mathematical sophistication without equivalent visible material richness.**

The next cycle needs to address all three at their source. Another round of noise, roughness, strand-count and color adjustments will produce diminishing returns.

I inspected all three supplied plates, all seven requested files, the supporting render schedules and geometry generation code, the archived Nobody CGI references, additional native-resolution C4 profiles, oral and rim-light renders, and the saved RTX timing receipts. No files were modified.

---

# 1. Honest scorecard

I am scoring the **final pixels**, with 9 representing the requested reference standard and 10 representing photographic indistinguishability.

| Dimension | Internal review | My score | Assessment |
|---|---:|---:|---|
| Eyeball optics | — | **7.7** | Strongest individual achievement |
| Eyes including lids, lashes and integration | 8.8 | **6.8** | Too bright, exposed and mechanically outlined |
| Shape / clay | 8.2 | **6.1** | Competent base mesh, insufficient anatomical specificity |
| Skin at portrait distance | 7.8 | **6.2** | Improved coloration, weak material response |
| Skin at native macro | 7.8 | **5.6** | Fine stippling with insufficient epidermal structure |
| Lips and mouth | — | **4.9** | Considerable improvement, still visibly manufactured |
| Hair and groom | 5.5 | **4.6** | Fundamental structural problems |
| Lighting and look-development | — | **5.8** | Readable studio illumination, limited sculptural authority |
| Character identity and likeness | — | **5.3** | Distinguishable archetypes with a persistent shared face |
| **Overall portrait** | — | **5.9** | Promising real-time technical demo |

### Hair by character

| Character | Scalp | Beard | Overall |
|---|---:|---:|---:|
| s0 Fair-58M | 5.4 | 4.6 | **5.0** |
| s1 Dark-46M | 5.2 | 4.6 | **4.9** |
| s2 Silvan-28F | 3.6 | — | **3.6** |
| s3 Scarred Orc | 4.6 | 4.2 | **4.4** |
| s4 Elder-74F | 4.9 | — | **4.9** |

The **8.8 eye score is the most inflated**. It implies that the visible difference from Nobody is almost negligible. Look at the [archived Nobody eye](out/expedition_8h_heads/refs/07_external_cgi_benchmarks/cgi_nobody_eye.jpg) beside the [current s0 eye](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s0_eye.png).

Nobody has substantial eyelid thickness, irregular lash groupings, a complicated wet boundary, compressed soft tissue, pores with dimensional shading, and an iris embedded beneath an upper-lid shadow. Our eye remains exceptionally conspicuous as an object inserted into a face.

The shape score is similarly optimistic. Compare the [Nobody age progression](out/expedition_8h_heads/refs/07_external_cgi_benchmarks/cgi_nobody_ages.jpg) with our Elder. The discrepancy is visible even at thumbnail size.

### What actually improved

The before/after plate demonstrates genuine wins.

- The rectangular lip and chin artifacts are gone.
- Dark Male's excessive forehead glare has been substantially reduced.
- The Orc has a coherent fantasy color identity.
- Hair restoration fundamentally improves character recognition.
- Cheek transitions and the Elder's chin are smoother.
- The spectral and procedural skin foundation supports visibly different complexions.

I would keep this checkpoint. I would retire the claim that it is approximately 8.5–8.8 overall.

---

# 2. Hair — the central architectural failure

## 2.1 The missing scale

Human hair is visually organized at several scales simultaneously.

| Scale | Approximate size | Visual responsibility |
|---|---:|---|
| Whole hairstyle | 50–250 mm | Silhouette, hairstyle, character |
| Major locks | 15–35 mm | Masses, cavities, directional rhythm |
| Secondary clumps | 4–12 mm | Separation, overlapping ribbons of light |
| Small tufts | 1–3 mm | Local texture and irregularity |
| Individual fibers | 0.04–0.12 mm | Fine highlights and silhouette breakup |

The current renderer invests enormously in the last two rows. The first three are primarily consequences of the procedural growth equations.

That explains why the hair can look technically impressive under magnification while remaining unconvincing at portrait distance.

### The math confirms it

In [dual_groom_v2.wgsl](stdlib/groom/dual_groom_v2.wgsl#L102), the main clump diameters are:

| Subject | Clump diameter |
|---|---:|
| s0 | 2.60 mm |
| s1 | 1.75 mm |
| s2 | 2.35 mm |
| s3 | 3.00 mm |
| s4 | 2.40 mm |

`dg_tutam_encode`, lines 162–195, samples a locally jittered neighborhood and encodes a small lateral offset, edge factor and four-bit tuft seed.

`dg_bake_strands`, lines 861–887, then couples phase, lift and gather using that information.

This is useful micro-clumping. It cannot specify the trajectory, cross-sectional shape, convergence, splitting and occlusion of a 25 mm lock.

There are exceptions. Silvan has a procedural braid spine, and the Orc beard already introduces a larger periodic lock signal. Neither provides a general representation of three-dimensional hair masses.

**Increasing `clump.x` to 20 mm will fail.** The current lateral displacement is normalized around ±1.6 mm, and the underlying attractor remains a local tuft construction. The missing capability is a shared, evolving three-dimensional guide volume.

---

## 2.2 Archetype-by-archetype diagnosis

### s0 — Fair-58M

[Native profile](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s0_profile.png) · [Low rim](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s0_low_rim.png)

The best description is **combed synthetic hair attached to a mannequin**.

The scalp has recognizable direction and reasonably attractive salt-and-pepper coloring. The native hairline crop exposes the problems:

- Almost every early strand departs at a similar angle.
- The part opens into an unnaturally organized fan.
- The crown has very little variation in elevation.
- The eyebrows resemble parallel brush strokes.
- The beard consists of long, bright, predominantly vertical filaments.
- The moustache divides into two unusually symmetrical wedges.

The profile is particularly revealing. The beard crosses from the cheek to the jaw with relatively little change in its collective shape or direction.

**Source diagnosis**

`DG_SWEEP`, lines 699–701, follows a 93 mm circular arc with a maximum additional sinusoidal lift of approximately 3.8 mm. The scalp collision treatment, lines 926–936, generally enforces 2.6–4.4 mm of clearance.

`DG_BEARD`, lines 651–661, progressively rotates toward almost straight downward growth. The directional variation between sideburns, masseter, jaw corner, chin and submental beard is inadequate.

**Required change:** sculpt a swept-back hairstyle with overlapping wedge-shaped locks. Give facial hair a separate anatomical flow field with changing direction across the jaw. Make the cheek transition sparse, short and irregular before transitioning into the full beard.

### s1 — Dark-46M

[Native profile](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s1_profile.png) · [Native eye and hairline](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s1_eye.png)

This is the most interesting case because it already has volumetric shading.

The frontal appearance is reasonably convincing at small size. The profile and macro reveal a fuzzy, nearly uniform sponge. The beard has the appearance of black Velcro attached to the cheeks.

The temple silhouette contains **visible angular, crossing wire shapes**. The small curls at the forehead appear like repeated miniature hooks.

**Source diagnosis**

`dg_coil_curve`, lines 706–721, constructs independently rooted helices. The crown uses:

- 10.5–16.5 mm growth length.
- Approximately 1.85 turns.
- Maximum curl radius of 1.55 mm.
- Twelve segments.

That is approximately **6.5 linear segments per revolution**, or 55.5° between samples. At maximum radius, the circular chord approximation alone produces approximately 0.18 mm of radial error. At the eye macro's nominal 0.116 mm pixel pitch, that exceeds one pixel.

The polygonal appearance is predictable.

There is another issue. Crown radii of 220–275 μm correspond to **0.44–0.55 mm diameters** before taper. These are already aggregate fibers. They are being modeled with the curvature of individual hairs and then accumulated as ribbons.

The resulting regularity survives even with randomized phase.

The beard boundary has a defined 9 mm fade, but the extra cheek-edge breakup in `dg_zones` and strand shortening in `dg_bake_strands` are explicitly restricted to s0. The dense black undercoat and curl coverage compress the visible transition even further.

**Required change:** build clustered curl groups with shared axes, variable curl radii, correlated twist and a separately modeled interior mass. Generate sparse individual loops primarily at exposed edges and around the hairline. Introduce independent beard density, length and curl-amplitude transitions.

### s2 — Silvan-28F

[Native profile](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s2_profile.png) · [Low rim](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s2_low_rim.png)

**The weakest groom by a considerable margin.**

The orange rear curtain is a major rendering defect. The frontal locks resemble brown cords. The low-rim view exposes a luminous ochre sheet behind the face and two blunt-ended strips resting on the shoulders.

The profile reveals an almost continuous smooth helmet from forehead to occiput.

There are four interacting causes.

1. `DG_FLOW`, lines 588–625, routes most of the hair toward a related family of crown and drape trajectories.
2. The 170–360 mm fibers have only nine linear segments. That represents approximately 19–40 mm of nominal fiber length per segment.
3. The free-hanging hair lacks an explicit collective density and self-shadow field.
4. The shading combines a brightening root-to-tip tint, falling absorption, artificially decreasing density and an unoccluded rim contribution.

The braid construction also funnels thousands of fibers toward a small number of common procedural spines. The result is a particularly dense, regular rope.

The existing skull and neck repulsion does not model the complete shoulder surface. The open bust makes this more obvious.

**Required change:** replace the free-fall construction with overlapping, flattened, twisting locks. Establish negative spaces between locks, vary their termination height, introduce real shoulder collision, and derive the illumination from the actual depth of the hair mass.

This should be the first long-hair proving ground.

### s3 — Scarred Orc

[Native profile](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s3_profile.png) · [Native beard and mouth](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s3_oral.png)

The Orc has the strongest underlying art direction. The dark swept hair, heavyweight brow, scar, green pigment and grey beard establish a clear identity.

The execution undermines it.

- The scalp consists of widely readable parallel silver wires.
- The tail resembles a narrow hanging rope.
- The beard has the stiffness of coarse grass.
- The bright white ends dominate the lower face.

The oral macro shows bent, angular filaments emerging through the skin with extraordinary clarity.

The beard already has an attempted macro signal at lines 878–888. Its main `0.34 * arc` term yields an approximate 18.5 mm period. This is important evidence that **large-scale scalar modulation alone is insufficient**.

The fibers still grow along individually evaluated axes. Their synchronized length and phase produce periodic tufts without convincing interior volume.

The weathering treatment at lines 1350–1358 also makes the tips substantially lighter and less absorptive, exaggerating their visibility.

**Required change:** create a small number of visibly distinct, heavy beard forks that split, twist and overlap. Preserve dark interior roots and distribute grey through the lock, with localized weathering along exposed regions.

### s4 — Elder-74F

[Native profile](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s4_profile.png)

The frontal result is restrained enough to hide much of the problem.

The profile exposes a faceted grey dome, a weakly connected fuzzy bun and an excessively uniform transition across the scalp.

The roots need believable thinning, direction changes, recession and scalp visibility. The bun needs a visible gathering mechanism, overlapping swept sections, and a few loose loops.

The current `DG_PIN` and `DG_BUN` construction routes very many strands through similar trajectories toward a common chignon. Nine and eight segments, respectively, are insufficient to establish convincing curvature everywhere.

**Required change:** model the gathering and compression of the hairstyle explicitly. Preserve a low-volume silhouette at the temples while adding irregular swept sections across the crown.

Giving the Elder a uniform 20 mm root lift would be another mistake. Her hairstyle requires a different distribution of volume from s0.

---

# 3. Hair shading and compositing — what is actually broken

## 3.1 Path A does not receive volumetric self-shadowing

The internal diagnosis is correct about the main defect, with an important qualification.

At [line 982](stdlib/groom/dual_groom_v2.wgsl#L982):

```wgsl
if !r.coils || detail { return; }
```

All subjects receive root deposition. Only the coiled recipe deposits three-dimensional density.

Furthermore, `dg_project_strands` has no `DG_HairVol` binding in the [Loft schedule](stdlib/groom/dual_groom_v2.loft#L129).

Removing that early return alone would achieve essentially nothing visually.

Path A currently receives:

- Root attenuation and scalp coupling.
- Key visibility against the head geometry.
- An approximate local density model.
- A fiber scattering approximation.

It lacks directional attenuation through neighboring hair.

Its effective density is approximately

\[
\rho(t)=\frac{\rho_0(1-t)}{\max(J,0.25)}
\]

where \(J\) is the local skin stretch.

This implies that every strand approaches zero optical density at its tip, including tips deeply embedded behind hundreds of other fibers.

That is a fundamental transport error.

### A second defect in the proposed fix

The current volume spans approximately:

\[
[-96,96]\times[158,444]\times[-106,166]\ \mathrm{mm}
\]

with a resolution of `96 × 88 × 64`.

That gives approximately `2 × 3.25 × 4.25 mm` voxels.

Silvan's long hair extends outside this domain. Additionally, `dg_deposit` places each segment's entire contribution at its midpoint. That is tolerable for short coil segments. A 30 mm long-hair segment can span numerous voxels.

Enabling deposition without changing the depositing representation would produce disconnected concentrations of density.

**Use guide volumes as the density source.**

## 3.2 The Marschner-style shading is being undermined

`dg_tinted_fiber`, lines 1170–1216, already contains considerable sophistication:

- Melanin-dependent absorption.
- Fresnel reflection.
- R, TT and TRT scattering approximations.
- Azimuthal lookup tables.
- Longitudinal roughness.
- Curvature-dependent broadening.

Keep these capabilities.

The problem is that their output is surrounded by competing lighting approximations.

```wgsl
var light = tint*(c.sky_bounce.rgb+fill+wrap*key);
```

That baseline is added before the scattering contributions. The rim is also evaluated without the same head visibility treatment as the key. The finished response is subsequently multiplied by `dg_tutam_shade`.

Consequently, the groom receives multiple partially independent sources of color and contrast.

Silvan is the clearest casualty. Her long tips receive increasing tint, reduced absorption, falling local optical depth and a strong rear source.

I would replace this with one energy-accounted scattering calculation:

\[
L_o =
\sum_l T_l\,E_l\,f_{\mathrm{fiber}}
+L_{\mathrm{multiple}}
+L_{\mathrm{indirect}}
\]

where

\[
T_l(x)=
\exp\left[-\int_0^{d_l}\sigma_t(x+sl)\,ds\right].
\]

The multiple-scattering term should depend on the absorbed and redirected energy of the surrounding clump. It should not create a second independent diffuse illumination layer.

## 3.3 Alpha and depth are different problems on the two paths

The distinction matters.

| | Path A | Path B |
|---|---|---|
| Subjects | s0, s2, s3, s4 | s1 |
| Representation | Projected segments, tiled compute | Rasterized coil ribbons |
| Transparency | Eight sorted front hits, tail moments, selective eight-bin replay | Weighted blended accumulation |
| Volume visibility | Missing | Present |
| Principal failure | Dense overlapping fibers and incorrect transport | Uniform coil appearance and flattened depth |

Path A already has an unusually elaborate transparency solution. Blaming Silvan's orange hair on WBOIT would be incorrect.

Path B uses:

\[
\tau=-\log(1-\alpha),\qquad
w=\tau e^{-0.032z_{\rm mm}}
\]

with depth exponent clamping.

Across 10 mm, the weighting ratio is only about 1.38. Many overlapping curls of similar depth therefore blend toward a common average color. That helps explain the flat, fuzzy appearance.

The ribbon's 2.03-pixel minimum support is coverage-compensated. It is not automatically a bug. However, multiple fine neighboring curls become a broad soft layer when their integration lacks strong coherent depth separation.

There is a separate scale problem. The fixed depth tolerance of `0.00012` corresponds to approximately **1.26 mm at the portrait pivot but 0.099 mm at the eye macro**, given the current perspective projection. Root contact and visibility should use a physical tolerance converted into projected depth.

### A hidden portrait-level problem

At lines 1289–1296, Path A reduces cranial strand counts using a distance-based bundle multiplier.

The nominal 1024² portrait pitch is:

\[
\frac{1500\cdot24}{85\cdot1024}
=0.414\ \mathrm{mm/pixel}.
\]

At this pitch, the selected bundle weights are effectively `(3, 0, 0)`.

**Two-thirds of eligible cranial strands disappear, and survivors receive three times their original radius.**

This preserves approximate summed width. It does not preserve the projected shape, overlap, depth distribution or tangent statistics of the original fibers.

This is likely contributing to the conspicuous scalp wires in s0 and s3.

---

# 4. The architectural decision

## Can procedural thin curves reach 9/10?

**In principle, yes. With the current architecture and frame budget, I would stop pursuing that route.**

There is nothing inherently wrong with individual curves. A sufficiently dense, accurately directed and correctly transported curve representation can produce excellent hair.

The failure here is asking independent procedural curves to discover the hairstyle, produce the interior scattering medium, define its silhouette and supply its fine detail simultaneously.

## Recommendation — hierarchical guide volumes with explicit exterior fibers

Build three coupled representations.

| Layer | Representation | Responsibility |
|---|---|---|
| Primary mass | Swept elliptical guide volumes | Silhouette, density, cavities, major directional flow |
| Secondary structure | Child locks and grouped coils | Local separation, twisting, highlight bands |
| Exterior | Thin explicit fibers | Flyaways, hairline, exposed strands, brows, lashes |

For each major guide, store a centerline \(C(s)\), transported frame \(U(s),V(s)\), two radii and a twist function.

\[
P(s,u,v)=C(s)+a(s)uU(s)+b(s)vV(s)
\]

Use rotation-minimizing frame transport to prevent uncontrolled twisting. Let the cross-section change along the guide. Permit splits, convergence and loose tips.

Generate child fibers from stable cross-sectional coordinates. Their flow, shading and density now share a common origin.

For s1, use clustered helices around child guide axes. For s2, use strongly elliptical sections with controlled twisting and overlapping edges. For beards, use anatomy-constrained guide roots and progressively gravity-dominated free ends.

The guide volumes should provide soft extinction and directional scattering. They should never become visible solid sausage-shaped geometry.

### What about cards and physics?

- **Hair cards:** useful as an optional distant representation. I would avoid making textured cards the central hero representation given Loft's procedural and macro requirements.
- **Guide physics:** valuable when motion becomes a deliverable. It will not repair a poorly designed static silhouette.
- **More individual strands:** useful only after the collective structure is established.

The existing [Inés technical study](agent_notes/2026-12-28_nobody_deep_study/06_ines_complete_technique_study.md) describes a hybrid of splats, volume and explicit coils. Its transferable lesson is the separation of the interior mass from exposed fiber detail. We do not need its actor-specific assets.

---

# 5. What remains wrong beyond hair

## 5.1 Skin — why the pores still don't read

The current macro images contain fine detail. Some areas on the s0 nose and s1 forehead exhibit a delicate, almost cellular texture. The issue is the relative distribution of that detail.

The dominant impression remains colored mottling over a smooth surface.

The [micro-breakup shader](stdlib/skin/micro_breakup.wgsl#L114) models a 0.40 mm cellular pitch and 0.18 mm pore diameter.

Using its actual `sm_band_keep` function and the nominal front-facing camera footprint gives:

| View | mm/pixel | Cell amplitude retained | Pore amplitude retained |
|---|---:|---:|---:|
| Portrait | 0.414 | 0% | 0% |
| Hairline | 0.152 | 32% | 4% |
| Eye | 0.116 | 59% | 27% |
| Malar macro | 0.106 | 66% | 37% |

These are calculated filter coefficients before subsequent slope amplification. Oblique surfaces can retain even less.

The first five native face crops are center crops of the portrait render. They do **not** have the sampling density required to resolve individual 0.18 mm pores.

Meanwhile, the 1.95 mm variation band retains approximately 96% of its amplitude at portrait distance.

That is precisely what the pictures look like.

### The deeper problem

The current material uses multiple partially independent constructions:

- UV-space baked relief.
- Analytic BCC epidermal cells.
- Three additional breakup bands.
- Separate pigment blotches.
- Spatial gloss modulation.
- Stochastic glints.
- Cavity corrections.
- Highlight compression.

The causal correlation between them is insufficient.

At a convincing pore, you should see a depression, a raised irregular lip, a change in local oil response, a directional interruption of the reflected source and a small, appropriate color or occlusion difference.

These cues need to arise from the same physical feature.

**The next skin leap should be a coherent surface model, with the footprint determining which aspects remain resolved.**

## 5.2 The anti-wax treatment overshot

s1 is significantly better than the baseline. The unpleasant plastic glare has disappeared.

The new face also looks considerably too matte in several regions. On the native macro, the sclera and wet eye carry almost the entire visible specular hierarchy.

The anti-wax treatment combines increased roughness, grazing suppression, tinting and rational compression.

One technical correction to the checkpoint notes: `1.02` is a multiplier cap. The actual dry film Fresnel base is calculated at [micro_breakup.wgsl:455](stdlib/skin/micro_breakup.wgsl#L455) from approximately `0.028 × multiplier × oil adjustment`.

The optical foundation is reasonable. The subsequent artistic suppression deserves another examination.

For the dark complexion, recover localized, neutral-colored reflection from oil-bearing plateaus on the nose, upper cheek and forehead. Preserve the dark valleys and avoid reinstating broad grazing glare.

## 5.3 Shape — the common underlying face is still visible

The most revealing comparison is s0, s2 and s4 with hair mentally removed.

Despite substantial differences in outer width and age, they share:

- Similar eye placement and aperture rhythm.
- Similar nasal projection and tip construction.
- Similar relationships between orbit, nose and mouth.
- Similar forehead curvature.
- Similar mouth closure.
- Similar cheek-to-jaw transitions.

The fixed eye centers in [common_abi.wgsl](scenes/head_hero_v2/common_abi.wgsl#L31), mirrored meso frames in [continuum_shape_macro.wgsl](stdlib/character/continuum_shape_macro.wgsl#L508), and shared orbital and nasal field constructions reinforce this.

The subject-specific GNM deformation is real. The resulting individuality still needs considerable work.

There is an important implementation distinction. The [rig pass](scenes/head_hero_v2/pass_rig.wgsl#L52) applies the wide mesoscale residual only to eligible vertices. The neutral skull and jaw come from the generated geometry tables. Much of the additional orbital, nasal and folded relief enters through fragment normals.

A fragment normal cannot change the silhouette, create a true overhang or deepen a nostril cavity.

### s0

The deep glabellar channels and broad cheek structure create age cues, but the skull remains unusually smooth. The nose has a generalized bulbous tip. The lower eyelid lacks a convincing compressed fat pad and the upper lid has insufficient weight.

He looks like a younger base face with aging treatments applied.

### s2

The Silvan is the most uncanny human-adjacent face.

The lower face is elongated, the eyes appear too exposed, and the cheeks are broad uninterrupted soft surfaces. The transition from the nasal sidewall to cheek is especially empty. The mouth has insufficient corner anatomy.

Her pointed ears disappear behind the frontal groom, removing one of the most important character-defining features.

### s4

The Elder has forehead wrinkles, nasolabial lines and neck tendons. Her tissue distribution remains too youthful.

A convincing elderly face needs relationships between deflation, displaced fat compartments, upper-lid hooding, lower-lid laxity, hollow temples, perioral contraction, jaw softening and dependent neck tissue.

The existing folds look too much like marks drawn into an otherwise smooth continuous form.

### s3

The Orc has the best silhouette differentiation, although the low brow ridge is unusually continuous and the cheek scar reads like a straight beveled incision.

The scar needs variation in width, healed tissue tension, interruption, pigment and local fiber growth. A scar should have a history.

---

## 5.4 The nose and mouth are larger problems than the grid suggests

Look at these additional native renders:

- [Silvan mouth](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s2_oral.png)
- [Elder mouth](out/expedition_8h_heads/spurts/c4_pixel_polish_88/s4_oral.png)

**The Elder's nostrils look like flesh-colored plugs.** Silvan has a comparable issue.

The nasal openings lack convincing internal depth and light exclusion. This is visible in clay as well.

The lips have improved considerably since the baseline, but still exhibit:

- An unusually clean, thin closure line.
- Weak commissure pockets.
- Nearly parallel vertical striations.
- Insufficient curvature around the upper lip.
- Limited variation between wet inner and dry outer tissue.
- An overly regular color boundary on the Elder.

The two strongly anisotropic procedural lip bands at [pass_head.wgsl:786–804](scenes/head_hero_v2/pass_head.wgsl#L786) explain the repeated vertical texture.

The next improvement needs actual vermilion roll geometry, compressed corner pockets, a more complicated contact line and branching lip furrows aligned with tissue strain.

## 5.5 Eyes — preserve the optics, rebuild the surrounding tissue

The corneal highlights and iris rendering are valuable.

The following issues remain obvious:

- Almost identical paired catchlight composition across characters.
- Excessive scleral brightness relative to the socket.
- Very clean circular iris boundaries.
- Repeated radial iris markings.
- Mechanically thin, dark eyelid outlines.
- Insufficient upper-lid overlap.
- Weak lash grouping.
- A persistent wide-awake stare.

There is also a specific cross-system inconsistency.

The wet eye shader computes a synthetic lash curtain using 37 upper and 23 lower groups, while the visible groom distributes separate lash geometry using its own approximate anatomical coordinates and recipe-dependent counts.

These representations are not guaranteed to agree. The visible repetitive shadows on the outer sclera deserve a direct isolation test.

Preserve eye refraction, corneal geometry, fitted aperture curves and caustics. Derive visible lashes, their shadowing and the adjacent waterline from common guides.

## 5.6 Lighting, neck, background and finish

The studio rig has enormous soft sources.

For s0, the key is 1450 × 2200 mm at 1280 mm distance. Its nominal full angular extent is approximately **59° × 81°**. The fill is even broader.

This provides stable face visibility, but broadly illuminated surfaces have relatively little opportunity to reveal fine curvature through reflection.

There are also separate treatments for eye fill, face fill and groom illumination. The distinction is visible. The eye reads like a glossy illuminated object while the skin reads like diffuse clay.

The backdrop is serviceable for technical evaluation. The floating, open-ended bust is not serviceable for a hero portrait. The profile exposes the hollow underside, and Silvan's hair visibly continues behind and below this thin cut surface.

The neck tendons need more believable integration into the clavicle, shoulder and sternum. Even a simple procedural dark collar would improve the presentation substantially.

The finish pass adds bloom, tone mapping, unsharp masking and grain. Keep those available, but evaluate material work with grain and sharpening disabled. Neither can create missing anatomical information.

---

# 6. Performance reality — the current checkpoint already exceeds 10 ms

This is an important correction to the internal review.

I checked the [actual C4 RTX receipt](out/expedition_8h_heads/spurts/c4_pixel_polish_88/spurt_receipt.json). All 20 profiled beauty views contain 60 GPU frames and report `contended: false`.

### RTX 4080 SUPER · Vulkan · 1024² · GPU p95

| Subject | Front | Three-quarter | Profile | Low rim |
|---|---:|---:|---:|---:|
| s0 | 8.00 | 7.47 | 7.73 | 8.21 |
| s1 | 7.07 | 6.91 | 6.64 | 7.24 |
| s2 | 8.56 | 7.93 | 7.48 | 8.94 |
| s3 | 8.44 | 8.15 | **11.24** | 8.48 |
| s4 | 6.34 | 6.40 | **13.12** | 6.82 |

All values are milliseconds.

The checkpoint's quoted 6.23–8.82 ms p50 range is accurate for its stated frontal, three-quarter and rim subset. It omits the expensive profile cases.

The saved per-command timing arrays, aligned against the active warm-frame schedule, identify the dominant cause.

| Median combined tiled raster and replay | Front | Profile |
|---|---:|---:|
| s3 | 1.65 ms | **5.26 ms** |
| s4 | 0.35 ms | **7.43 ms** |

The Elder's hair rasterization becomes roughly **21 times more expensive** in profile.

The geometry explains why. Tens of thousands of swept hairs converge through a highly overlapping region near the back of the head. The profile exposes much more of that overlap to the tile renderer.

This is an architectural warning. Adding more fibers and additional per-fiber marching to the existing implementation would move us in the wrong direction.

The macro views were not profiled in this receipt. Their compliance with the 10 ms target remains unknown.

---

# 7. Top five highest-ROI next leaps

These are ranked by expected visual impact relative to implementation effort.

## 1. Replace independent hairstyle generation with hierarchical guide volumes

**Impact: 10/10 · Effort: High**

Implement parametric swept guide volumes in `stdlib/groom/`.

Starting design:

- 64–192 primary guides per character.
- 6–10 control points per guide.
- Variable elliptical sections and transported frames.
- Secondary clumps generated hierarchically.
- Stable parent-child correspondence.
- Explicit outer fibers selected by projected contribution.
- Separate scalp, beard and coil growth fields.
- Spline subdivision controlled by projected curvature error.

For a locally circular trajectory, choose segment length according to

\[
\ell \le \sqrt{\frac{8\epsilon_{\rm px}p_{\rm mm/px}}{\kappa}},
\]

where \(\kappa\) is curvature and the initial target is \(\epsilon=0.25\) pixel.

This directly addresses the angular silhouette and wire artifacts.

Concentrate fine geometry at the visible shell. Represent deeply overlapping interior fibers through the guide mass.

**Prediction:** the largest immediate improvement will occur on Silvan's rear curtain, the Elder's profile and the Orc's beard. The groom should remain recognizable when individual fibers are disabled.

## 2. Build shared directional hair extinction and use it everywhere

**Impact: 9.5/10 · Effort: Medium**

Generate a fitted density field from guide volumes, including their taper, orientation and effective fiber occupancy.

For a local elliptical section:

\[
q^2 = \frac{u^2}{a^2}+\frac{v^2}{b^2},
\qquad
\rho_i=\rho_{0i}\max(0,1-q^2)^2.
\]

Accumulate the mass of overlapping guides, with normalization for cross-sectional compression. Compute directional optical depth for key and rim illumination.

Use the same extinction representation for:

- Strand self-shadowing.
- Coil interiors.
- Scalp and beard contact.
- Hair shadows on the forehead, ears and neck.
- Coarse interior scattering.

Keep camera-ray opacity accounting separate from light-ray extinction. When an explicit fiber population replaces part of the interior representation, debit that population from the camera-ray volume contribution to avoid double coverage.

For the initial implementation, bake density when the groom changes and update directional visibility when the lighting changes. Publish through sampled textures or a packed atlas to avoid adding a seventh SSBO.

**Prediction:** Silvan's rear hair will become substantially darker and more dimensional without changing her pigment recipe. The beard-root transitions will acquire believable attachment.

## 3. Rebuild identity and aging around constrained anatomical landmarks

**Impact: 9.5/10 · Effort: Medium–high**

The shared GNM cage is worth preserving.

Add a compact set of authored landmark and tissue-volume constraints upstream of subdivision. Solve a regularized deformation:

\[
\min_{\Delta X}
\|W(A(X+\Delta X)-b)\|^2+
\lambda\|L\Delta X\|^2+
\mu E_{\rm volume}.
\]

Use the existing compressed identity-delta machinery to store the resulting displacement.

Prioritize:

- Orbital aperture, rim inclination and depth.
- Brow-to-globe relationships.
- Nasal bridge, alar wings, tip and internal vestibule.
- Lip roll and mouth-corner depth.
- Zygomatic projection and buccal hollow.
- Malar fat displacement, jowls and temple deflation.
- Chin projection and mandibular angle.
- Small, intentional bilateral asymmetries.

Where eye position changes, regenerate the fitted optical and lid data together. Retain the existing clearance and triangle-inversion protections.

**Prediction:** s0, s2 and s4 should be identifiable in untextured clay with eyebrows, hair, wrinkle normals and pigment disabled. Age should survive removal of the forehead wrinkle field.

## 4. Replace overlapping skin noise with a coherent multiscale epidermis

**Impact: 8.5/10 · Effort: Medium**

Preserve the existing spectral pigment, diffusion and filtered-moment foundation.

Introduce a single rest-space skin construction that generates connected relief, oil distribution, cavity visibility, pigment modulation and unresolved slope statistics.

| Feature | Starting physical scale |
|---|---:|
| Follicular pits | 0.10–0.30 mm |
| Cellular relief | 0.25–0.60 mm |
| Grouped follicular structure | 0.6–1.8 mm |
| Fine tension furrows | 1–5 mm |
| Vascular and pigment regions | 4–30 mm |

Use directional stretch based on facial anatomy and expression.

Carry unresolved slope covariance into roughness:

\[
C=E[ss^\top]-E[s]E[s]^\top
\]

\[
\alpha_{\rm eff}^2=\alpha_0^2+\frac12\operatorname{tr}(C).
\]

The existing moment pipeline already does important parts of this correctly. Extend it to preserve regional and directional structure, with one consistent variance budget.

The visually important improvement at portrait distance will come largely from correlated 0.6–2 mm structures and spatial variation of the reflected softbox.

**Prediction:** when the key moves, small highlight islands should travel through visible skin structure. The skin should retain its character with grain disabled.

## 5. Unify eye, facial and hair illumination under one calibrated portrait rig

**Impact: 8/10 · Effort: Low–medium**

Keep the LTC and integrated softbox implementation.

Introduce one shared rig description for the eye, skin and groom, allowing physically motivated differences in treatment.

For the first evaluation:

- Test a key with approximately 35–45° horizontal angular extent.
- Preserve the current favorable key elevation.
- Use a controlled negative-fill side.
- Introduce a narrow grazing reflection source.
- Preserve a small secondary catchlight without guaranteeing full visibility.
- Derive upper-lid shadowing from the shared visible lash groups.
- Publish diffuse, specular, hair-transmission and final beauty comparisons.
- Crop or dress the bust for the final hero presentation.

These are proposed experimental settings, not measured optimum values.

**Prediction:** improved cheek, eyelid and nasal sculptural depth, stronger epidermal readability and fewer luminous eyes floating inside flat sockets.

---

# 8. Architectural budget

The above proposal is compatible with Loft's architectural direction.

| Constraint | Proposed treatment |
|---|---|
| `crates/` | **0 LOC** |
| WGSL overrides | **0** |
| SSBOs per stage | **≤6**, using staged texture publication |
| Bespoke hero meshes | None |
| Identity | Existing shared GNM cage and compressed residuals |
| Hair | Compact parametric guides with deterministic expansion |
| Material | Procedural Continuum fields and filtered moments |
| RTX target | **<10 ms p95**, including profiles |

A preliminary storage budget, using the checkpoint's reported 82.4 KiB archive as the starting point:

| Additional data | Estimated per hero |
|---|---:|
| Existing identity and rig archive | 82.4 KiB |
| 192 guides × 8 control points × 24 bytes | 36 KiB |
| Child-guide descriptors | 24 KiB |
| Anatomical landmark controls | 8 KiB |
| Regional material and grooming parameters | 16 KiB |
| Additional quantized GNM residual, if required | 52.2 KiB |
| **Estimated total** | **218.6 KiB** |

Generated GPU working buffers and shared library data are excluded from this archive estimate. The existing expanded geometry tables already exceed 500 KiB per character, so the distinction between compressed hero payload and runtime memory is important.

### Proposed frame-time allocation

| Component | Target |
|---|---:|
| Geometry, shadows, GI and transport | 1.3 ms |
| Face, eyes and skin | 4.6 ms |
| Guide projection and hair lighting | 0.6 ms |
| Hair mass and exterior fiber rasterization | 2.2 ms |
| Composite and development | 0.4 ms |
| Reserve | 0.9 ms |
| **Total ceiling** | **10.0 ms** |

These are design budgets. They require measurement. The current Elder profile needs more than 3.1 ms of total frame-time reduction before it can accommodate any additional expense.

---

# 9. What to throw out versus keep

## Throw out or replace

| Current approach | Reason |
|---|---|
| Independent long hairs defining the entire hairstyle | Poor collective structure and excessive overlap |
| Fixed segment counts across radically different curvature and length | Predictable faceting |
| Three-for-one radius multiplication as primary cranial LOD | Loses tangent, coverage and depth structure |
| Artificial root-to-tip density as the principal self-shadow proxy | Incorrect for buried fibers |
| Unoccluded additive hair tint and rim contributions | Produces luminous interiors |
| Independent synthetic and visible lash distributions | Contact and shadow mismatch |
| Uniformly vertical procedural lip furrows | Manufactured surface appearance |
| Further additive BCC pigment octaves | Existing material already has ample stochastic variation |
| Unconditional protection of the current eye appearance | Prevents improvement of integration |
| Scores inferred from implementation sophistication | Misrepresents the remaining visual gap |

I would also benchmark a simpler transparency solution after introducing the explicit interior mass. The current eight-hit sort, moment correction and selective eight-bin replay are expensive. Retain them until an actual matched comparison demonstrates that a cheaper replacement preserves the exterior detail.

## Keep aggressively

- Shared GNM topology and compressed identity representation.
- Deterministic root sampling and barycentric binding.
- Anatomical growth masks.
- Existing fitted eye and aperture geometry.
- Corneal refraction and iris optical transport.
- Spectral pigment and Burley diffusion.
- LTC rectangular illumination.
- Raw slope moments and variance-aware filtering.
- Fiber absorption and scattering LUTs.
- The volume infrastructure already working for s1.
- The five-archetype evaluation suite.
- Repeatability, contention checks and native-resolution visual inspection.

The foundation is unusually capable. The main opportunity is to reorganize its components around the structures that determine the picture.

---

# 10. The next checkpoint I would approve

I would reject another milestone defined primarily by a self-assigned score.

Require these five visual demonstrations instead.

| Gate | Required evidence |
|---|---|
| **Hair mass** | All five hairstyles remain recognizable with individual exterior fibers disabled |
| **Hair transport** | Silvan's rear hair shows distinct overlapping dark cavities under front, side and rear lighting |
| **Anatomy** | s0, s2 and s4 remain distinct and age-appropriate in clay with wrinkle normals disabled |
| **Skin** | A moving reflection reveals stable regional surface structure without sharpening or grain |
| **Performance** | All five subjects across front, three-quarter, profile and rim views remain below 10 ms p95 on uncontended RTX 4080S runs |

Add a genuine 45° portrait to the evaluation. The current camera's nominal three-quarter preset is only 22°, which conceals considerable hairstyle and facial-profile weakness.

Keep the current 60/60 repeatability result as a mandatory regression gate.

---

## Final judgment

**The biggest mistake would be spending the next cycle trying to make these individual hairs look more like individual hairs.**

They already look sufficiently like fibers to expose the absence of a convincing hairstyle.

Likewise, the skin already has sufficient mathematical detail to expose the absence of convincing tissue organization. The eyes already have sufficient optical detail to expose the weaknesses of the surrounding anatomy.

The highest-value next investment is **collective structure, physical integration and character-specific anatomy**.

I would start with Silvan's hair mass, Dark Male's clustered curls and the Elder's facial anatomy as three deliberately difficult proving cases. If the architecture can solve those convincingly while recovering the existing profile performance deficit, Loft will have a credible route toward the 8–9 range. The current checkpoint has not reached it.
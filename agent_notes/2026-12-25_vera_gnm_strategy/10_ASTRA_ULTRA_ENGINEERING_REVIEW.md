# Loft — Unified Hero Rendering Architecture Review

**Verdict: impressive prototype, materially better than lane03, still well short of AAA character rendering.**

I would reject the current hero for a production close-up. I would also reopen the contact-rig milestone, which the handoff considers solved.

The biggest discovery is that **the unified renderer combines facial expressions, jaw transforms, and Orc geometry from incompatible bakes**. I reconstructed the relevant identities and expression projections from the retained model weights. The resulting discrepancies are measured in millimeters. Some are larger than the entire visible thickness of a lip.

The hair engine needs a fundamental representation change. The renderer currently spends most of its GPU budget drawing a very expensive approximation of individual hairs while missing the intermediate structures that make hair convincing.

My recommendation is a **hybrid renderer with sculpted, deformable lock interiors, physically thin explicit surface fibers, deterministic tile-based visibility, and deep opacity shadows**. Keep Chiang as the single-fiber scattering reference. Add multiple scattering once geometry and visibility are correct.

All of this fits the architectural red lines.

- **0 LOC in `crates/`**
- Deterministic WGSL and `.loft` schedules
- Maximum eight storage buffers per pass
- No fragment interlocks, ROVs, hardware ray queries, or floating-point atomics
- **9.48 ms engineering budget at 1024²**, subject to exclusive M4 verification

I reviewed all four supplied sheets, the thirteen requested files, associated manifests, upstream packers, retained vertex readbacks, and the relevant Loft pass-lowering and attachment behavior. I ran independent CPU geometry and numerical checks. The unified `tables/` directory is empty in this checkout, so I distinguish reconstructed results from archived measurements throughout.

---

# 1. Brutal visual review

## 1.1 Current quality assessment

These are subjective production-readiness scores against a high-end, realistic, real-time character target.

| Component | Score | Primary remaining failure |
|---|---:|---|
| Head silhouette and anatomy | 6/10 | Generic identity and weak expression anatomy |
| Skin material | 6/10 | Smooth synthetic volume with insufficient anatomical detail |
| Eyes | 5/10 | Staring expression, artificial optics and lid integration |
| Teeth and mouth | 4/10 | Disconnected dental and facial poses |
| Scalp hair | 4/10 | Solid lacquered helmet |
| Beard and moustache | 3/10 | Upholstery-like density and rigid strokes |
| Eyebrows | 3/10 | Painted graphic shapes made from thick lines |
| Eyelashes | 2/10 | Broken emergence geometry |
| Orc groom | 3/10 | Brush-like stubble, ropes, disconnected features |
| Lighting | 5/10 | Attractive presentation with inconsistent transport |
| Overall hero | **4.5/10** | Multiple individually convincing techniques fail to form a coherent subject |

The visual improvements over lane03 are real. The ghost skull is largely gone. Hair pigment is substantially better. The pupil reads black. The Orc temple artifact is removed. The human nose no longer has the distracting white frosting.

Unfortunately, the newest renders expose the next set of problems extremely clearly.

## 1.2 Scalp hair — someone carved a hairstyle out of polished wood

**Image #1, upper right. Image #2, both humans. Image #4, upper left.**

The human hairstyle has approximately two visual scales.

1. A very large continuous sculpted mass.
2. Thousands of individually visible lines.

The entire intermediate scale is weak.

Real groomed hair has primary swept sections, secondary locks, smaller bundles, loose fibers, local changes in packing density, and overlapping layers. Those structures create the irregular highlight breakup that tells the eye it is looking into a volume.

Here the entire crown produces one broad, coherent satin reflection. The front edge creates a remarkably regular sequence of straight, dark needles.

Specific tells:

- The forehead boundary resembles the edge of a brush.
- The hairline has repeated scallops and abrupt density transitions.
- The widow's peak reads as a procedural mask.
- The part has insufficient exposed scalp and opposing growth directions.
- The temples transition abruptly between skin and an almost opaque sheet.
- The silhouette is too uniformly inflated.
- Flyaways frequently appear disconnected from the dominant locks.
- Individual hair highlights largely agree over enormous regions.

The [human profile render](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/renders/human_fair_profile.webp) is especially revealing. The transition above and behind the ear remains awkward, with exposed scalp, hair approaching the ear interior, and a very abrupt undercut.

**The main failure is the groom's spatial organization.** More strands and more control points will faithfully reproduce the same bad hairstyle at greater expense.

## 1.3 Beard — the most damaging feature at portrait distance

The beard reads like a fitted brown felt covering.

The cheeks, jaw, chin, and underside should have visibly different growth patterns. At present, most of the beard appears to descend under the influence of one global vertical field.

It lacks:

- Distinct cheek-to-jaw changes in growth direction.
- Swirls around the jaw hinge.
- Interlocking locks under the chin.
- A gradual transition between stubble and full beard.
- Visible skin between partial groups of hairs.
- Irregular trim depth.
- Local compression and spreading during the smile.

The lower silhouette is particularly bad. The apparent density is almost constant until a relatively hard trim boundary.

The moustache is worse in close-up. It looks like a collection of thick pen strokes extending from the nose toward the lip. The ends terminate at similar distances, and there is little believable deformation around the philtrum or mouth corners.

A convincing beard requires an authored **growth-direction field, density field, length field, and clump hierarchy** that follow facial anatomy.

## 1.4 Eyebrows and eyelashes — visibly broken

The close-up sheet makes the severity obvious.

The eyebrows have the overall appearance of dark graphic polygons. The medial brow should emerge upward, rotate through the arch, intersect neighboring fibers, and end in a sparse lateral tail. The current brow has a recognizable outline but very little internal depth.

The lashes resemble short pieces of black wire suspended over the lid.

More seriously, **the lash geometry is actually penetrating the eyelids**.

The existing [groom manifest](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/groom_v2_manifest.json) already contains the evidence.

| Archived measurement | Human | Orc |
|---|---:|---:|
| Lashes per head | 440 | 440 |
| More than half of first segment buried | **96.818%** | **95.682%** |
| All sampled lash points buried | 54.409% | 51.136% |

The aggregate burial gate explicitly excludes group 5.

I independently reconstructed both rest heads and generated fresh sets of 440 lashes using the current generator and an isolated seed.

| Independent geometric test | Human | Orc |
|---|---:|---:|
| Initial direction points into attachment triangle | **436/440** | **438/440** |
| Median emergence angle | −42.28° | −39.68° |
| Centerline crosses skin again after emergence | **390/440** | **404/440** |
| Median arc distance to first crossing | 4.37 mm | 3.05 mm |

These are reconstructed samples, separate from the archived bake.

The diagnosis is decisive. The lashes start inside the lid and eventually emerge through the skin. That explains the floating, disconnected strokes in Image #4.

**Fix the anatomy before touching lash antialiasing.**

## 1.5 Skin — good shader research, insufficient human specificity

The skin has progressed substantially. It still reads like a procedural material applied to a digital head.

### Fair human

- Forehead and cheeks have an excessively uniform underlying curvature.
- Freckles look like sparse surface pigmentation.
- The lower eyelids lack convincing folds and tissue tension.
- The nose has insufficient local oil variation, cartilage structure, and alar definition.
- The lips lack clear vermilion boundaries and localized compression.
- The ear has insufficient cartilage detail.
- The neck transitions into a sharply cut bust with an obvious graphic shadow.

### Dark-skinned human

The most important issue is that the second human is the same identity, expression, and groom with different style parameters.

This is confirmed by [render_unified_suite.py, lines 116–152](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/render_unified_suite.py#L116).

The result demonstrates material variation. It provides limited evidence for character diversity.

The lighting also loses too much facial information in the darker material. The whites of the eyes and teeth dominate while the mid-face becomes comparatively flat. The shader explicitly increases roughness and reduces coat weight as the authored brown pigment increases. Those artistic controls deserve separate calibration.

The next skin milestone should establish **identity-specific anatomical detail at approximately 0.5–15 mm**, including folds, asymmetry, localized roughness, vascular structure, and expression-dependent displacement.

The existing pore shader is already spending considerable work below the scale of the most obvious missing features.

## 1.6 Eyes — attractive isolated assets with weak integration

Image #4 shows an iris with reasonably convincing radial detail and good color separation.

At full portrait size, the character still looks wide-eyed and unnaturally cheerful.

Remaining tells include:

- Too much bright sclera relative to surrounding tissue.
- Iris detail that resembles a radial procedural print.
- A remarkably sharp, clean pupil boundary.
- Catchlights that look stamped onto the eye.
- Weak tear-meniscus continuity.
- Limited pink, moist tissue around the medial canthus.
- Inadequate lower-lid response to smiling.
- Insufficient contact between lashes, lid margin, and eyeball.

A convincing smile requires cheek elevation, lower-lid compression, changes in the visible eye opening, nasolabial deformation, and subtle asymmetry. The existing expression exposes too much independently controlled anatomy.

The [bald control](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/renders/human_fair_bald.webp) makes these deficiencies easier to see.

## 1.7 Mouth — the rig mismatch is visible

The human smile has the familiar appearance of a character whose mouth has been opened to display a dental asset.

The upper teeth are:

- Too uniformly bright.
- Excessively separated by dark crevices.
- Faceted along their visible contours.
- Grey near the roots.
- Insufficiently translucent at the incisal edges.
- Weakly integrated with the surrounding gingiva.

The lower lip has very little convincing thickness or tension. The tongue is a saturated, wet, finely textured surface sitting inside a relatively empty dark cavity.

There is a specific mechanical explanation for part of this. The lower teeth and lips are being driven by different expressions. Section 2 quantifies it.

## 1.8 Orc — the strongest concept and the weakest integration

The Orc has a much more distinctive silhouette. It also has the largest collection of conflicting visual systems.

- The topknot resembles a stiff backward-facing brush.
- The crown has isolated high-contrast silver wires.
- The two braids read as curved cables.
- The cheek hair appears in distinct square-ish patches.
- The chin looks like a separate rectangular tassel.
- The scar changes apparent width and continuity through the eyebrow and beard.
- The tusks have sharp polygonal facets and uncertain lip contact.
- The upper teeth compete with the tusks for attention.
- The olive skin loses much of its facial structure in the raking rig.

See the [Orc profile](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/renders/orc_hero_profile.webp). The topknot particularly needs a real gathered section, an actual tie, and a transition from stretched scalp hair into free-hanging hair.

The Orc should be a showcase for Loft's procedural control. Give him asymmetrical grooming history, partially broken beard growth around scar tissue, visibly worn tusks, and a coherent three-section plait.

## 1.9 Lighting — three presets, one underlying weakness

Image #3 is valuable because it exposes how the materials behave as illumination changes.

The raking setup produces attractive contrast but loses too much orbital and beard information. The overcast setup leaves an implausibly sharp jaw shadow. The studio setup gives the hair an uninterrupted band of gloss.

The renderer has analytic panel reflections, directional diffuse lighting, fixed-size shadow filters, independent ambient terms, and additional artistic rim contributions.

Those pieces do not yet describe the same lighting environment.

The target should be a common emitter definition that determines radiance, angular extent, shadow softness, corneal reflections, skin specular response, and hair highlights.

---

# 2. Deep engineering and physics audit

## 2.1 P0 — The integrated contact rig is using incompatible inputs

This is the most consequential engineering issue I found.

The [unified baker, lines 893–930](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/bake_unified_tables.py#L893) combines three upstream systems.

| Resource | Actual source |
|---|---|
| Rest geometry and tissue | `aaa_face_sprint` → lane01 |
| Expressions | lane01 → `exp06_loft_gpu` |
| Jaw transforms, eye centers, contact LUT, drape basis, tusk cones | lane02 |

The baker compares the human rest positions with lane02. It does not perform the corresponding Orc verification or validate the expression-to-pose relationship.

### The expressions differ

Compare the [exp06 expression recipes](file:///Users/nicholasbardy/git/loft/out/gnm_frontier_12/exp06_loft_gpu/pack_gnm.py#L353) with the [lane02 recipes](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/pack_contact_stack.py#L962).

| Expression control | Unified facial morph | Contact pose |
|---|---:|---:|
| Human jaw drop | **0.24** | **0.52** |
| Human upper lip raiser | 0.32 | 0.28 |
| Human dimpler | 0.35 | Absent |
| Orc jaw drop | **0.62** | **0.48** |
| Orc lower lip depressor | **0.95** | **0.55** |
| Orc upper lip raiser | 1.00 | 0.85 |
| Orc chin raiser | 0.25 | Absent |

I reprojected both recipes through the retained 383-mode GNM basis and refitted the jaw using lane02's weighted Kabsch method.

As a control, my lane02 reconstruction reproduced its retained raw GPU vertex readbacks within **0.000023 mm**, and the fitted rotations agreed with the manifest to within \(2\times10^{-10}\).

The discrepancy is substantial.

| Difference from fitting to the actual unified expression | Human smile | Orc snarl |
|---|---:|---:|
| Median lower dental displacement | **5.09 mm** | **2.57 mm** |
| Median front lower dental displacement | **6.45 mm** | **3.15 mm** |
| Maximum lower dental displacement | 6.88 mm | 3.31 mm |
| Maximum lower-lip expression disagreement | **9.52 mm** | **6.55 mm** |

In the human, the mismatched transform places the front lower dental region approximately 6.07 mm farther down and 1.94 mm farther back on average.

That is a major contributor to the empty mouth appearance.

### The Orc rest geometry also differs

Lane01 uses [`sculpt_orc_identity`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane01_hero_gpu_skin/pack_hero_gnm.py#L714). Lane02 uses a separate [`sculpt_orc_hero`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/pack_contact_stack.py#L146).

I compared the reconstructed unified Orc against lane02's retained `eval_geometry.npz`.

| Rest geometry region | Median difference | Maximum difference |
|---|---:|---:|
| Human, all vertices | 0 mm | 0 mm |
| Orc skin | 0 mm | 3.716 mm |
| Orc eye exterior | 0.583 mm | 0.646 mm |
| Orc lower teeth and gums | 0.707 mm | 2.481 mm |
| Orc lower tusk mask | **1.146 mm** | **2.481 mm** |

The contact clearance is only **0.55 mm**.

Of the 136 lower dental vertices in lane02's tusk shaft mask, 56 reconstructed unified vertices extend beyond the fitted cone by more than that clearance.

Even lane02's original geometry has 44 such vertices.

### The zero-penetration gate is testing the wrong thing

I performed bidirectional edge-versus-triangle intersection tests on actual dental and skin triangles, excluding tangential and endpoint-only intersections.

| Geometry tested | Intersecting triangle pairs |
|---|---:|
| Archived lane02 Orc snarl, lower teeth versus upper teeth | **35** |
| Archived lane02 Orc snarl, lower teeth versus exterior skin | **45** |
| Reconstructed unified Orc snarl, lower versus upper teeth | **53** |
| Same unified Orc with jaw refitted to its actual expression | **0** |
| Reconstructed unified human, lower teeth versus all skin | **165** |
| Same human with refitted jaw | **37** |

Triangle-pair counts describe intersecting surfaces. They are not penetration depths, and inner-mouth intersections do not necessarily appear as visible exterior pokes.

The Orc result is particularly revealing. Refitting the correct jaw eliminates all 53 detected upper/lower dental crossings in that reconstructed pose. The human still requires soft-tissue correction.

The original verifier measures skin vertices against analytic cones. Its reported zero is a valid result for that limited test. It cannot establish mesh-to-mesh clearance.

**Engineering decision:** retire the current unrestricted “contact solved” claim.

Build one identity-and-expression bake that emits all dependent assets together. Record topology, rest-position, expression-weight, collider, and coefficient hashes. Reject mismatches at bake time.

## 2.2 P0 — The partner lip drape cannot be plugged in unchanged

In [gnm_unified_rig.wgsl, lines 401–405](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_rig.wgsl#L401):

```wgsl
let has_tusks = PoseParams[13].w > 0.001;
let do_drape = enable_drape > 0.5 && drape_idx >= 0 && has_tusks;
```

This disables drape on humans and every other identity lacking tusks.

The partner's proposed Human + Elf + three Orc blind test would therefore silently skip the learned correction on two classes of subject.

Further issues:

- The tangent frame changes reference axis at `abs(N_v.x) > 0.9`. A moving surface can cross that threshold and rotate the learned displacement discontinuously.
- `DrapeBasis` has capacity for only `floor(40000/17) = 2,352` active vertices.
- The final unilateral correction tests the nearest analytic cone and performs sequential guards. It gives no general triangle-penetration guarantee.
- The tongue's maximum effective jaw interpolation is `0.85 × 0.75 = 0.6375`.

Separate drape enablement from collider presence. Transport the learned rest frame continuously. Add actual oral surface contact regression tests before accepting the partner payload.

---

## 2.3 Groom generation bugs surviving the 33 fixes

Source: [build_grooms_v2.py](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/build_grooms_v2.py).

### A. Descending smoothsteps are broken in Python

At lines 66–68:

```python
t = np.clip((x - a) / np.maximum(b - a, 1e-8), 0.0, 1.0)
```

For `b < a`, the denominator becomes `1e-8`.

This affects at least:

- Nape weighting, line 768.
- Jaw beard length, line 1013.
- Orc crest width, line 1242.

For example:

```python
crest_w = 4.6 + 1.8 * smooth(2.5, -3.5, z)
```

At `z = 0`, the intended width is approximately 5.277 cm. The implementation returns 4.6 cm. Immediately above `z = 2.5`, it jumps toward 6.4 cm in the opposite direction.

Write descending ramps explicitly as `1 - smooth(lo, hi, x)`.

The WGSL `smoothstep` definition supports reversed distinct edges through its signed denominator. The error lies in the Python helper.

### B. Lash placement selects a bad attachment surface

Lines 520–532 deliberately select triangles containing both exterior and interior skin vertices.

The generated displacement then uses a globe-relative direction and global vertical curl. It has no final collision solve against the actual lid and eye.

In addition, the lateral coordinate is mirrored by eye, while the clump-center correction applied to the X displacement is not consistently mirrored.

Use an oriented exterior lid-margin curve derived from the paired eye metadata. Generate roots by arc length, outside the wetline, with anatomically consistent outward normals and signed lateral coordinates.

### C. The collision solver permits reversals

The current midpoint correction moves each endpoint by half the penetration. With two equally movable endpoints, that also moves the midpoint by only half the required correction.

The subsequent minimum-segment-length operation can push points past neighboring points after collision processing.

The manifest reveals the result.

| Region | p95 bend | Maximum bend |
|---|---:|---:|
| Human scalp | 15.87° | **167.99°** |
| Human beard | 17.68° | **179.07°** |
| Human moustache | 13.09° | **170.42°** |
| Orc beard | 18.11° | **179.93°** |
| Orc braid | 19.22° | 102.73° |

A nearly 180° segment reversal is a local geometric failure. A good p95 cannot excuse it.

Use length, bending, attachment and collision constraints in one consistent solve. Reject curves containing reversals after the final solve.

### D. The beard and brow stiffness is authored directly into the equations

The human brow starts as essentially a straight line:

```python
disp_e = grain[:, None, :] * (b_len[:, None, None] * t[..., None])
```

The measured median bend is **0.30°**.

The beard's primary Y displacement is directly proportional to `-beard_len * t**0.96`. The Orc chin uses a hard geometric region test.

These are the shapes visible in the images.

### E. The braids are mathematically twisted ropes

Lines 1389–1410 create three phase-shifted helices with identical handedness.

A plait requires alternating crossings, changing relative ordering, and varying bundle compression. The existing construction produces three strands rotating together around a centerline, with part of the twist suppressed by the emergence envelope.

Build three flattened bundles in a parallel-transport frame. Alternate the left and right bundle crossings. Constrain their contact and create visible compression at the tie.

### F. The scalp underpaint and root distribution disagree

The atlas baker and groom generator use different hairline offsets, transitions, masks and sideburn formulas.

Compare [bake_unified_tables.py, lines 382–400](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/bake_unified_tables.py#L382) with [build_grooms_v2.py, lines 890–909](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/build_grooms_v2.py#L890).

Generate follicle density from the actual groom roots in rest-surface coordinates. This removes an entire class of visible boundaries.

---

## 2.4 Hair visibility — the “unbiased” cutoff is biased

Source: [gnm_hair_solid.wgsl, lines 405–504](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hair_solid.wgsl#L405).

At the current portrait camera target:

\[
s = \frac{336\text{ mm}}{1024}
  = 0.328125\text{ mm/pixel}
\]

The present strand diameters become:

| Fiber | Diameter | Projected width |
|---|---:|---:|
| Human scalp | 0.205 mm | 0.625 px |
| Human beard | 0.220 mm | 0.670 px |
| Human brow | 0.140 mm | 0.427 px |
| Human lash | 0.090 mm | 0.274 px |
| Proposed fine hair | 0.070 mm | 0.213 px |

The shader imposes a 0.35-pixel minimum radius, scales coverage, promotes coverage above 0.5 to fully opaque, then runs an additive fringe pass.

For an isolated strand:

- Coverage 0.499 produces approximately 0.459 opacity.
- Coverage 0.500 produces 1.000 opacity.

That is a discontinuity of approximately **0.54**.

I numerically integrated the shader's one-dimensional coverage response over subpixel phase.

| Fiber | Physical projected width | Integrated apparent width |
|---|---:|---:|
| Scalp | 0.625 px | **0.837 px** |
| Beard | 0.670 px | **0.896 px** |
| Brow | 0.427 px | 0.393 px |
| Lash | 0.274 px | 0.252 px |

The scalp and beard are approximately **34% wider again** at portrait resolution.

The physical scalp diameter is already nearly three times the proposed 0.07 mm. The visibility algorithm pushes the effective discrepancy toward four times.

At the dedicated eye close-up, a 0.09 mm lash occupies approximately one pixel in the resolved image. A 0.20 mm moustache fiber occupies approximately two pixels in the mouth crop.

The wire appearance follows directly from these numbers.

### The fringe pass also reprocesses opaque fibers

A fragment that survived the solid pass can be shaded again in the fringe pass.

The fringe depth allowance is:

\[
0.00035(220-25)\times10 = 0.6825\text{ mm}
\]

Fragments nearly seven-tenths of a millimeter behind the opaque hair surface can contribute.

Other allowances include:

- Hair against face — 0.234 mm.
- Cornea against face — 0.4875 mm.

Those tolerances are enormous relative to a 0.07 mm fiber.

### Important correction to the previous architecture diagnosis

[stdlib/groom/curve.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl) already computes a useful optical-depth approximation.

Its transmittance is:

\[
T = e^{-\sum_i -\ln(1-\alpha_i)}
  = \prod_i(1-\alpha_i)
\]

That is the expected transmittance under independently composited coverages. Its color reconstruction loses ordering information.

The ghost-skull problem is substantially a **density and representation problem**. An exact depth sort alone cannot manufacture missing optical depth.

A 0.07 mm strand centered over a portrait pixel has approximately 0.213 coverage.

| Such layers | Remaining transmittance |
|---|---:|
| 4 | 38.3% |
| 8 | 14.7% |
| 16 | 2.2% |
| 20 | 0.8% |

Even eight perfectly sorted layers can leave substantial scalp visibility.

That is why I would reject a pure K=8 implementation as the primary solution.

---

## 2.5 Hair scattering — good foundation, several remaining physical errors

The shared [hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl) is one of the stronger components of the project.

The reflectance inversion, internal attenuation recurrence, projected scattering convention, and residual internal-reflection term are broadly consistent with the [PBRT-v4 hair model](https://pbr-book.org/4ed/Reflection_Models/Scattering_from_Hair).

I would retain it as the numerical reference.

### The 12-node quadrature still fails the previous acceptance criterion

I independently evaluated the current integral using higher-precision numerical integration.

For one representative dark-fiber configuration:

- \(C=0.008\)
- \(\eta=1.55\)
- \(\beta_m=0.32\)
- \(\beta_n=0.38\)
- Cuticle angle 2.5°
- \(\sin\theta_o=-0.8\)
- \(\sin\theta_i=0.95\)
- Relative azimuth \(\pi\)

| Quadrature | Projected scattering |
|---|---:|
| 12 nodes | 0.033862 |
| 64 nodes | 0.061424 |
| 16,384 nodes | 0.070889 |

The 12-node result is **44.9% below the 64-node reference**.

Claude's item #3 requested every azimuth within ±25%.

Uniform midpoint sampling in `h` undersamples rapidly changing contributions at grazing incidence.

Use a converged offline or on-load integration with:

\[
h=\sin\gamma,\qquad dh=\cos\gamma\,d\gamma
\]

Bake the integrated azimuthal scattering into a compact lookup table. Evaluate runtime interpolation with a measured error bound.

### The current lighting adds excess energy

[gnm_hair_solid.wgsl, lines 328–331](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hair_solid.wgsl#L328) adds a wrap-diffuse volume term on top of projected fiber scattering.

For the neutral grey Orc palette, I integrated a representative white-furnace configuration.

| Contribution | Approximate normalized energy |
|---|---:|
| Current projected single-fiber model | 0.917 |
| Added wrap term | 0.462 |
| Combined | **1.379** |

This is a diagnostic integral before the scene's empirical light multipliers. Actual rendered pixels depend on the rig and visibility.

The excess shows that the added term has no defined energy allocation.

The residual in Chiang accounts for higher-order internal reflections **inside one fiber**. Inter-fiber multiple scattering requires a separate transport model.

Replace the wrap contribution with a calibrated, explicitly budgeted multiple-scattering approximation. Remove the arbitrary scattering clamp at 6 once finite-emitter integration and variance filtering are established.

### Root AO measures the wrong distance

At line 292:

```wgsl
let height_cm = length(p - start);
```

That is distance from the follicle.

A strand traveling tangentially along the scalp for 30 mm can remain only 0.2 mm above the skin while receiving the AO of a fully exposed fiber.

Store actual skin clearance during binding or deformation. Use local bundle density and physical separation for occlusion.

### The tangent and illumination frames disagree

The comb shader shades using the incoming segment tangent. Ribbon expansion uses a centered tangent. The root normal also influences lighting along entire long braids.

Use the same transported tangent frame for binding, shading and ribbon coverage. Shade each lock using its local orientation.

---

## 2.6 Shadows — nearest depth cannot represent hair volume

The existing hair shadow map stores one depth per texel, with a minimum effective rasterized footprint of approximately 0.642 shadow texels.

The shader subsequently estimates absorption from distance behind that nearest depth:

\[
T = \exp[-92\,\Delta z\,(1-\sqrt C)]
\]

The fundamental problem is that \(\Delta z\) includes empty space.

A single strand suspended 30 mm above the forehead can produce considerable attenuation throughout the intervening air. Dense hair compressed into a thin layer can produce insufficient attenuation.

Further issues:

- Shadow absorption uses the palette base color, ignoring actual grey fibers and local pigment variation.
- Skin receives a scalar hair visibility approximation.
- Face and hair visibility are averaged separately before multiplication.
- The rim light receives no equivalent hair-density field.
- The key and rim shadow normal offsets reach 1.4 mm, with additional depth bias of approximately 1.5–3.9 mm.

The softbox lighting cannot generate convincing contact with those shadow approximations.

Replace the isolated hair depth map with a **depth-dependent optical-depth map**, described in Section 4.

---

## 2.7 Face shader bugs

Source: [gnm_face_unified.wgsl](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_face_unified.wgsl).

### P0 — Cornea and eye interior duplicate wet interfaces

Lines 917–921 assign a tear-like base response and 0.85 coat to the eye interior. A separate cornea draw adds another reflection. The post pass transmits:

```wgsl
1.0 - cornea.a * 0.20
```

At normal incidence with Fresnel near 0.025, only 0.005 of the underlying radiance is removed while approximately 0.025 of reflected radiance is added.

The tear shader also adds a view-dependent bright color independent of incident emitter radiance.

Use a single external wet interface:

\[
L_o = F L_r + (1-F)L_{\text{interior}}
\]

Give the tear meniscus distinct geometry and normals where its thickness warrants it. Couple catchlight visibility to the moving lids.

### P0 — Gaze mixes coordinate spaces

Lines 849–851 derive the eye-local direction from rest position and pass a world-space view vector into `iris_point`.

The rig rotates the eyeball independently.

Transform the view through the inverse live eye rotation before solving refraction in rest-eye coordinates. Derive eyelid occlusion from the actual moving lid margin.

### P0 — GGX peak is numerically crushed

Lines 302–305:

```wgsl
let d = a2 * scene::INV_PI / max(d_den * d_den, 1e-6);
```

At roughness 0.068, the correct GGX distribution peak is approximately **14,887**. The denominator clamp limits it to approximately **6.81**.

That is a loss exceeding three orders of magnitude.

Evaluate the denominator stably:

```wgsl
let nh2 = clamp(nh * nh, 0.0, 1.0);
let den = (1.0 - nh2) + nh2 * a2;
let D = a2 * INV_PI / max(den * den, 1e-20);
```

Integrate narrow lobes over finite emitter extent and pixel-normal variance. Otherwise the restored peak will create severe sparkle.

### P0 — Teeth still receive duplicate attenuation

At lines 989–990:

```wgsl
cavity_att = mix(0.30, 1.0, corner_eff) * upper_sh_att;
spec_ao *= corner_eff * upper_sh_att;
```

The final specular expression multiplies both.

For the strongest upper-lip shadow:

\[
0.42^2=0.1764
\]

This partly explains the remaining grey tooth roots.

Separate direct-light visibility, ambient occlusion and material reflectance. Apply the same physical visibility once to each applicable light contribution.

### P1 — Ear transmission is gated by the wrong lights

At lines 1048–1051, `back_rim` already includes `rim_vis`, and the final expression multiplies everything by `vis_hair * rim_vis`.

Consequences:

- Rim transmission receives squared rim visibility.
- Key transmission depends on rim visibility.
- Rim transmission depends on the key's hair visibility.

Each emitter needs its own visibility and thickness evaluation.

### P1 — Tissue channel aliasing

The upstream packer multiplexes `TissueZone[2].z` between tear-line and scar-rim data.

The face shader consumes `a.m1.w` as a scar-rim value and subsequently as tear weight.

Human orbital tissue can consequently receive scar coloration and roughness modification.

Classify the channel once at the tissue boundary. Keep separate semantic fields after decoding.

### P1 — Scar geometry and pigmentation disagree

I compared the reconstructed Orc's displaced scar field against the analytical shader scar, evaluated at the same rest vertices.

| Core threshold > 0.30 | Vertices |
|---|---:|
| Sculpted scar | 43 |
| Analytical shader scar | 36 |
| Shared vertices | **12** |

The visible scar and the physically displaced wound occupy substantially different locations.

A single rest-surface wound field should drive displacement, scar rim, pigmentation, roughness, stubble suppression, and follicle eligibility.

There is also a WGSL portability issue in [gnm_shared_scene.wgsl, lines 117 and 123](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_shared_scene.wgsl#L117). The scar rim evaluates `pow(x, 2.0)` with potentially negative `x`. Negative bases are outside the defined [WGSL `pow` domain](https://www.w3.org/TR/WGSL/#pow-builtin).

Use `x*x`.

---

## 2.8 Subsurface scattering and precision audit

The irradiance-only diffusion design is worth keeping. It preserves crisp pigment and surface detail.

The current quadrature is severely undersampled in several channels.

The [post shader](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_unified_post.wgsl#L87) uses 24 equally spaced radial samples. The first is at 0.0775 mm. The [dermis material](file:///Users/nicholasbardy/git/loft/stdlib/materials/dermis.wgsl) truncates at \(16d\).

Using the baked material settings at unit radius scale:

| Material | Nonzero red taps | Green | Blue |
|---|---:|---:|---:|
| Fair human | 24 | 6 | 2 |
| Dark human | 7 | 2 | **1** |
| Orc | 11 | 12 | 3 |

For the dark material, the blue diffusion length is approximately 0.00935 mm. At sufficiently small permitted radius scales, that channel can receive **zero contributing samples**.

The normalization then returns zero for that channel.

### Correct approach

The existing Burley helper supplies radial probability density. Its cumulative mass is:

\[
F(r)=1-\frac14 e^{-r/d}-\frac34 e^{-r/(3d)}
\]

Use exact radial annulus mass:

\[
w_j=F(r_{j+1})-F(r_j)
\]

Assign unresolved mass directly to the center pixel. Sample remaining annuli according to their contribution, use depth and material-boundary rejection, and fall back to center irradiance independently per channel.

Additional corrections:

- Multiply pixel-per-mm scale by `950 / z_center_mm`.
- Preserve the actual RGB diffusion profile. The current post shader reconstructs it from a scalar derived mainly from red.
- Prevent cross-material diffusion between teeth, tongue, lips, and skin.
- Evaluate sampling stability over moving poses.
- Keep specular and surface pigmentation outside diffusion.

### The current depth projection is only exact at vertices

The shared projection writes linear camera depth multiplied by clip W.

After rasterization, the resulting depth is screen-linearly interpolated. The true camera-space surface depth follows reciprocal interpolation.

For an edge spanning 90–92 cm, the midpoint error is approximately **0.11 mm**.

That is already larger than a fine hair.

Use conventional perspective depth:

\[
z_\text{clip}=\frac{F(z-N)}{F-N},\qquad w=z
\]

\[
z_\text{camera}=\frac{FN}{F-d(F-N)}
\]

Decode into physical units before comparing hair, cornea, and skin.

### Atlas sampling can move pore phase

The shader sets procedural frequency using `390 / metric_s`.

At UV 0.5, changing `metric_s` from 1.00 to 1.01 shifts procedural phase by roughly 1.93 cells.

That creates a risk of pore discontinuity and swimming across spatially varying atlas-scale values.

Bake stable rest-space microstructure, directional slopes and variance. Retain live expression modulation through strain and deformation.

Also investigate the atlas thickness measurement. The [atlas manifest](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/atlas_manifest.json) reports a median and maximum of 42 mm, which is also the baker's thickness cap. The transport model needs an explicit validity field wherever thickness is unresolved.

---

## 2.9 Audit of the “all 33 fixed” statement

| Previous items | Assessment |
|---|---|
| #1, #2 | Major pigment and lighting improvements. Additional scattering energy remains unaccounted for. |
| #3 | Fails the stated worst-case quadrature criterion. |
| #4, #5 | Scalp and braid burial improved. Lash burial and extreme reversals remain. |
| #6 | Nose frosting fixed visually. Rim visibility remains inconsistent across systems. |
| #7, #8 | Better pupil and iris appearance. Duplicate interfaces, gaze-space and collider issues remain. |
| #9 | Coverage remains biased and discontinuous. |
| #10 | Tooth specular attenuation remains duplicated. |
| #11 | Decode matches vertex projection. Raster interpolation still introduces metric error. |
| #12–#16 | Better distribution and pigment. Physical widths, clearance, and root masks remain problematic. |
| #17 | Shader and follicle expression agree much better. Displaced scar geometry differs. |
| #18–#20 | Presentation improved. Emitter consistency and transmission visibility remain unresolved. |
| #21 | Tongue follows part of the jaw motion. Upstream expression mismatch compromises the result. |
| #22 | Removing lash shadow hides a symptom. Lash geometry is severely buried. |
| #23 | Supersampling exists. The claimed exact scene-linear resolve is incorrect. |
| #24 | Chromatic attenuation exists. It measures distance through air. |
| #25 | Gates cover selected metrics. Their scope excludes important failure cases. |
| #26 | Honest contention flag. Pass-attribution numbers require correction. |
| #27–#29 | Shared scene, lens ownership and tonemapping are useful improvements. |
| #30 | Good separation of scattering and pigmentation. Poor radial quadrature in short channels. |
| #31 | Mips are real. Motion stability remains unverified. |
| #32 | Chiang/PBRT attribution is appropriate. |
| #33 | Random clump widths implemented. Lash placement and emergence still fail. |

I would replace “all 33 fixed” with **“all 33 addressed, several acceptance criteria require reopening.”**

---

# 3. Performance audit — where 37 ms actually goes

## 3.1 The measured baseline

I recomputed the statistics from [profile_gpu_v2.json](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/profile_gpu_v2.json), using Loft's nearest-rank convention.

| Measurement | Result |
|---|---:|
| Adapter | Apple M4 Metal |
| Resolution | 1024 × 1024 |
| Warmup | 15 frames |
| Measured | 60 frames |
| Precision setting | `half` |
| Contended | **true** |
| Minimum | 30.352 ms |
| p50 | **37.410 ms** |
| p95 | **44.323 ms** |
| Maximum | 52.857 ms |

Equivalent throughput at the median is approximately 26.7 FPS.

The trace is unsuitable for establishing an exclusive performance baseline. The load-control measurement changes from 2.917 ms to 0.845 ms during the run.

### A second issue — the pass timing breakdown double-counts work

The current [native timestamp collector, lines 78–82](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/lib.rs#L78) computes each pass duration from the previous pass's end timestamp using saturating subtraction.

In **59 of the 60 frames**, `shadow` ends before `comb`.

The collector assigns zero to the regressing interval, moves the reference timestamp backwards, then counts part of the overlap again.

For frame 15:

- Actual frame span — 33.967 ms.
- Sum of reported pass times — 35.843 ms.

Across the trace, the median excess is approximately **3.549 ms**.

No Rust change is needed for this project. Analyze `frame_stamps[].ticks` externally and use monotonic timing windows.

### Corrected non-overlapping frame windows

| Window | p50 | p95 |
|---|---:|---:|
| Frame start through rig and rim shadow | 0.752 ms | 1.019 ms |
| Rim end through comb, key and hair shadow | 6.824 ms | 8.481 ms |
| Hair-shadow end through actor and cornea | 5.954 ms | 7.058 ms |
| Cornea end through both camera hair draws | **22.838 ms** | **27.163 ms** |
| Expose | 0.804 ms | 0.905 ms |
| **Entire measured frame** | **37.410 ms** | **44.323 ms** |

These are frame-attribution windows, not isolated pass execution costs. GPU work overlaps the boundaries.

The combined hair-heavy windows occupy approximately **29.62 ms at p50**.

The remaining windows occupy approximately **7.67 ms**.

The conclusion is clear. Getting under 10 ms requires aggressive reductions in both the hair path and the face shader.

## 3.2 Current hair workload

From [gnm_hero_unified.loft](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/gnm_hero_unified.loft):

\[
48,000 \times 15 = 720,000\text{ segments}
\]

Each segment produces six pulled vertices.

| GPU operation | Per frame |
|---|---:|
| Hair control points | 768,000 |
| Hair segments | 720,000 |
| Vertices per hair draw | 4,320,000 |
| Hair draws | 3 |
| Total hair vertex invocations | **12,960,000** |
| Hair triangles submitted | **4,320,000** |
| Azimuthal logistic evaluations | **82,944,000** |
| Vector absorption exponentials | 9,216,000 |
| Rim visibility reads during comb | 3,072,000 |

Every surviving camera hair fragment additionally performs up to eighteen shadow texture reads and nine RGB exponential evaluations.

The fringe pass revisits much of the same geometry.

This is an exceptionally unfavorable workload for a tile-based GPU:

- Millions of tiny triangles.
- Heavy vertex pulling.
- Repeated control-point loads for neighboring vertices.
- Expensive camera and projection reconstruction.
- Fragment discard.
- Small primitive coverage relative to fragment quads.
- High overdraw in dense regions.
- Repeated render-target reads and writes.
- Significant transcendental pressure.

### Current explicit memory footprint

| Resource | MiB |
|---|---:|
| Face atlas | 84.00 |
| Rest groom | 11.72 |
| Live fibers | 35.16 |
| Other authored tables | 29.79 |
| Three 1536² shadow maps | 27.00 |
| Camera depth maps | 8.00 |
| Six RGBA16F camera targets | 48.00 |
| **Total authored allocation** | **243.67** |

This excludes runner allocations, presentation resources, driver bookkeeping and transient implementation storage.

### The suggested 4–6 CP optimization is insufficient

Keep 16 CPs for long scalp and braids and reduce short facial hairs to 4–6 CPs.

| Character | Current segments | Reduced segments | Geometric reduction |
|---|---:|---:|---:|
| Human | 720k | 456–500k | 1.44–1.58× |
| Orc | 720k | 330–395k | 1.82–2.18× |

Even ideal proportional scaling cannot deliver the proposed 2.5× reduction on both characters.

The camera shading, density, shadowing and overdraw costs also remain.

**The correct optimization is to stop rasterizing the invisible interior fibers.**

---

# 4. The real `stdlib/groom/` architecture

## 4.1 Architecture comparison

All memory estimates below are for 1024².

| Approach | Memory | Determinism under Loft | Quality | Decision |
|---|---:|---|---|---|
| PPLL, average four nodes/pixel | ~68 MiB | Requires deterministic overflow handling and sorting | Excellent when fully provisioned | Reject for primary runtime |
| PPLL, average eight nodes/pixel | ~132 MiB | Same issue | Excellent when fully provisioned | Reference experiments |
| Fixed K4, 8-byte entries | 32 MiB | Possible with compute ownership | Strong front-layer ordering | Use locally |
| Fixed K8, 8-byte entries | 64 MiB | Possible with compute ownership | Better ordering, remaining tail loss | Reference tier |
| 4× MSAA RGBA16F + depth | 48 MiB | Fixed sample pattern possible | Limited fractional coverage | Secondary option |
| Stochastic transparency + TAA | History dependent | Seeded replay possible | Strong after accumulation, noisy on motion | Later temporal enhancement |
| Sculpted locks + explicit fine fibers | Asset dependent | Excellent | Best performance/quality opportunity | **Primary representation** |
| 64³ dual scattering | 1–several MiB | Integer voxel accumulation possible | Better volume lighting | Add after visibility |

### Why conventional PPLL loses

A 16-byte node with an average of eight fragments per pixel already consumes 128 MiB. A four-byte head pointer adds another 4 MiB.

Average allocation provides no bound on dense pixels.

Atomically allocated lists also acquire fragments in execution-dependent order. Stable sorting can restore determinism if every fragment fits. Once the pool overflows, the surviving set itself becomes execution-dependent.

A fixed-size fragment K-buffer has another problem. Without interlocks, an `atomicMin` on depth followed by a separate payload store is a race. A later winner can inherit an earlier loser's color.

There are valid multi-pass solutions, including techniques inspired by [AMD's TressFX ShortCut](https://gpuopen.com/news/tressfx-3-1/). They carry additional rasterization and bandwidth costs.

### Why stochastic transparency loses as the base renderer

For a 0.213-coverage fiber, four independent binary samples have opacity standard deviation:

\[
\sqrt{\frac{0.213(1-0.213)}4}\approx0.205
\]

That is extremely visible on lashes and silhouettes.

Temporal accumulation helps, but requires stable motion vectors, history ownership, disocclusion rejection, camera-cut reset and strand correspondence.

[Stochastic transparency](https://research.nvidia.com/publication/2011-08_stochastic-transparency) remains useful as a future temporal refinement. The base renderer should produce a convincing first frame.

### Why dual scattering belongs in a separate stage

A 64³ grid over a 320 mm head volume has 5 mm voxels.

A voxel is approximately 71 fine-hair diameters across.

The grid is appropriate for low-frequency transport, density and inter-fiber scattering. It cannot resolve an eyelash, an individual tip, or a subpixel silhouette.

The [Zinke dual-scattering model](https://www.cemyuksel.com/research/dualscattering/) provides a useful decomposition into global forward and local multiple scattering.

Its contribution is lighting. Visibility still needs a separate solution.

---

## 4.2 Winning representation

I would represent the groom at three physical scales.

```text
Artist-authored or procedurally optimized guides
                   │
          Live deforming frames
                   │
       ┌───────────┼─────────────┐
       │           │             │
  Dense lock    Surface       Individual
  interiors    microtufts     fine fibers
       │           │             │
  Opaque Z     Continuous     Continuous
  visibility   coverage       coverage
       │           └──────┬──────┘
       │                  │
       │          Tiled K4 resolve
       │          + optical tail
       └──────────────────┤
                          │
                  Linear composite
```

### Layer A — Dense sculpted lock interiors

Use deformable, tapered, irregular elliptical sweeps created from artist-authored guide bundles.

Allocate up to 256 visible lock cores.

Each has:

- One or more centerline guides.
- A transported cross-section frame.
- Two varying radii.
- Asymmetric flattening.
- Local twist and secondary shape variation.
- Root, middle and tip density profiles.
- Preintegrated directional fiber response.

The core exists strictly inside a region established as optically dense by a higher-density reference groom.

I would require:

\[
T_{\text{reference}} \leq 0.01
\]

across approved views before promoting an interior to opaque coverage.

Inset the core from the visible boundary. Explicit fibers and translucent microtufts form the outer silhouette.

**Never give the scalp one continuous opaque cap.** Preserve partings, exposed scalp, changing density, and negative space.

### Layer B — Microtufts

Use small tapered bundles to represent correlated groups of fibers near the surface.

For a bundle containing \(m\) unresolved fibers of diameter \(d\) over projected width \(W\), an initial packing approximation is:

\[
T_{\text{bundle}} \approx \left(1-\min(1,d/W)\right)^m
\]

Calibrate the actual optical-depth profile against the reference groom, including orientation and local density.

These bundles reproduce the missing intermediate scale between individual wires and a solid helmet.

### Layer C — Explicit fibers

Use physically authored widths:

| Region | Initial diameter target |
|---|---:|
| Human scalp | 0.055–0.085 mm |
| Human beard | 0.075–0.125 mm |
| Moustache | 0.065–0.105 mm |
| Brow | 0.045–0.080 mm |
| Lash | 0.045–0.075 mm |
| Orc coarse fibers | 0.090–0.160 mm |

These are proposed look-development ranges.

Keep explicit strands for:

- Hairline transitions.
- Partings.
- Silhouettes.
- Flyaways.
- Lock separation.
- Beard edge breakup.
- All important lash and brow shapes.

The moustache, lashes and brows should be rendered through actual fractional coverage. Keep opaque lock interiors away from these sparse regions.

### Preserve optical depth across LODs

This is the central invariant.

For each region:

\[
\tau_{\text{reference}}
\approx
\tau_{\text{core}}+
\tau_{\text{tufts}}+
\tau_{\text{explicit}}
\]

Calibrate the partition with high-density reference views. Preserve negative space and scale the unresolved contribution as explicit fiber counts change.

The current renderer effectively preserves strand count while allowing visual opacity to change dramatically with projection.

---

## 4.3 Exact first implementation budget

| Geometry | Count | Spans each | Total spans |
|---|---:|---:|---:|
| Deforming guide curves | 512 | 15 | 7,680 |
| Dense lock interiors | 256 | 15 | 3,840 |
| Long explicit curves or tufts | 1,024 | 12 | 12,288 |
| Short explicit curves or tufts | 4,096 | 5 | 20,480 |
| **Residual camera/shadow segments** | | | **32,768** |

The 5,120 runtime curves include representative microtufts. They preserve the optical contribution of a much denser authored reference.

Use six cross-section sides for the first lock implementation.

\[
256\times15\times6\times6=138,240
\]

That gives 138,240 side vertices. Reserve another 9,216 for end caps, bringing the fixed draw capacity to **147,456 vertices**.

The current camera hair draws submit 8.64 million vertices.

The proposed camera lock draw submits 147,456 vertices, with the remaining coverage handled in compute.

This removes over **98% of the current camera hair vertex submissions**.

---

## 4.4 Exact pass graph and binding budget

The relevant Loft behavior is already available in [frame_pass.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/frame_pass.rs#L133), [bundle.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/bundle.rs#L591), and [attachments.rs](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/attachments.rs#L112).

Authored draws have fixed vertex counts. Compute dispatch can use explicit or indirect extents. First opaque attachment use clears the target, and subsequent draws load it. Custom storage-image targets support 2D RGBA16F and RGBA32F.

The following design uses those capabilities directly.

`FrameUniform`, sampled textures and ordinary render attachments are excluded from the storage-buffer column. Storage-image outputs are listed separately.

| # | Pass | Storage buffers | Output | Target ms |
|---|---|---:|---|---:|
| 1–5 | Existing corrected GNM rig | 4/5/6/7/5 | BodyFinal, Normals | 0.65 |
| 6 | Frame and lighting constants | 4 | FrameData | 0.03 |
| 7 | Deform guides and transported frames | 6 | LiveGuides | 0.22 |
| 8 | Combined face and lock key depth | 4 | KeyZ | 0.32 |
| 9 | Combined face and lock fill depth | 4 | FillZ | 0.25 |
| 10 | Combined face and lock rim depth | 4 | RimZ | 0.28 |
| 11 | Clear tile masks and deep shadow | 2 | Masks, Deep | 0.52 |
| 12 | Expand residual segments and bin | **8** | Segments, Masks | 0.37 |
| 13 | Find nearest fine-hair key depth | 3 | Deep | 0.20 |
| 14 | Accumulate optical depth | 3 | Deep | 0.35 |
| 15 | Prelight residual segments | 6 | Lit | 0.40 |
| 16 | Render lock interiors | 4 | Three MRTs + Z | 0.62 |
| 17 | Render face and oral tissues | **8** | Same MRTs + Z | 2.65 |
| 18 | Render frontmost cornea | 7 | Cornea + CorneaZ | 0.12 |
| 19 | Tiled K4 and optical-tail resolve | 3 | Fine RGBA32F | 1.65 |
| 20 | SSS, cornea, hair composite, expose | 1 | Swapchain | 0.85 |
| | **Total engineering target** | **≤8** | | **9.48 ms** |

These are proposed engineering allocations, not measured results. The transition from the current 37 ms trace to 9.48 ms requires successful prototype measurements.

### Exact storage contracts for the new passes

| Pass | Reads | Writes |
|---|---|---|
| Frame | Style, Lens, PoseParams | FrameData |
| Guides | BodyFinal, Rest, OpaqueDraw, GuideBind, GuideRest | LiveGuides |
| Each light depth | BodyFinal, OpaqueDraw, LiveGuides, FrameData | Depth attachment |
| Clear | — | Masks, Deep |
| Segment expansion | BodyFinal, Rest, OpaqueDraw, FineBind, LiveGuides, FrameData | Segments, Masks |
| Deep minimum and accumulation | Segments, FrameData | Deep |
| Prelight | Segments, FineBind, FrameData, Deep, HairLUT | Lit |
| Locks | LiveGuides, FrameData, HairLUT, Deep | MRTs + depth |
| Actor | BodyFinal, Rest, OpaqueDraw, TissueZone, FaceAtlas, Normals, FrameData, Deep | MRTs + depth |
| Cornea | BodyFinal, Rest, CorneaDraw, TissueZone, Normals, FrameData, Deep | Cornea + depth |
| Resolve | Segments, Masks, Lit | Fine storage texture |
| Expose | FrameData | Swapchain |

The light depth draws each submit up to 248,820 vertices. A single thin dispatcher selects face or lock geometry by vertex index.

Render dense locks before the face into the same attachments. Write zero SSS weight and store their full radiance in the specular plate. The face draw can then benefit from existing depth rejection.

Remove the dedicated clear-cornea and clear-fringe draws. The frontmost cornea has its own depth attachment. Residual compute writes every resolved output pixel explicitly.

---

## 4.5 Buffer layouts and memory budget

### Guides

```wgsl
struct GuideBind {
    anchor: vec4f,
    material: vec4f,
}

struct GuideRest {
    offset_radius: vec4f,
    frame_shape: vec4f,
}

struct GuideLive {
    center_radius: vec4f,
    tangent_radius: vec4f,
    normal_twist: vec4f,
}
```

Use deterministic integer-valued identifiers within the exact integer range of f32 where required by existing tables. Use explicit `u32` rows for atomic and packed buffers.

### Residual segments

```wgsl
struct Segment {
    p0_diameter: vec4f,
    p1_diameter: vec4f,
    screen0: vec4f,
    screen1: vec4f,
}

struct LitSegment {
    color0_opacity: vec4f,
    color1_opacity: vec4f,
}
```

Screen rows contain projected XY, reciprocal camera depth, and physical pixel radius. Segment IDs have a stable mapping back to their curve and material records.

### Full allocation

| Resource | Calculation | MiB |
|---|---|---:|
| Existing non-hair, non-atlas tables | Retained | 29.79 |
| Packed anatomy atlas | 16 × 8-bit channels, three mips | 21.00 |
| Detail slopes, variance and auxiliary atlas | 8 bytes/texel, three mips | 10.50 |
| Guides and residual bind tables | Fixed capacities above | 1.38 |
| Segment buffer | 32,768 × 64 B | 2.00 |
| Lit endpoints | 32,768 × 32 B | 1.00 |
| Tile masks | 4,096 × 1,056 words | 16.50 |
| Deep opacity | 1024² × 5 words | 20.00 |
| Hair scattering LUT | Two roughness profiles, eight material slots | 3.13 |
| Three light depth targets | 3 × 1024² depth32f | 12.00 |
| Opaque three MRTs + depth | RGBA16F × 3 + depth32f | 28.00 |
| Cornea + depth | RGBA16F + depth32f | 12.00 |
| Fine composite | RGBA32F | 16.00 |
| **Total** | | **173.29 MiB** |

Approximately **70.4 MiB less authored allocation** than the present implementation.

WGSL computations remain f32. Packed UNORM and signed-normalized records are storage encodings. Existing explicit RGBA16F attachments remain quantized image storage. Validate that quantization against an RGBA32F reference separately.

The profile's `precision: half` setting alone does not establish which shader arithmetic operates at reduced precision.

---

# 5. Deterministic WGSL algorithms

## 5.1 Parallel-transport guide deformation

Bind each guide root to a triangle using barycentric coordinates.

Transport the rest-frame tangent through the live surface deformation. For each subsequent guide segment, use minimum-rotation transport:

\[
v=t_i\times t_{i+1}
\]

\[
R(x)=x+v\times x+
\frac{v\times(v\times x)}{1+t_i\cdot t_{i+1}}
\]

Handle nearly antiparallel tangents explicitly using the prior transported normal.

This removes the arbitrary reference-axis switches visible in the current generator.

For the first real-time version:

- Offline relax the full guides.
- Runtime apply barycentric root binding.
- Apply prescribed head acceleration and gravity to the guide deformation.
- Project segment lengths and bending limits.
- Enforce coarse moving contact against scalp, jaw, ears and neck.
- Reconstruct followers from the transported frame.

For dynamic simulation, use an XPBD-style update with one workgroup per guide, fixed iterations, and alternating even/odd segment projections. Avoid simultaneous writes to shared constraint endpoints.

Keep blade-like lashes and short brows bound to their moving anatomical surfaces. Their shape should be dominated by authored intrinsic curvature.

## 5.2 Deterministic tile binning without PPLL

Use 16×16 camera tiles.

At 1024²:

\[
64\times64=4096\text{ tiles}
\]

Each tile contains a bitset for 32,768 possible segments:

- 1,024 fine words.
- 32 summary words.

Total:

\[
4096(1024+32)4 = 16.5\text{ MiB}
\]

For each segment, traverse the tiles intersecting its expanded projected line. Use conservative segment-versus-tile tests so long diagonal segments do not fill entire bounding rectangles.

```wgsl
let word = segment_id >> 5u;
let bit = 1u << (segment_id & 31u);

atomicOr(&Masks[base + 32u + word], bit);

let summary = word >> 5u;
atomicOr(
    &Masks[base + summary],
    1u << (word & 31u)
);
```

Integer OR is commutative. Every possible segment has a unique representable bit.

There is no per-tile capacity overflow, scheduling-dependent append order, or lost-fragment allocation.

In resolve, visit summary words and fine words in increasing order:

```wgsl
loop {
    if bits == 0u { break; }
    let b = firstTrailingBit(bits);
    let id = word * 32u + b;
    bits &= bits - 1u;
    // Evaluate id in fixed order.
}
```

Cooperatively stage candidate information in fixed-size workgroup batches. Assign each pixel to one invocation. Keep workgroup barriers in uniform control flow.

This is my preferred Loft-specific adaptation. It trades a predictable mask allocation for deterministic candidate enumeration without interlocks.

Instrument:

- Number of occupied tiles.
- Candidate count per tile.
- Candidate count per covered pixel.
- Actual overlapping segments.
- K4 overflow fraction.
- Candidate tests per frame.
- Maximum workgroup storage.
- Resolve time.

The main risk is excessive candidate testing in dense tiles. Address it with guide clustering, conservative subtile rejection and removal of fully hidden interior fibers. Never silently truncate an overloaded tile.

## 5.3 True analytical fiber coverage

Use the physical projected radius directly.

A raster or compute support region can be wider than a fiber without changing the visible width.

For the initial implementation, retain `fiber::coverage()` for perpendicular box filtering. For production, integrate the projected strip against an axis-aligned square pixel.

Given screen-space unit normal \(n\), let:

\[
a=|n_x|,\quad b=|n_y|
\]

Define \(s=x+(a+b)/2\) and \(q(x)=\max(x,0)^2\).

\[
F(x)=
\frac{q(s)-q(s-a)-q(s-b)+q(s-a-b)}{2ab}
\]

Then the coverage of a strip at signed distance \(d\) with radius \(r\) is:

\[
\alpha=F(r-d)-F(-r-d)
\]

Handle near-axis-aligned cases with the existing one-dimensional helper.

This naturally accounts for orientation-dependent pixel coverage.

Additional requirements:

- Perspective-correct depth along the projected segment.
- Analytic taper along arc length.
- Shared joints with a consistent half-open ownership rule.
- Proper terminal caps.
- No visible minimum fiber width.
- No forced opaque threshold.
- No independently composited overlapping joint duplicates.

## 5.4 Local K4 visibility with an optical tail

Every pixel owns four locally sorted entries.

```wgsl
struct Hit {
    z: f32,
    id: u32,
    alpha: f32,
    t: f32,
}
```

Sort by `(z, segment_id)`. Reject segments behind opaque or corneal depth using physical tolerances.

For each candidate:

1. Evaluate actual coverage.
2. Insert into the nearest four.
3. Send any displaced farther hit into a fixed-order optical tail.
4. Accumulate tail color weighted by optical depth.

The tail is:

\[
\tau_i=-\ln(\max(1-\alpha_i,\epsilon))
\]

\[
\tau_t=\sum\tau_i,\qquad
C_t=\frac{\sum\tau_i C_i}{\tau_t}
\]

Resolve nearest hits front to back:

\[
C \leftarrow C+T\alpha_i C_i
\]

\[
T \leftarrow T(1-\alpha_i)
\]

Then resolve the remaining tail:

\[
C \leftarrow C+T(1-e^{-\tau_t})C_t
\]

\[
T \leftarrow Te^{-\tau_t}
\]

Write premultiplied RGB and opacity.

This preserves front-layer ordering and the aggregate optical depth of the remainder. The tail color is approximate, which must be measured against a complete sorted reference.

The main advantage is that the four-hit state is local to the invocation. No global per-pixel K-buffer allocation is required.

## 5.5 Deep opacity shadows

Use a single key-light buffer containing five `u32` words per texel.

| Word | Meaning |
|---|---|
| 0 | Nearest residual-fiber depth |
| 1 | Optical depth through first 0.5 mm |
| 2 | Optical depth through 2 mm |
| 3 | Optical depth through 8 mm |
| 4 | Total optical depth |

Pass 13 finds the nearest eligible residual hair depth using integer `atomicMin` on nonnegative ordered depth bits. The shadow projection is independent of camera visibility.

Pass 14 rasterizes segment footprints into light-space texels using deterministic compute traversal.

For each covered texel:

\[
\tau = \min(8,-\ln(\max(1-\alpha,10^{-4})))
\]

```wgsl
let q = u32(round(tau * 4096.0));
atomicAdd(&Deep[index], q);
```

Accumulate into the appropriate cumulative bins.

With no more than one contribution per segment per texel per bin, the maximum sum is bounded:

\[
32768\times8\times4096=2^{30}
\]

That fits `u32` with substantial margin.

At shading time, interpolate the cumulative optical depth at the receiver's light-space depth. Filter transmittance over neighboring texels, respecting each texel's opaque depth.

The last interval is a coarse far-tail approximation. Validate its depth distribution against a higher-resolution shadow reference.

This replaces the current estimation of absorption from empty distance behind a single surface.

Start with scalar extinction for fine fibers plus colored scattering in illumination. Introduce chromatic deep opacity only if reference comparison justifies its extra bandwidth.

## 5.6 Preintegrated Chiang scattering

The current shader evaluates the 12-node integral three times per CP, across 768,000 control points.

That is unnecessary.

The projected scattering can be factored into longitudinal and integrated azimuthal components:

\[
S(\omega_o,\omega_i)
=
\sum_{p=0}^{3}
M_p(\theta_o,\theta_i)
Q_p(\theta_o,\Delta\phi)
\]

where:

\[
Q_p=\frac12\int_{-1}^{1}A_p(h)N_p(h)\,dh
\]

Store:

- `M` — 64×64 angle pairs, two roughness profiles, four orders in a vec4.
- `Q` — 64×128 outgoing-angle/azimuth pairs, eight material slots, three vec4 rows per entry.

Memory:

- Longitudinal table — 0.125 MiB.
- Integrated azimuthal table — 3.00 MiB.

Bake through a deterministic on-load WGSL compute schedule, or produce a versioned reference asset through the existing verification tooling.

Interpolate continuously between angular samples, wrap azimuth boundaries, and validate roughness interpolation.

The target is:

- Less than 2% weighted integrated error.
- Less than 10% relative error in significant scattering lobes.
- White-furnace energy within the declared tolerance.
- No arbitrary final radiance clamp.

Evaluate this LUT for visible lock shading and residual endpoints. The current 82.944 million logistic evaluations disappear from ordinary frame execution.

---

# 6. Getting the face pass below 3 ms

The proposed hair architecture still cannot meet the full-frame target if the face remains at its current cost.

I would make four substantial changes.

## 6.1 Pack the atlas

The current face material performs four primary atlas queries and two additional crease queries.

Each query can require eight vec4 loads with trilinear interpolation.

That is **384–768 logical bytes per shaded skin pixel**, before geometry data, procedural noise and shadows.

Store normalized anatomical parameters in packed 8-bit channels, with explicit per-field scaling. Preserve additional precision for slopes, thickness and variance where validated.

Use `unpack4x8unorm` or `unpack4x8snorm` from integer storage rows.

Reduce the base anatomical atlas from 84 MiB to 21 MiB. Allocate 10.5 MiB for stable detail and auxiliary data.

## 6.2 Bake expensive static procedural fields

Move these computations to an identity-specific atlas bake or `on load` authored compute schedule:

- Static vascular distribution.
- Freckle candidates.
- Pore positions and shape.
- Rest-space directional microstructure.
- Crease gradients.
- Static cavity and anatomical masks.
- Scar distance and derivatives.

Retain live controls for pigmentation, blood changes, oil, strain, wound response, and expression.

Eliminate repeated per-pixel regeneration of the same masked noise fields.

## 6.3 Improve visibility before shading

Render the dense lock interiors first. Let hardware depth reject covered skin.

Separate expensive skin-specific operations from oral and ocular material evaluation. Use the existing material classification and thin exhaustive dispatch.

Avoid discards and late depth manipulation on the opaque actor path.

## 6.4 Unify finite-emitter lighting

Use common normalized panel definitions with:

- Emitted radiance.
- Direction and frame.
- Angular half extents.
- Shared geometric visibility.
- Prefiltered gloss response.
- Contact-hardening shadow approximation.
- Chromatic ambient irradiance.

The current 25+9+9 shadow fetch pattern can be reduced using a smaller, well-distributed receiver-aware filter, with independent fill visibility.

I would make the static opaque actor path a **2.65 ms budget gate**. If it exceeds that allocation, profile the packed atlas and procedural-field removal independently before increasing hair budgets.

---

# 7. Multiple scattering and groom physics

## 7.1 The 64³ dual-scattering implementation

This belongs after the foundational renderer works.

Use a flattened 262,144-cell table. Loft's current 2D target support does not require a native 3D resource to implement a 3D field.

A practical first layout:

| Field | Storage |
|---|---:|
| Density | 1 MiB |
| Directional moments | 3 MiB |
| Pigment-weighted density | 3 MiB |
| Forward transport and variance | 4 MiB |
| **Total initial allocation** | **11 MiB** |

Accumulate segment length through each occupied voxel using deterministic integer atomics. Deposit the modeled density of the opaque lock interiors as well, otherwise the scattering field will represent only the explicitly rendered fringe.

Use stable orientation moments instead of a signed average tangent that cancels on opposing fibers.

Then compute:

1. Direct optical transmittance.
2. Forward-scattered spectral transmittance.
3. Accumulated forward angular variance.
4. Local backward-scattering contribution.
5. Illumination broadening based on traversed optical depth.

Maintain separate quantities for directly transmitted and forward-scattered light to prevent double-counting.

A simple scalar density grid and a pastel ambient term would reproduce the current wrap-light problem.

**Provisional incremental budget: 0.6–1.0 ms.** It must be funded by measured savings elsewhere or a lower-cost transport configuration. Adding it on top of the 9.48 ms schedule without recovering time would exceed the target.

## 7.2 Groom creation and physics

The real breakthrough will come from authoring.

The existing [Blender curves importer](file:///Users/nicholasbardy/git/loft/tools/loft-verify/mhr/curves.py#L67) is useful groundwork. It currently assumes a fixed 48k×8 MHR groom and a different rest-table stride. Adapt the input boundary to GNM's actual topology and variable-length curves.

I would build one artist-quality human groom first.

### Authoring hierarchy

- Approximately 100–200 primary scalp locks.
- Several hundred secondary guide trajectories.
- Explicit parting and hairline masks.
- Local density variation.
- Separate temple and sideburn guides.
- Distinct beard zones.
- Separate upper and lower moustache layers.
- Anatomically authored eyebrows.
- Lid-bound lash follicles.
- Carefully selected flyaways.

### Offline relaxation

Use deterministic constraint projection with:

- Rest-length preservation.
- Intrinsic bending.
- Root orientation constraints.
- Clump coherence.
- Gravity.
- Scalp and ear collision.
- Jaw and neck collision.
- Bundle separation.
- Controlled trim variation.

The physical challenge is preserving intrinsic curvature while allowing compliant deformation. Simply increasing gravity will make the groom hang straight.

The Orc braid gets its own alternating crossing constraints and tie anchors.

---

# 8. Verification — rebuild the measurement system first

Several current verification claims are stronger than the evidence supports.

## 8.1 The screenshots are not exact scene-linear SSAA

[render_unified_suite.py, lines 38–65](file:///Users/nicholasbardy/git/loft/out/aaa_hero_unified/render_unified_suite.py#L38) renders a tone-mapped WebP, raises its encoded RGB to 2.2, averages pixels, then re-encodes a second WebP.

The post shader has already applied exposure, vignette, highlight compression and tone mapping.

The result is an approximate display-linear resize of a tone-mapped lossy image.

Correct sequence:

```text
Linear HDR shading
    → SSS
    → cornea
    → hair visibility
    → linear sample resolve
    → exposure
    → tone mapping
    → output encoding
    → WebP presentation
```

Use lossless intermediate readbacks for numerical verification.

The current close-up crops are useful resolved-image crops. They do not establish native 1024² real-time antialiasing quality.

## 8.2 The before/after cameras differ

The yaw agrees, but the human half-height changes from 17.4 to 16.8 cm. The Orc changes from 18.2 to 17.8 cm. Aim and exposure also differ.

The comparison is visually informative. It is unsuitable for precise matched-camera regression scoring.

## 8.3 Existing verification scripts have stale ABIs

The saved tests still include:

- 8-CP groom reshaping.
- Earlier strand-group boundaries.
- Historical cutoffs and width assumptions.
- An inverse ACES calculation while the current shader uses PBR Neutral.

I would not accept the quoted five-decimal pupil luminance as a verified scene-linear measurement from this harness.

## 8.4 Proposed release gates

| Gate | Acceptance criterion |
|---|---|
| Resource compatibility | Exact rest, expression and pose hashes |
| Lower/upper dental collision | Zero crossing triangle pairs across approved poses |
| Lip, tongue and tooth contact | No forbidden surface crossings |
| Lash emergence | Zero inward roots and unintended skin crossings |
| Groom collisions | Zero centerline reversals and flagged penetrations |
| Scar coherence | One shared rest-surface field |
| Fiber width | Integrated coverage within 3% on isolated reference lines |
| Optical depth | Dense interior transmittance ≤1% |
| Hair LUT | Weighted integrated error <2% |
| SSS | Constant irradiance preserved in every channel |
| Determinism | Repeatable local frame hashes under the deterministic tier |
| Binding count | Maximum eight storage buffers per pass |
| Performance | Exclusive 1024² GPU p95 <10 ms |

These are proposed gates for the next milestone.

Add a fixed motion suite:

- Neutral to smile and back.
- Blink with independent gaze.
- Orc snarl and blink.
- 30° head turn.
- Profile-to-front rotation.
- Slowly moving rim light.
- Subpixel camera translation.
- Rapid turn and camera cut.

Still images cannot establish temporal stability. The current shader has several credible shimmer and popping risks that require those sequences.

For timing, run the restored baseline and candidate revision through Loft's existing GPU wrapper with `--zero-contention`, deterministic f32 configuration, 60 warmup frames, and at least 300 measured frames per representative shot.

Record whole-frame p50, p95, worst frame, operating conditions, hashes, adapter, lighting rig, and exact table overrides.

Never compare the current contended trace directly against an exclusive result as a clean speedup claim.

---

# 9. Prioritized execution checklist

## P0 — Restore correctness

**Do this before investing in a new hair renderer.**

| Order | Work | Exit condition |
|---:|---|---|
| 1 | Unify rest geometry, expression projection and pose fitting in one bake | No mismatched dependency hashes |
| 2 | Refit Orc jaw, eyes, tusk colliders and drape data | Correct identity-specific contact |
| 3 | Add triangle-based dental and oral contact verification | Eliminate measured crossings |
| 4 | Separate partner drape enablement from tusk presence | Human and Elf actually execute drape |
| 5 | Rebuild lashes on exterior lid-margin curves | No inward lash roots |
| 6 | Fix descending Python ramps, collision constraints and curve reversals | Valid complete groom |
| 7 | Consolidate scar displacement and material fields | Geometry, pigmentation and follicles agree |
| 8 | Fix corneal energy, gaze frames, tissue aliasing and duplicate attenuation | Pass optical and lighting invariants |
| 9 | Correct metric depth and RGB Burley integration | Stable contact and constant-field tests |
| 10 | Replace stale verification scripts and capture a clean baseline | Trusted numerical reference |

**Expected visible improvement:** the smile and eye integration should improve substantially even with the existing renderer. The Orc's dental arrangement should become mechanically coherent.

## P1 — Build the actual real-time hair engine

| Order | Work | Exit condition |
|---:|---|---|
| 11 | Author a high-quality reference human groom | Convincing silhouette in unlit clay |
| 12 | Adapt the GNM curve import and binding path | Variable-length authored guides |
| 13 | Generate deformable lock interiors | Reference density preserved |
| 14 | Build the integrated Chiang lookup | Furnace and angular accuracy gates |
| 15 | Implement deterministic segment binning and local K4 resolve | Correct fractional coverage |
| 16 | Implement deep opacity shadows | No distance-through-air absorption |
| 17 | Pack the face atlas and bake static microstructure | Actor within 2.65 ms budget |
| 18 | Integrate the 20-pass schedule | Maximum eight storage buffers |
| 19 | Profile and tune the fixed geometry budgets | Exclusive p95 below 10 ms |
| 20 | Build a second human identity and rebuild the Orc groom | Demonstrate genuine generalization |

## P2 — Push toward unmistakable AAA

1. Add 64³ density-based dual scattering.
2. Add dynamic guide deformation and head-motion response.
3. Introduce anatomically driven expression folds and lip thickness preservation.
4. Improve corneal geometry, tear-meniscus continuity and eye refraction.
5. Add real scan-derived skin detail with editable biological parameters.
6. Improve gingiva, enamel layering, tooth translucency and oral moisture.
7. Add temporal reconstruction for the finest fibers.
8. Build an offline deterministic hair reference integrator for selected validation crops.
9. Validate across multiple identities, grooming styles, ages, lighting rigs and motion sequences.

---

# 10. Recommended library organization

Keep the public surface small.

```text
stdlib/
  groom/
    curve.wgsl
    bind.wgsl
    guides.wgsl
    locks.wgsl
    visibility.wgsl
    shadow.wgsl
    groom.loft

  materials/
    hair_marschner.wgsl
    hair_integrated.wgsl
    hair_dual_scattering.wgsl
    dermis.wgsl

tools/loft-verify/
  groom/
    import_curves.py
    bake_guides.py
    verify_geometry.py
    verify_scattering.py
    verify_coverage.py
    analyze_timestamps.py
```

GNM-specific attachment data, Orc-specific styling, hair palettes, contact recipes and facial anatomy remain in the authored character library.

The generic groom library needs to understand guides, surface binding, fiber transport, optical depth and visibility. It has no reason to know what an Orc is.

---

# Final architectural decision

I would explicitly reject four tempting next steps.

- Increasing the current renderer to 100,000 physical strands.
- Replacing the two hair draws with a global K8 buffer.
- Adding Zinke scattering before repairing hair visibility.
- Continuing to tune skin parameters against the current mismatched facial rig.

All four would consume substantial engineering effort while preserving major underlying defects.

The most valuable next sprint is to establish one mechanically correct, artistically convincing human hero, with a matching facial pose and a genuinely authored multi-scale groom.

**The critical insight is that Loft already has enough individual-fiber physics to move forward. It lacks the representation, visibility, asset organization and verification necessary to turn that physics into convincing hair.**

The proposed architecture addresses those deficiencies while preserving Loft's generic runner and deterministic authored rendering model.

The 9.48 ms budget is an engineering target, with the tiled resolve and face-shading allocations carrying the greatest performance uncertainty. No new GPU measurements or repository modifications were made during this review.
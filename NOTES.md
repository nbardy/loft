# Basalt and obsidian fissures

## 2026-12-04 04:59 UTC · A volumetric crust around the existing quarry fractures

**Hypothesis.** Keep the fitted Monolith, head sculpt, quarter camera and studio exposure. The eye pair is the focal point, with the forehead and shoulders carrying the new texture. The value groups are near-black gaps and quiet glass, blue-gray basalt and floor, and small cold softbox returns with amber eyes. Leave broad shadow-facing lands and the studio background quiet. Light should rake cavity slopes and break into narrow reflections where the crust has opened. The existing block gives the pitting and pinched apertures a known visual target. Vesicles in the [USGS basalt specimen](https://www.usgs.gov/media/images/vesicular-basalt-top-view) overlap in irregular sizes and leave quiet interstitial groundmass. The [Panum Crater photograph](https://www.usgs.gov/media/images/panum-crater-tuffisite) gives a model for angular fragments packed inside a fault.

Use a second, metre-calibrated population of vesicles next to the existing 0.6–2.36 mm pores. Two staggered 3D fields cover 15–27 mm and 29–45 mm in diameter and cut to 1.7–5.0 mm at their centers. Their compact, differentiable bowls give continuous height and slope at cell exits. The slope trace lost through minification can be integrated from the same quartic profile. At the 1,400-pixel portrait center, the nominal pitch is about 3.6 mm/px, so 15–45 mm should span roughly 4–12 pixels before foreshortening. The 2.5× face is a native 560 px crop. Predict visible little bowls on the shoulder and forearm, with greater slope separation on the face, and no new deformation of the silhouette.

Keep the current 3D fracture centers and per-rock frames. Younger daughters contract into 1–4 mm quenched veins. Tensile stems and older shear banks expose stepped rinds with two slope breaks. The quarry root carries a wider collar of angular fragments and glass between them. A low-amplitude folded front in the open glass should give pinched, discontinuous softbox returns. Predict all three types in an anchored cause plate and zero non-finite HDR pixels. The existing donors remain shared across the 66 stones. Each crust lookup uses at most two bounded cell evaluations, with a filtered early exit when unresolved.

**Alternatives considered.** Enlarging only the v1.2 micro texture would erase small pores at block distance. A normal-dependent projection could split seams across bevels. Generic Voronoi borders would outline quiet land, and moving fracture centers would confound the matched comparison and downstream eye-seam study. Relief is authored in the BSDF height and its analytic slope so the analytic geometry, contacts and exact silhouettes can still be compared.

**Baseline.** Use the v1.2 material implementation at `7d5cc9f4`, the commit integrated as v1.2 in `82f673f7`. The older `pair/continuum-obsidian-v12` tag predates that material implementation. Re-render the frozen source with the same camera, seed, exposure, sample count and specimen layout as the study.

**Observed result.** The first Metal portrait makes the basalt read porous across the forearms, temples and brow at 720 px. The face still reads at 25%. Under the specimen key the pores look too circular and evenly distributed, especially on the block face. The 96 mm slab exposes a hard internal highlight boundary, and the shoulder reflection breaks into broad white marks. The cause plate identifies 3,754 quenched, 12,692 hackly and 42,581 breccia pixels in the 480 mm field. The frozen v1.2 control shows much smoother arms and smaller block pores. The initial masks and beauty frames are retained as the first attempt.

## 2026-12-04 05:04 UTC · Give the crust quiet land and keep the glass optical

**Hypothesis.** Flatten the vesicle sections along two oblique directions, soften their slopes, and grade porosity slowly across the crust. The 15–45 mm long diameters stay in place. Use the ellipsoid Jacobian in the slope and its projected covariance to retain the same depth-to-roughness handoff. The pore count should still read clearly at 720 px, with less round-dot regularity at 2.5× and open lands between groups. Hold the fine cube pore layer. Keep the fracture donor's variable plate in the crust and make its glass contribution stable across intersecting seam candidates. Lower the broad specular fold, preserving a smaller smooth curl near the opening.

**Alternatives considered.** Adding pigment spots would deepen the dots from the first pass. Darkening the whole lamp or changing the camera would compromise the comparison. Removing the large pores entirely would return the forearm to v1.2's soft wax surface.

**Observed result.** At native 1,400 px the second pass reads as pitted basalt on the knuckle, brow, cheek and left shoulder. The eyes remain the light accents. The face crop has quieter smoother lands between the oblique groups, and the 96 mm glass no longer has the large diagonal division from the first pass. The beveled block shows the narrow quenched seam across the front and a subtler flare of pits than the first pass. The sphere and anchored slab make the stepped rind and fragmented collar easier to distinguish. Camera, pose, key and exposure match both columns.

## 2026-12-04 05:08 UTC · Close the clast support and verify the selected finish

**Hypothesis.** The thinnest weight of the angular clast field must exceed 0.33/(0.5−0.115) = 0.8572. Raising the Y coefficient from .85 to .91 leaves a 22 mm/m margin in normalized cell coordinates before a cell edge, where both mask and derivative are zero. This should produce no visible difference at hero scale. The diagnostic builds check all three fracture classes through a 480 mm wall map and compare fixed 12 mm to 10 m windows and independent seeds. Predict no clipped crop edges and no non-finite HDR pixels.

**Alternatives considered.** Turning up secondary edge glints made the bulbous first-round white marks. Keep the selected balance of dark glass and crust and test the material at resolving pitches.

**Observed result.** Pending the archived render.

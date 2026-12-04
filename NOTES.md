# Study 04 · Molten eyes and fracture growth

## 2026-12-04 05:18 UTC — Socket-rooted fracture history

**Hypothesis / direction.** Treat the eyes as the focal point. Keep the background and outer obsidian in the dark value group, use the studio cards to describe the brow and shoulder planes in the middle group, and reserve the light group for the sockets. Aim for at least 40% quiet area. The near-black glass should carry sparse reflected orange, and each melt seam should read as a fine incandescent cut with a darker quenched shoulder.

Author two socket-rooted cooling cracks per eye as part of the Continuum Obsidian face history. Reuse the material's signed fracture distance, polish gradient and roughness evaluation, and pin this particular fracture family to the sculpt. A branch inherits its parent's arrival distance at takeoff. Progress advances 0, 0.119, 0.238, 0.356 and 0.475 m of strike at the five samples. The first sample should show both molten sockets and zero emitting fractures. By 0.25, both sockets should have a visible attached run. The later samples should expose progressively longer branches above and below the eye line. These distances are in the material chart along strike, an approximation to surface arclength on the sculpt.

The inherited three-vertex integrator should sample the eyes and cracks at every hit through its GGX and diffuse continuations. Expect a positive specular return on dark head pixels separated from primary emission. Capture a pre-display finite audit, and isolate primary fissures, primary eyes and secondary specular lava return in a separate raw diagnostic. Anticipate zero invalid pixels. At 32 spp the study executes four camera strata and up to two continuation bounces per sample.

**Alternatives considered.** Reject a Euclidean eye-distance sweep over the full seeded fracture field. It can switch on an unrelated crack across intact rock. A baked shortest-path graph could flood arbitrary unrooted histories but adds a surface discretization and would need to rebake when the head or seed changes. A socket-rooted material history gives an explicit graph and preserves the independent mineral field on the rest of the golem. Keep the canonical sculpt, 2.5× camera crop and HDR rig for direct review.

**Observed result after rendering.** The 12-spp plate showed gold pools in both sockets at zero, fine attached lines from both at 0.25, and finer forks stretching into the left brow and cheek by 0.75. The right orbital rim partly hides its cheek branch from the reference camera. The seam channel counted 0 / 82 / 185 / 337 / 363 pixels in the 200 px crops, and the isolated specular channel showed a tight return along both socket lips. The inherited cool studio-card reflections carry the 3D form, but compete with the eyes in grayscale. The orange crests read smaller than intended. The preview did not test native HDR finiteness. Archived under `attempt_01/`.


## 2026-12-04 05:22 UTC — Hotter pool crests and source-isolated verification

**Hypothesis / direction.** Keep the 2.5× camera, lighting and successful fracture silhouette. Make hot areas in the eyes slightly wider and raise their maximum by roughly 95 K. The peak red Planck sample should rise about 1.9× for 1800 → 1895 K while the dark floating crust holds its value. Give the two pools independent convection phases and lower the age term at the seam tips so the sockets retain the brightest accents. At the same camera position one orbit later, a majority of the resolved emitting eye pixels should change in the raw eye channel. At peak growth, measure a specular return from the fracture material itself on head pixels without primary emission.

**Alternatives considered.** Keep the inherited studio-card positions, apertures and intensity as visual references. Abandon the idea of grading down the cool highlights after transport or moving the camera to expose more of the far cheek. Both would change the comparison with the standard Monolith close-up.

**Observed result after rendering.** The 32-spp plate shows broken yellow-white crests across both pools and subdued red-orange at the outer cracks. Both roots are visible at 0.25. By 0.50 the prominent near cheek seam clears the lower lid. At 0.75 it forks down the cheek, and by 1.0 the remaining visible tips extend and cool. The last increment is subtle in the reference crop. The far cheek stays partly occluded and the brightest neutral card patches still compete in grayscale. I reviewed both WebP plates, the final 500 px tiles, the 25% grayscale thumbnail and the fissure-only reflection overlay.

The fissure-only overlay picked up warm light on the brow and the planes immediately below both sockets, with 591 resolved reflected pixels above threshold outside the directly emissive mask at peak. The reflected light is concentrated around the sockets with sparse hits further across the face. Direct seam support grew 0 / 375 / 827 / 1,357 / 1,407 pixels in the five matched crops. At fixed progress and the same camera position eight seconds later, 1,351 of 1,523 eye pixels changed by more than two sRGB codes. All 7,812,500 native HDR pixels across the five beauty frames passed the pre-display finite audit.

The final look is a 7/10 study. The hot openings against darker moving crust and the way narrow seams taper into the surrounding glass match the Kīlauea reference qualitatively. The golem has shorter, straighter branching and brighter central crests at its stylized exposure. [USGS aerial photograph of the active Kīlauea lava lake](https://www.usgs.gov/media/images/active-lava-lake-summit-kilauea-volcano)


## Reproduction and scope

The main scene now defaults to Continuum Obsidian, material preset 6. The live `lava_progress` control sets travel independently of the convection clock. The fracture coordinate is projected strike distance in the head's rest frame. The Planck model uses the three-wavelength RGB approximation inherited from the North Shore flame.

The final render used an Apple M4 Metal adapter with a shared `agent-build` burst allocation at 45%. It used 32 samples per pixel, four camera strata, and up to two continuation bounces. Native frames were 1250×1250 and yielded 500×500 tiles from the canonical UV crop at 7.31 s. The nearest-rank p95 across five beauty GPU timestamps was 3151 ms under contention. This timing is capture metadata.

```sh
agent-build --gpu-burst --gpu-util 45 --cpu 15 --max-minutes 5 "capture lava study" --max-wait 10 -- \
  uv run --script scenes/monolith_golem/capture_lava.py /path/to/archive/renders
```

The prebuilt `loft check` passed for the edited main scene, the Granite and Bark callers, and the Obsidian specimen. The branch diff for `crates/` is empty. The capture was made from `8e400a3e`. The later capture-script cleanup was checked against the archived lossless images and reproduced every saved count.

Both grammar recognizers accepted the four checked scenes. The grammar command then failed the existing author-card check because the base and study both have an identical 1,400-token `AGENT_CARD.md`, and the check requires fewer than 1,400. The repository-wide static run passed dependency, pin and corpus checks, then exceeded the shared light-slot limit during the all-file grammar sweep.

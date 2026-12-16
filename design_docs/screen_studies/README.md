# Two subjects, one field renderer

**[Serenity in Loft](serenity-loft.html)** includes the 48 fps film and 66 live views of the same ship in one offline file. Open it in Chrome with WebGPU. Start at [Wash’s dinosaurs](serenity-loft.html?view=Wash&time=10.25), [the pilot’s seat](serenity-loft.html?view=Pilot&time=10.25) or [the orbital pass](serenity-loft.html?view=Flight&time=10.25). Choose **All views** to move between them.

[Full-resolution stills](serenity-closeups/index.html) · [How the lighting works](../../scenes/orbital_burn/fitted-lighting.md) · [Flight study and bake instructions](../../scenes/orbital_burn/README.md)

Earlier studies · [Cockpit and hull](index.html#flightdeck) · [WebGL dashboard](serenity-orbit.html?view=Wash) · [Serenity Ultra](serenity-ultra.html) · [Swarm lab](serenity-ultra.html#swarm) · [Original Orbital Burn](orbital.html)

**See the [new cinema studies](CINEMA.md) for both ships and the revised portrait.** [Open the comparison gallery locally](index.html). The images and notes below record the first study at `00e57e28`. The scene paths now lead to the revised models. Running the original graphs on this revision uses the new defaults and lighting.

[Art brief](BRIEF.md) · [Reference sources](REFERENCES.md) · [Study graph](studies.json) · [Shared schedule](../../stdlib/render/field_study.loft)

![Uruk-hai portrait](uruk.webp)

![Serenity over a planet](serenity.webp)

These are procedural 3D studies made for stills. The images contain no sampled movie frames, reference textures, imported meshes or painted corrections. The two fields are independent. They share the camera, marcher, surface lighting and display pipeline. The strongest gains came from changes visible in an untextured side view or close crop.

## Repeat the comparisons

Run from the repository root with the lab builds of Loft and Loft Tools and with WebP support on PATH. See [Visual studies](../../docs/STUDIES.md) for setup.

```sh
target/lab/loft check scenes/uruk_hai/main.loft --offline
target/lab/loft check scenes/serenity/main.loft --offline
tools/gpu_lock.sh target/lab/loft-tools run design_docs/screen_studies/studies.json
tools/gpu_lock.sh target/lab/loft-tools run design_docs/screen_studies/stills.json
```

The first graph produces comparison sheets and a report under `out/screen_studies/verification/`. The second produces the finished shots under `out/screen_studies/stills/`. Change one input in a copy of the graph. Inspect at intended size, in a thumbnail and from a new angle. Reports contain per-view brightness statistics. Timing in these sessions includes contention and cannot establish a performance budget.

| Question | Study | What would change the next edit? |
| --- | --- | --- |
| Is it the scowl or the eye paint? | `brow.webp` changes only brow height in clay | If the eyelids disappear, lift the shelf before increasing the eye light. |
| Why does a cheek look plastic? | `face.webp` shows clay, color, normal, roughness and beauty | A highlight that tracks the paint outline suggests reflectance is driving the effect. Repeated bars in normals suggest a bad warp. |
| Did the hull lose its outline? | `profile.webp` keeps the geometry fixed through four views | Check pod spacing from the front and the rising neck in profile. A three-quarter view can hide both errors. |
| Is the ship too busy? | `panel.webp` compares detail off and on under two lights | Use large fields of continuous light to judge volume. The detail control scales small marks and relief. Major boundaries and overall finish stay visible. |

## The scout

[Scene](../../scenes/uruk_hai/main.loft) · [Sculpt](../../scenes/uruk_hai/form.wgsl) · [Surface](../../scenes/uruk_hai/finish.wgsl)

The [film portrait](https://www.imdb.com/title/tt0120737/characters/nm0538692/) anchors the expression. The [painted bust](https://www.pinterest.com/pin/the-lord-of-the-rings-lurtz-11-bust-new-pics--3870349672126511/) and [side view](https://www.etsy.com/listing/1791483895/lurtz-latex-maskuruk-hai-mask-lord-of) clarify the silhouette and the hairline. Replica proportions disagree, so use them for local evidence. This is an individual scout.

![Four earlier unpainted views](uruk-clay.webp)

1. The first scalar shape probes showed teeth outside the lips, smooth cones of hair and a collar cutting through the back of the head. Narrowing the arch, introducing separate clumps and limiting the collar rake to the front made the silhouette usable. The first Loft clay sheet above records the revised geometry.
2. The first finish had bright concentric eyes, a round mouth and rust as bright as the face. The eye sockets needed a sloping lid and less exposed iris. The teeth needed irregular roots, a gum line and a tongue. The second pass also darkened the iron, broke up the chalk and added wisps.
3. The crop exposed a missing incisor and corners where the lip doubled back. Rotating the tooth about its base had moved the crown into the neighboring cell. Centering the rotation on each tooth and limiting lip curvature near the corners addressed those faults. The hairline now changes direction above the temples.

![Matched Uruk-hai details through three passes](uruk-progress.webp)

## Serenity

[Scene](../../scenes/serenity/main.loft) · [Structure](../../scenes/serenity/form.wgsl) · [Finish](../../scenes/serenity/finish.wgsl)

Use the [plan](https://www.pinterest.com/pin/479914904042063160/) to set axes, then check against a [flight still](https://www.slashfilm.com/796008/the-star-wars-easter-egg-you-might-have-missed-in-firefly/), [QMx drive photos](https://modelermagic.com/quantum-mechanix-photos-of-the-firefly-serenity-model/) and [cockpit close-ups](https://geektyrant.com/news/astonishing-replica-model-of-serenity-from-firefly). On a 640-pixel-wide copy of the drawing I read about 460 pixels from nose to tail and 242 between turbine centers. At 100 pixels per model unit the target ratio is roughly 0.53. Nominal centers at ±1.214 and an envelope about 4.6 long give the same ratio. This is a proportional check, with perspective still present in the Loft views.

![Four earlier unpainted views of the transport](serenity-clay.webp)

1. The original nose was a wedge with an unbroken highlight. Split the windscreen from the chin, frame the panes, add shutters and inset the cheek. Keep a raised spine between the bridge and main body. Round the belly junction. Carry the cage, staves, skids and nacelle rings in geometry because each breaks the silhouette or casts a small shadow.
2. The first panel pass covered almost every plane at equal contrast. Reduce contrast on the large plates and group vents and fasteners on smaller service areas. Unwrap pods around their own axes. Use red bands and a few bright fittings to show scale. Thin the stars, shear the cloud pattern and let the engine radiance spread through the existing HDR bloom pyramid.
3. The front crop revealed that the canopy ran almost to the tip and a cheek light washed out its support. Shorten and lower the glazing, tighten the lamp and add radiator slats. Check a rear view before accepting the front.

![Matched Serenity details through three passes](serenity-progress.webp)

![Rear view of the drive](aft.webp)

For surface decisions I compared [Star Citizen’s Reclaimer](https://robertsspaceindustries.com/community-hub/post/the-aegis-reclaimer-xgfmsqryvbviz) for large dark masses punctuated by lights, [Nostromo](https://propstore.com/the-prop-store-collection/alien/alien-nostromo/) for deeply recessed mechanical detail, a [Razor Crest model](https://www.modellversium.de/galerie/10-space-scifi/18772-razor-crest-st-70-m-111-revell.html) for variations across adjacent metal parts and [Dune](https://www.inverse.com/entertainment/dune-blu-ray-special-features-sandworms) for the separation of a silhouette from bright atmosphere. Only the Firefly references set the ship’s shape.

## What changed in the library

The [field pass](../../stdlib/render/field_study.wgsl) is for small, hand-authored distance estimates with many custom regions. The original entry points supplied two local files. The [new entry points](CINEMA.md#reuse-the-renderer) add a third for the world. The only common material contract is `Coat(color, n, rough, metal, glow)` in linear light. The form returns a distance and an author-owned region number. The finish supplies `pigment(p, n, v, id, fp)` and `ground(rd, uv)`. The approximate pixel width `fp` is in model units at the hit.

```loft
schedule Main {
  field_study(eye_rig, center, light_rig, form_controls, "form.wgsl", "finish.wgsl")
  bloom_kawase(0.13)
}
```

- `eye_rig` returns yaw and elevation in radians, vertical extent at focus and camera distance. Positive Z is forward on the model. The camera starts on positive Z looking inward.
- `center` returns the focus point and radius of a bounding sphere about the **model origin**. Offsetting focus keeps the trace bound fixed.
- `light_rig` returns channel, key azimuth, samples and detail. Use integer channels 0 through 4 for beauty, clay, base color, shaded normal and roughness. Use one sample to work and four for the final still. The diagnostic pictures go through the same display pass. Read linear `ColorHdr` before bloom for numeric work.
- `form_controls` carries three scene-specific floats. Their meaning stays in the scene. The face exposes `nose_push`, `brow_lift` and `jaw_width`. The transport exposes `neck_rise`, `pod_offset` and `hull_width`. Large changes need a new fit check on adjoining parts.

The numerical building blocks are familiar ones. The pass uses sphere tracing, a four-point normal estimate, five ambient occlusion probes, a soft key shadow, approximate GGX highlights and an analytic sky reflection. It reuses [value noise](../../stdlib/noise/value3.wgsl) and the same [bloom pass](../../stdlib/render/bloom_kawase.loft) used by [realtime_aaa](../../stdlib/engines/realtime_aaa.loft). We added the field-to-HDR schedule, camera, surface contract and matched studies. No Rust scene dispatch or changes to existing engine schedules were needed.

## What the comparisons tell us

Read the crop strips left to right as the first color pass, second color pass and finished model at the original crop. The intermediate light sweep is separate. In the portrait, I chose a slightly low view between the full frontal fill and the darker side key. On the ship I raised the camera to separate the two pods. I kept a strong reflection on the front glazing. The rear view checks whether the glow still leaves the spacing of the staves visible.

The first tile in each working sheet kept yaw, elevation, frame height, light and sample count fixed across revisions. The display transform and lighting model changed together with the assets between passes 1 and 2. These numbers flag brightness drift. They cannot attribute an improvement to a single material edit.

| Matched view | First median / p95 luma | Second | Final | Final near-black pixels |
| --- | --- | --- | --- | --- |
| Face, 408 × 472 | 0.345 / 0.722 | 0.208 / 0.557 | 0.239 / 0.620 | 3.06% |
| Hull, 600 × 338 | 0.106 / 0.604 | 0.102 / 0.463 | 0.098 / 0.455 | 3.01% |

The final portrait has 0.00% blown white pixels. The front ship shot has 0.04%, concentrated in the glint. The rear reaches 0.94% with the engine visible. The small grayscale check preserved eye and tooth contrast and both engine silhouettes. Metrics are Loft Tools display-image statistics. No frozen gate pictures were changed.

## Limits and next work

1. **Hair and face.** At full size the locks still behave like solid ropes. The brows and nostrils are unusually smooth and the chalk can read as a mask. Compare tapered strand bundles and directional highlights against the current clumps under backlight. Keep the paint, tooth spacing and lid landmarks in the character file. Test the same hair treatment on a second head before promoting it.
2. **Glass and hull.** The windscreen is opaque and lacks interior parallax. Some repeated plates and fittings make the ship look like a miniature. Try recessed frames, two depths of cabin geometry and decals tied to service access. Test panel spacing on an unrelated hard surface before sharing the cylindrical and planar masks. The planet is composed for the shot in screen space. It would slide relative to the sky during camera motion.
3. **Lighting and diagnostics.** The rim is unshadowed, the environment is analytic and the skin has a small warm fill. There is no simulated tissue transport or engine illumination of neighboring parts. Compare a common environment and one local emitter in both scenes. A raw, pre-display channel sheet would make normals and roughness quantitatively comparable.
4. **Cost.** A sample can visit the field 242 times on the primary ray, four times for the normal, five for occlusion and 46 for shadow. That is at most 297 field evaluations per sample or 1,188 at four samples, before shading and bloom. Distances here are visual estimates. Domain warps and repeated cells can miss thin pieces. They carry no conservative distance certificate.
5. **Game follow-up.** Keep the authored field as a reference. Compare a baked mesh with normal and material maps at matched cameras in `RasterPbr`. For deforming surfaces try a local field only where the silhouette changes. To use `realtime_aaa` directly, supply its guide, surface, direct and motion buffers, including previous-frame positions. A color-only still cannot provide temporal history. Compare details during motion and measure p95 in an exclusive run at the target resolution before making any frame-rate claim.

The small shared pass is justified by two different subjects. These trials do not justify a new general renderer, a compiler change or a performance claim. The open question for a third subject is how much of the material work survives a change of scale.

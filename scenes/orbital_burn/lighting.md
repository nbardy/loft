# Serenity under inspection

For the current fitted mesh on WebGPU see [the Loft lighting notes](fitted-lighting.md) and [the live camera study](../../design_docs/screen_studies/serenity-loft.html). The WebGL sections below describe the earlier control renders.

Follow the raised spine from the pilot’s glass to the engine collar. Give the high shoulder the strongest sweep of light.
In orbit, tip the camera across the dorsal plates so the two pods separate in depth.
Let the near pod cross the limb. Leave the nose clear of the brightest cloud bank.
In the hangar, one long ceiling light should travel across several connected plates as the camera turns.
A red maintenance light catches their lower edges. Blue light from the bay doors fills the recesses.
Keep three value groups. Machinery sits in shadow, painted plates hold the middle values and narrow reflections reach white.
Leave the upper wall and the apron quiet. Together they should cover at least two fifths of the frame.
Work with gunmetal, weathered titanium, oxide, cold glass, warm brass and the blue of the reflected sky.
Let long paint edges survive a thumbnail. Reserve individual screws, inspection marks and scratches for a closer look.
Keep the weathered and nickel treatments on the same set of hinges, panels and glass.

## Fitted flight

[Play the bank](../../design_docs/screen_studies/serenity-ultra.html#orbit) · [Compare the decoded frames](../../design_docs/screen_studies/index.html#flight) · [Inspect Rex](../../design_docs/screen_studies/serenity-orbit.html?view=Rex)

The [fitting list](orbit.cjs) supplies one mesh to the orbit viewer, the hangar and the [moving camera](fitted.js). The orbit and film views also share the material shader. A still freezes the pressure and sun. In flight the seeded drive moves eight arms, the sun depth map follows the new pose and the indirect light blends the two nearest of four baked poses. This approximates changing indirect light. It does not trace new bounce paths on every frame.

The chamber draws the first four seconds directly at delivery size. During the reveal the camera sees the mesh through that layer. [Sixteen regions](coals.js) accumulate the light of the hot gas in two rings. Each light follows the energy-weighted center of its sector so ranking changes cannot swap the entire source list. The film still draws individual glowing motes on their own side of the glass. The pressure wave and wake use the original timed composite.

Two offset evaluations of the hull resolve four coverage samples apiece. Average the two linear HDR results before glare and the display transform. This spends the extra shading work on the ship portion of the shot. It is eight coverage positions, with two material evaluations per fully covered pixel. The [verification](../../tools/loft-verify/serenity-fitted.cjs) checks geometry counts in both views, hardware multisampling and the selected render mode. It saves weathered and chrome stills, the transition and the toy material passes.

The [dashboard figures](miniatures.js) have modelled eyelids, mouths, claws and flank shields. [Their finish](instruments.glsl) ties paint and the mould seam to the figure. The normal detail fades with the pixel footprint and unresolved scales widen the reflection. Compare the broad sheen of the neck with the harder highlights on the eyes.

## Field film beta

[Compare the frames](../../design_docs/screen_studies/index.html#field-film) · [Render this shot](../../design_docs/screen_studies/serenity-field-film.html#orbit) · [Design another finish](../../docs/PROCEDURAL_FINISHES.md)

[The beta](beta.loft) runs as an authored Loft schedule. [field_film](../../stdlib/engines/field_film.loft) builds the wear table, calls a shot with the table and five matching shader modules, then presents linear HDR. The shot must provide a bounded field returning distance and a nonzero region at real surfaces, a camera and shutter, film callbacks, material and environment hooks, plus any extra tables. The [original scene](main.loft) shares the bounded walk and retains ten passes. The beta has twelve. Both compile with the same runner.

[The rig](rig.wgsl) flags the broad front light, moves more energy to a cool strip along the shoulder and a smaller warm return near the drive, and scales the cached diffuse correction consistently. These are art-directed light sources in hull space. `strips=0` restores the old lighting balance. Set `wear=0` as well for the control. A direct comparison between original and full therefore includes relighting. Compare **shadows off** to **direct strips** to isolate visibility, then **direct strips** to **full** to isolate the reflected contribution.

[Transport](../../stdlib/render/field_transport.wgsl) projects each rectangular cell onto the GGX half-vector plane, including both axes in the lobe width. Shadow rays use longitudinal midpoints, two in lookdev or four in film, halved on the reflected surface. They stop at the source or scene boundary. An unresolved 48-step segment counts as blocked. At a glossy hit the shader can light the first reflected piece of geometry, combining both roughnesses in fourth powers. This approximates finite lights with a single specular bounce. It does not integrate visibility across the full source width or solve unrestricted indirect transport.

### Measurements

Chrome on Apple Metal, shared GPU burst. The 432 × 188 fixed single-sample exposure at 10.25 s used the same field and camera for every treatment. Changes count pixels with at least one different display byte before WebP compression. Energy sums pre-bloom linear luminance over the whole frame, sky included. These values check contribution and direction. They are not quality scores or timing results.

| Change from preceding treatment | Pixels changed | Summed luminance |
| --- | ---: | ---: |
| Original lighting, no added wear | — | 16,785.50 |
| Pits and scores | 12,962 | 16,704.23 |
| New rig, clear paths | 37,591 | 13,822.59 |
| Trace direct visibility | 14,545 | 13,748.60 |
| Light the reflected hit | 3,343 | 13,753.86 |

The final single-sample fragment and compute sums agreed. GPU and JavaScript coating tables differed by one unit at 60 of 1,398,100 bytes. The final 1×1 means matched. The comparison plates use four fixed samples at 7.75 s and 10.25 s. A separate odd-sized test checked caps of four across different tile boundaries at frames 58, 110, 247 and 315. The counts, display bytes and energy sums matched. Four-sample fragment submissions caused a Metal hang in testing. The beta player now submits at most a pair per compute dispatch for multisample exposures. The native schedule remains a fragment draw.

The [fitted hangar](hangar.js) uses WebGL 2, twelve sets of hardware and its own parked-pose transfer bake. The moving field has no per-triangle blank charts or depth pass to gather a lens from. It uses rest-space scoring, a cone footprint and direct visibility through its field. The [finish study](../../scenes/finish_study/main.loft) exposes the additional formed-edge and grain controls for surfaces where those physical chart measurements are available.

## Exterior close-ups

[Drag between the two builds](../../design_docs/screen_studies/index.html#exterior) or [orbit the shuttle](../../design_docs/screen_studies/serenity-orbit.html?view=Shuttle). Move **Sun** slowly and compare the fastener heads with the scratched plate underneath. Then switch to **Normals** and **Roughness**. A scratch should move the reflection as it crosses the light. At a distance the same patch should broaden the reflection without turning into isolated white pixels.

### What belongs to the ship

Four supplied renders set the targets. The three-quarter view suggested the lamp over the name, the overhead view the broken reflection on the pods, the dorsal detail the return around the inspection lid, and the drive macro the contrast between scored metal and a smooth rivet. The surfaces are procedural. No reference pixels are in the model.

- [Radiators](radiator.js) follow the bend of each housing. The lip, seal, handles and recessed sockets have profiles that catch the sun at different angles.
- [Compressor bells](nacelle.js) have separate intake rings, retaining bands and rows of studs. The [flank](flank.js) carries the collector frame, outlet and shuttle straps. The glass gets a quieter pattern than the painted metal.
- [Registry](registry.js) places the lettering on each sloping cheek. The letters reflect light. **Cabin** powers the lamp under its hood.
- [Low orbit](limb.glsl) locates pools of light on the planet from the camera ray. Cloud cover dims them. Rough reflections use a city average.

The live WebGL 2 viewer holds the drive at 10.26 s. It now draws 263,042 vertices and 331,442 triangles, up from 196,803 and 233,670 at `a6b72a1f`. The inspection fittings enter the existing two-bounce transfer bake. The movie and live hangar still use their previous mesh and lighting.

### What belongs in Loft

**Coating.** The [tile generator](../../stdlib/materials/weathered_coat.js) stores two signed slopes, mean squared slope and exposed area. It reduces all four channels in float before packing each mip into linear RGBA8. Bind the texture returned by `uploadWear(gl, 307)` to `wearMap` with repeat wrapping. Include [the shader](../../stdlib/materials/weathered_coat.glsl) after [rolled alloy](../../stdlib/materials/rolled_alloy.glsl).

```glsl
Alloy a = rolledAlloy(P, gn, color, finish, chart, polished, visibility);
wearCoat(a, P, gn, chart, 0.55);
```

Use object position and the unit geometric normal. This example assumes a large panel spans about one object unit. Use a zero chart for seamless stock or ±1 at fabricated edges. Call before any nonuniform discard so texture derivatives are available. Add scoring after wear. The extra tile costs 1,398,100 bytes including ten mips and three filtered lookups per fragment. Where slopes disappear below a pixel, the difference between mean squared slope and squared mean slope feeds the GGX width. Compare [three strengths](../../design_docs/screen_studies/cinema/serenity-skin-wear.webp) under the same lighting.

**Strip light.** [GLSL](../../stdlib/materials/metal_light.glsl) exposes `metalStrip`. In a Loft schedule import [`ggx_strip_dv`](../../stdlib/materials/bsdf.loft) and pass unit eye, light and long-axis directions in the tangent frame. The last argument is the pair of angular half extents in radians. This returns distribution times visibility. Apply Fresnel, incident cosine and incident light separately. [Two spheres](../../design_docs/screen_studies/cinema/serenity-skin-strip.webp) show how stretching one source changes the highlight. The calculation widens the anisotropic distribution along one axis and normalizes by its determinant. It approximates the source with one evaluation. The projected strips in this scene use baked accessibility and reactor power. They do not trace occlusion to each point on an emitter.

**Shadows.** [The viewer](orbit.js) keeps the full 2048² sun map and adds a second depth map for close subjects. The crop spans 1.36 or 0.68 hull units, giving four or eight times the linear density of the wide view. It snaps to light texels, blends back to the wide map near its edge and redraws on a changed crop or sun. This costs one more 2048² depth texture and an extra depth draw on a cache miss.

For another renderer, start with the material and light functions. A useful next step for the shared raster schedule is to accept the same coating moments and choose the shadow crop from the subject bounds. Accurate occlusion of a long source would then need a visibility estimate over its length. The browser coating, focus crop and added hardware are still specific to this path. A separate engine would duplicate the existing camera, transfer and presentation work.

### Reproduce the inspection

Run the following from the repository root with Chrome, Playwright and the Loft CLI available. The exterior study accepts an optional path to the earlier standalone HTML if the checkpoint is unavailable locally.

```sh
node tools/loft-verify/serenity-stock.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 --max-minutes 5 "Exterior study" bash -ec '
  node scenes/orbital_burn/orbit.cjs
  node tools/loft-verify/serenity-exterior.cjs
  node tools/loft-verify/serenity-stock-study.cjs
  loft render scenes/smoke_strip_light.loft --size 1024x512 --out out/exterior-study/strip.png
  loft render scenes/smoke_strip_light.loft --live span=0.035 --size 1024x512 --out out/exterior-study/circle.png'
```

The [comparison](../../tools/loft-verify/serenity-exterior.cjs) writes its poses and linear HDR measurements under `out/exterior-study/`. Both builds use the same camera, focus, sun, finish, exposure and four coverage samples at 1600 × 1000. For the two wide comparisons, use the files ending in `-high.webp` against the earlier frames. The low-orbit city views are separate compositions. On Apple M4 with Chrome and ANGLE Metal, the seven close-up focal distances were within 0.0006 hull units of the center hit. The largest material discontinuity measured across projection ties was below 0.00006. With equal light extents the native test's halves matched pixel for pixel. Neither capture had magenta pixels, which flag a broken point-light limit or back-face leakage. These were shared-machine visual checks. No throughput comparison was made.

## Flight deck

### From the aisle to the toy shelf

[Wash](../../design_docs/screen_studies/serenity-orbit.html?view=Wash) looks aft from inside the windscreen. The curved ledge sits above the [flight instruments](flightdeck.js), with a straight bearing surface at y = 0.390 so all three [moulded animals](miniatures.js) have somewhere to stand. The long neck and tyrannosaur meet at eye level. Look past them to the [pressure door](bulkhead.js). From [Deck](../../design_docs/screen_studies/serenity-orbit.html?view=Deck) you can follow the [rails and lamp cables](dashboard.js) down to each side desk and read the placards on the [seat backs](chair.js). See the [two reference angles](references.md#console-and-toy-shelf).

The miniature feet are smaller than the 0.00266 hull units covered by one texel of the exterior sun map. Inside the cabin, the local 2048² map covers 0.68 units across the room. The wide map covers 5.44 across the hull. That gives 0.000332 units per texel. The shadow bias shrinks in proportion. The light still draws the whole ship and retains the full depth interval. The crop stays fixed when the camera turns. Changing between the two regions or moving **Sun** refreshes the map. The pane light is a finite source approximation and remains active when **Cabin** goes dark.

At the flight deck checkpoint, the inspection mesh had 196,803 vertices and 233,670 triangles. The mesh preview and original hangar at that checkpoint used 72,795 vertices. These figures include the transparent surfaces.

[Open the five views](../../design_docs/screen_studies/index.html#wash). The [bridge check](../../tools/loft-verify/serenity-bridge.cjs) ran under shared load on Apple M4 in Chrome with ANGLE Metal, four coverage samples and a 1440 × 900 viewport. In Pilot, turning the cabin lights on raised 853,412 of 1,197,507 sampled surface pixels by more than 0.001 linear luminance. This checks the response of non-emissive surfaces. The framing and visible surfaces changed since the first study, so the pixel counts do not measure an improvement in brightness. The focus rays hit the face of the blue tube through the canopy and the raised vinyl of the green dinosaur in Wash.

### Prior flight deck at `3c558baa`

[Canopy before and after](../../design_docs/screen_studies/index.html#flightdeck) · [Pilot](../../design_docs/screen_studies/serenity-orbit.html?view=Pilot) · [Mechanical gauges](../../design_docs/screen_studies/serenity-orbit.html?view=Gauges) · [Set photographs](references.md#flight-deck)

At the same sun angle, the earlier bridge shows two sets of flat bars. In the new view, follow the return from each curved tube up the edge of the center console. Move **Cabin** to zero. The lamp reflection on the yoke and the colored edges under the central brace fade with the screens. The planet stays lit. Try clicking the display under the glass in **Canopy**.

- The [flight deck](flightdeck.js), [outer fittings](visor.js) and [service hardware](service.js) share the same mesh, sun depth map and two-bounce bake as **Rivets**. The live viewer adds 53,106 vertices and 68,788 triangles over the collar study. All 152,036 normals had unit length within 0.0001 and none of the 179,206 triangles collapsed. That study predated the integration into the film and hangar.
- The [instrument shader](instruments.glsl) maps the graphics to each tube. The artificial horizon takes its roll from the projected planet direction. The scope contacts and dial readings illustrate the frozen pose. The local lights approximate the shades and screens with finite discs. They shade the metal directly. Their return uses surface orientation, distance, angular size and contact occlusion. Moving the dimmer does not rebake indirect light or trace a path from every indicator.
- Camera depth is `A − B / distance`. For near and far planes `n` and `f`, `A = f / (f − n)` and `B = n A`. The depth comparison, contact pass, focusing ray and aperture use the same near plane. Pilot uses 0.0035 and its central ray hits the dashboard at 0.13679, inside the former 0.25 cutoff. The windshield contributes reflection and transmission to the color pass. It is absent from the focus buffer, picking and the transfer blockers. The reactor glass still has its own focus surface.
- The [new material samples](../../design_docs/screen_studies/cinema/serenity-bridge-stock.webp) use the existing WebGL 2 stock interface. Pass `BLACKENED` for coated housings, `NICKEL` for exposed trim, `LEATHER` for bolsters and `RUBBER` for grips and gaskets. The latter two sample a third 256² layer with pressed grain. Each mip stores mean slopes and transfers the unresolved variance into roughness. The extra RGBA8 layer costs 349,524 bytes including mips. The WebGPU flight still packs the two original Continuum donors.

### Check the light at the earlier checkpoint

On Apple M4 in Chrome with ANGLE Metal and four coverage samples, the cabin dimmer raised 769,705 of 1,094,666 sampled surface pixels by more than 0.001 linear luminance in **Pilot**. The mask excludes the sky, emitters, and a one-pixel border around them using the roughness pass. The comparison uses 1440 × 900 HDR buffers before lens blur or glare. This checks that nearby surfaces respond, without claiming a physical calibration. The captures ran under shared load.

To check how much the rest of the hull moved visually, compare lossless canvas captures at 1440 × 900 against the same cameras at `288fed47`. The mean absolute change across the three 8-bit RGB channels was 1.01 levels in **Rivets**, 0.81 in **Aft**, 6.45 in **Bridge** and 17.37 in **Canopy**. A larger number only means more pixels changed or the differences were larger.

Build the [viewer](README.md#relight-the-hull-in-orbit) first. With Chrome and Playwright installed, run from the checkout root.

```sh
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-bridge.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-stock-study.cjs
```

The [bridge check](../../tools/loft-verify/serenity-bridge.cjs) saves the cockpit and service cameras, a dark cabin and four matched exterior views from `288fed47` in `out/bridge-study/`. The previous near plane clipped the interior views, so the gallery only compares exterior cameras across versions. The studio check saves both stock sheets under `out/orbit-study/`.

## Close inspection

[Open the collar](../../design_docs/screen_studies/serenity-orbit.html?view=Collar) · [Compare against the previous orbit viewer](../../design_docs/screen_studies/index.html#macro) · [Open the lens study](../../design_docs/screen_studies/cinema/serenity-macro-sheet.webp)

The test is whether the steel still reads as metal when one rivet fills the frame. Set the aperture to zero and move the sun. The groove should stay put as a bright edge passes across it. Switch off the reactor to separate reflected fire from copper pigment. Compare the first two columns below to judge what the lens hides.

![Three views with a closed aperture, an open aperture and one change to the light or finish](../../design_docs/screen_studies/cinema/serenity-macro-sheet.webp)

- **Shape.** The [casting and heat shields](collar.js) add 26,135 vertices and 43,480 triangles to the live viewer. The raised lands, domed heads, oil channel, pipe bends and folded nozzle edges have their own depth. One two-bounce transfer bake uses the actual open pose at 10.26 s. The flight and hangar retain 72,795 vertices and 66,938 triangles.
- **Metal.** The coarse stock used in the pullback had too few samples across a scratch. [Scoring](../../stdlib/materials/scoring.js) presses shallow dents and curved cuts into a seeded periodic height field. A chip dulls the floor and burnishes its raised lip. Each mip stores the mean slopes, their mean squared magnitude and a signed wear mask. The [material](../../stdlib/materials/scoring.glsl) converts unresolved slope variance into roughness. Two scales cover about 0.000203 and 0.000053 scene units per texel. Narrowing the view first allocates a 2048² RGBA16F pyramid, about 43 MiB. Wide shots skip these six texture reads per fragment.
- **Light.** The baked transfer accounts for large blockers. The [fragment shader](orbit.frag) approximates the bright vanes and nearby exhaust with finite sources fixed to the ship. Their reflections move with the eye. The central flame follows the reactor control while the smaller pods keep burning. These sources approximate reflected light and do not trace a separate path from every spark.
- **Focus.** A click intersects a ray with the posed triangles. The hit becomes the pivot and sets the focus plane. The [aperture pass](../../stdlib/post/aperture.glsl) projects a signed radius from inverse depth and gathers up to 32 neighbors in linear HDR. A closed aperture and the material views bypass it. A single depth layer cannot recover hidden surfaces. The clear windscreen now leaves that layer available to the instrument faces. The blur radius rolls off toward 2.2% of the picture height.

The 1440 × 900 collar study at `288fed47` ran on Apple M4 through Chrome’s ANGLE Metal backend with four coverage samples. The center-ray blur radii were 0.05 px for Collar, 0.10 px for Rivets and 0.04 px for Turbine. The 98,930 vertex normals had unit length and none of the 110,418 triangles had zero area. In the wide Aft view, 106,086 of 237,938 masked surface pixels gained more than 0.001 linear luminance with the reactor on. The light reaches the ship even at the original scale. These are image checks under shared load. No speed comparison was made.

### Reuse the close-up layers

After binding the rolled stock, select another texture unit, call `uploadScoring(gl)` and point `scoring` at it. Include `scoring.glsl` after `rolled_alloy.glsl`. Before lighting and any divergent branches, call `scoreAlloy(a, p, n, pigment, uv, strength, polish)` with the same object coordinates and pigment as the stock. Start with strength 1. The aperture pass is independent. Bind the camera depth texture to `lensDepth`, provide the bias and scale that turn a depth sample into a signed pixel radius in `coc`, then call `lensColor` before glare and tone mapping. See the [camera and bindings](orbit.js).

From the repository root, build the orbit viewer and run the [macro study](../../tools/loft-verify/serenity-macro.cjs) with Chrome and the repository's Playwright dependency available.

```sh
node scenes/orbital_burn/orbit.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-macro.cjs
```

The study reads the viewer from the `serenity-pbr-v1` tag. In a shallow checkout, pass the earlier HTML path as the last argument. It locks the camera, instant, exposure, finish and light controls for each 1440 × 900 pinhole comparison. The difference includes geometry, material, lighting and the pose bake. It checks native WebGL, finite HDR values, center focus and changes to the displayed pixels after each control. See `out/macro-study/` for the paired frames, diagnostic channels and portrait.

## Orbital light

[Turn the ship](../../design_docs/screen_studies/serenity-orbit.html) · [Drag across the comparison](../../design_docs/screen_studies/index.html#orbit) · [Full frame](../../design_docs/screen_studies/cinema/serenity-orbit-hero.webp) · [Studio samples](../../design_docs/screen_studies/cinema/serenity-orbit-stock.webp)

The original pullback study at `serenity-pbr-v1` used the reference as a lighting test. Could a cold highlight travel across chipped steel while the engine lights the aft bulkhead orange? Keep the original ship, hinge angles and drive at 10.26 seconds. Compare the procedural flight renderer and the live orbital viewer through the same lens. Both pictures use 832 × 520 source pixels. The flight is a center crop of its 1200 × 520 output. Neither picture passes through a video codec. This compares the complete looks, including a different sky, combustion model and lighting.

![Aft with the reactor lit and unlit, a close view through the glass, two other angles and material views](../../design_docs/screen_studies/cinema/serenity-orbit-sheet.webp)

In **Aft**, watch the rear wall below the engine as you lower **Reactor**. The side pods remain lit. Move **Sun** and follow the reflection across the pod. Then look at **Base color**, **Normals** and **Roughness** to separate paint loss, slope and gloss. **Light transfer** shows ambient access in red, direct sun visibility in green and the baked reactor coefficient in blue. The luminous chamber and emitters are black in the diagnostic views. The clear windscreen shows the surfaces behind it.

### What changed

- **Metal.** The flight evaluates much of the illumination at vertices. The orbital pass evaluates the brushed GGX reflection per pixel. The existing two sheets carry slopes, pigment variation and roughness through nine mip levels. At a distance unresolved scratches broaden the reflection. A surface chart adds wear, fastener recesses and a rolled lip to individual panels. Those details affect shading and leave the silhouette intact.
- **Light.** A 2048 × 2048 depth map tracks the sun. Sixteen camera-depth samples darken short joints. The shader evaluates direct sun, a broad sky fill, a reflected planetary horizon and the finite hot core. Two area lights approximate light returned by the lower arms. The two-bounce vertex bake stays fixed as the sun moves. Screen-space contact cannot see hidden blockers.
- **Quartz.** A thin wall with index 1.46 shifts the ray into the gas. The shader integrates emission and absorption over 16 steps clipped to the tapered glass. Up to 16 separated peaks from the seeded firefly simulation supply small bright kernels evaluated along the ray. The remaining flame is procedural. The glass uses a local parallel-wall approximation and Fresnel reflection. This is a frozen exposure of the swarm.
- **Display.** The viewer resolves HDR coverage before redistributing light across three glare scales. It caps the canvas at 4.2 million pixels and redraws on interaction. Camera and lighting are live in WebGL 2. The 48 fps movie and WebGPU swarm lab keep their own render paths.

### Reuse the material

Load [rolled_alloy.js](../../stdlib/materials/rolled_alloy.js), bind a free texture unit and call `uploadStock(gl)`. Point `sheets` at that unit. Put [rolled_alloy.glsl](../../stdlib/materials/rolled_alloy.glsl) and [metal_light.glsl](../../stdlib/materials/metal_light.glsl) in that order after the GLSL ES 3.00 version and precision declarations. Use the same units as the [mesh](mesh.js), with about one unit per major panel. Here `p` and the unit normal `n` share object space. Call the material before divergent control flow so fragment derivatives are defined.

```glsl
Alloy a = rolledAlloy(p, n, vec3(.56,.59,.61), ENAMEL, uv, 0., 1.);
vec3 reflected = metalLight(a, view, light, vec3(3.9,4.4,4.75), .085);
```

Supply sRGB pigment, panel coordinates from −1 to 1, polish and ambient access. Use zero for an axis without a seam. View and light are unit vectors pointing away from the surface. The light color is linear radiance integrated over the source's solid angle. The last argument approximates its angular radius in radians. The [studio check](../../tools/loft-verify/serenity-stock-study.cjs) shows how to use the material on another shape. For WebGPU the same stock generator exports five-word [Continuum](../../stdlib/materials/continuum.loft) rows through `rolledStock().pack()`.

### Reproduce the comparison

Use the [film build](README.md#reproduce) first to produce both comparison pages. With Chrome and the repository's Playwright dependency installed, run from the workspace root.

```sh
node tools/loft-verify/serenity-stock.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-stock-study.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-orbit.cjs
```

Inspect `out/orbit-study/`. Compare `before.webp` with `matched.webp` and `before-glass.webp` with `matched-glass.webp`. Use `hero.webp` and `portrait.webp` to check the larger formats.

On an Apple M4 in Chrome through ANGLE Metal, the original 1440 × 900 study used four coverage samples. Before glare and display mapping, 104,158 of the 237,574 pixels selected by the roughness mask gained more than 0.001 linear luminance with the reactor on. The mask excludes the sky, glass and light sources apart from mixed edge pixels. This tests for spill on the hull. It does not measure physical accuracy. The largest chart tie difference across the four studio samples was below 0.00006 for normal, base color and roughness.

The first viewer loaded all four poses and simulated 18 seconds on open. Packing only the two relevant poses and selected fireflies at build time reduced the standalone HTML from 3,137,023 to 1,281,400 bytes. The nine exported views were byte-identical before and after that packing change. These checks ran under shared machine load. They measure output and size only.

## Compare the three shots

These links lead to the supplied Star Citizen stills. The renders in the [gallery](../../design_docs/screen_studies/index.html#hangar) use the original Loft model, procedural weather and materials. The reference images stay outside the repository.

| Reference | What to look for in Loft | What still differs |
| --- | --- | --- |
| [Ship in the bay](https://variety.com/wp-content/uploads/2018/11/star-citizen.jpg?w=1000&h=667&crop=1&resize=1920%2C1280) | Open [Hangar](../../design_docs/screen_studies/serenity-ultra.html#hangar). Switch to Chrome, choose Shoulder and rotate slowly. Follow one reflection from the bright nacelle lip onto the dull cowling. Three-quarter shows the contact shadows and the work lamp reflected behind the forward strut. | The reference has more depth behind the ship. The browser draws procedural wall panels, haze and lights. Only the ship and landing gear are modeled as meshes. |
| [Bank over the cloud deck](https://preview.redd.it/hot-take-galaxy-design-makes-more-sense-than-any-other-ship-v0-jw87jdg5ws0i1.jpeg?width=1080&crop=smart&auto=webp&s=8b81012bfdafc089d997f83e688cc1454df44876) | In the [high view](../../design_docs/screen_studies/cinema/serenity-tracking-high.webp), follow the sun along the upper spine and check whether both pods still read against the ice. | The long neck and the gaps in the cage stay visible. The reference has larger uninterrupted dark surfaces and finer detail along the outer edges. |
| [Low tracking pass](https://static0.thegamerimages.com/wordpress/wp-content/uploads/2023/03/a-black-spaceship-traveling-through-space-in-star-citizen.jpg?q=70&fit=crop&w=825&dpr=1) | In the [low view](../../design_docs/screen_studies/cinema/serenity-tracking-low.webp), compare the sharp panel seams with the diagonal streaks in the cloud layer. Look through the open arms at the orange core. | The tracking camera holds the ship at a single pose. The streaks come from the rotating planet. The reference has denser atmospheric detail. |

### How the views were made

The first hangar pass lost the boundary between the dark neck and floor. A cooler pool of light behind the forward strut, a warm reflection on the service track and an overhead depth map separate the feet from their shadows. The [inspection shader](inspection.frag) samples slope and roughness at the projected footprint. The [deck](apron.frag) samples a blurred mirror view. Both sample the same [bay lights](bay.glsl).

The original stance put the hull origin 1.19 model units above the deck. The retractable tripod lowers that to 0.88. Each foot shrank from 0.316 × 0.436 to 0.198 × 0.260. In **Undercarriage**, press **G** twice during the lift to see the same linkage take the weight again. The motion check samples 97 poses for floor clearance, unit normals, stable indices, joint continuity and stowed height. It does not test internal bay collisions.

Under the hangar lights, brushed plates stretch the highlights across the grain. A 12-sample depth pass darkens joints at two radii, 0.011 and 0.037 model units. It sees only the surfaces facing the camera. The filtered deck reflection uses the same moving gear. In both [flight finishes](hull.js), the highlight direction follows the cage arms as they open. The planet now casts blue light back onto the underside in place of the old copper tint.

**High aft** starts the hangar at the high study’s yaw, pitch, roll and camera distance. The landing gear needs a little extra space under the ship. Cold light through the aft hatch outlines the rolled metal, with a softer blue return on the apron. Rotate down to **Three-quarter** to see how the floor cuts off that reflection. This is a live WebGL view with no movie compression.

**High orbit** and **Low orbit** are separate lighting studies. They sample the simulation at 5.29 and 5.87 seconds with their own cameras. At the higher angle, the strong sun rakes across the dorsal panels and the planet reflects blue under the near pod. Backlit gas separates both nozzles from the cloud layer. As the ship banks, the sky exposure grows from zero to 104 ms. Only the planet moves through that shutter. The hull keeps the same four staggered coverage samples per pixel as the other mesh shots.

For the reference still, [the study](../../tools/loft-verify/serenity-tracking.cjs) draws the moving sky at successive times and averages the results in linear display light. The [movie](preview.js) projects the planet’s rotational velocity at each pixel and filters along the resulting path in up to three passes of four taps. Both draw the sharp hull after the sky. In the film the sky shutter rises to 60 ms as the pods appear. The optional [field render](camera.wgsl) follows the same flight path, with its own ray and shutter sampling.

## One continuous take

The first pulse lights the rings head-on. The camera begins turning at 2.04 s and rising at 2.62 s. By the second pulse at 4 s it looks about 13° off axis. The left edge of the rim crosses the planet first. The camera clears the collar, passes the opening arms and reaches a high rear view of the whole ship around 10.3 s. The drive lights at 13 s. The ship accelerates away, leaving the pressure wave behind.

The [mesh preview](preview.js) and [field pass](camera.wgsl) measure signed distance to the nozzle lip at z = −2.252. The eye starts at −2.19. At four seconds the eye is 0.016 units from the lip along the tilted viewing direction. Projecting all four corner rays onto the plane still puts them within the 0.080-radius hole. Over the next two seconds the distance increases exponentially to 1.277. The curves on either side match the endpoint velocities. The ship and the camera share a single clock. The high and low orbit studies and the cockpit inspection remain accessible from the gallery.

The [continuity check](../../tools/loft-verify/serenity-tracking.cjs) follows both pods, the drive and the bow at 48 Hz, including either side of the former cuts. On a 1200 × 520 frame, the near pod moved 1.28, 3.97 and 8.53 pixels across the former cuts at 3, 4⅓ and 6 seconds. At 10.625 seconds it moved 0.51 pixels. A projected point can lie outside the frame.

The table below records the earlier transition from a sequence of cuts to the first continuous take (5065d845). Downsample each frame to 600 × 260 with area filtering, compute luma with RGB weights 0.299, 0.587 and 0.114, then average the absolute difference from the preceding frame over the image. The figures below are 8-bit levels. Bright fireflies, cloud motion and the four-second change in sampling resolution can also move this number. Use it to locate sudden edits and check those frames by eye.

| Frame at 48 fps | Time | Earlier film (7117d286) | Continuous take |
| ---: | ---: | ---: | ---: |
| 144 | 3 s | 49.15 | 3.10 |
| 192 | 4 s | 19.32 | 2.78 |
| 208 | 4⅓ s | 38.02 | 1.74 |
| 288 | 6 s | 56.27 | 3.10 |

In that take the change at frame 510 (10.625 s) is 6.71 levels. Its two neighbors measure 6.39 and 6.64. The camera moves faster there than it did in the previous take, with continuous motion across the frame.

Tracking the pod alone missed a cropped arm. Projecting every vertex at 289 poses between 7 and 13 seconds caught the tip extending 23.2 pixels below the frame at 9.17 seconds. The revised lens opens a little wider through the bank and aims lower until the tips clear. The earlier orbit in this version gives a minimum border of 53.9 pixels on the 1200 × 520 preview grid. This measurement uses the moving mesh including the skids. The field render uses the same lens with slightly different geometry.

After [building the player](README.md#reproduce), run the following from the checkout root.

~~~sh
node tools/loft-verify/serenity-gear.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-hangar.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-tracking.cjs
~~~

Look in `out/serenity-hangar/` for seven paired views, two retracted views and the drag and zoom checks. The two pairs in `out/orbital_burn/tracking/` use suffix 0 for weathered and 1 for chrome. These are visual comparisons. A still cannot establish game frame rate or rank two engines.

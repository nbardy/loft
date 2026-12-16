# Serenity Ultra · Fireflies

## Run the fitted Loft scene

Download [Serenity in Loft](../../design_docs/screen_studies/serenity-loft.html) and open it locally with Chrome and WebGPU. **Watch film** plays the 18-second weathered flight with its recorded stereo score. **Inspect frame in 3D** replays the simulation through the selected tick and returns to the uncompressed live camera. The main **Play** control advances on wall time and can skip displayed frames when the GPU is busy. It preserves all intermediate simulation ticks. Live playback is silent. Select **Preview · 960** for a 960 × 416 working view with the same passes and two four-sample projections. **Film · 2400** restores full resolution. Switching grids keeps the time, orbit, pan, zoom and focus point. It resets light, aperture and firefly edits.

**All views** opens 66 cameras. Start with **Neck** and **Rake** to see the light move across the same panels. Go from **Head** to **Blinds**, **Shoulder** to **Ridge**, **Fin** to **Tip**, then **Cowl** to **Scoop**. Each pair shows the same hardware at two distances. Compare **Hinge** and **Ridge** with **Rivets** for the metal and **Bank** with **Glass** for the hot return. **Vane**, **Elbow** and **Returns** show the fin vents, fittings and cooling lines in motion when you scrub. The [full-resolution gallery](../../design_docs/screen_studies/serenity-closeups/index.html) works without WebGPU. Press **Z** for actual pixels or use [Before / After](../../design_docs/screen_studies/serenity-closeups/index.html#compare-Neck) to compare ten views at 10.25 s. The same slider compares [normals with roughness](../../design_docs/screen_studies/serenity-closeups/index.html#surface-Hinge) or [lighting with and without local reflections and bounce](../../design_docs/screen_studies/serenity-closeups/index.html#light-Cover) at sixteen cameras.

**Full lighting** combines two baked diffuse bounces with live shadows, area lights and nearby reflections. Choose **Local reflections** or **Local bounce** from the **Beauty** menu to inspect incoming light before the receiver's color is applied. Keep exposure and lens fixed while toggling. The [lighting notes](fitted-lighting.md#where-the-approximations-show) explain which reflections the renderer can resolve.

**Orbit** at 10.25 s, **Rivets**, **Cockpit**, **Wash**, **Rex** and **Hangar** share a single [Loft schedule](fitted.loft). Drag to orbit. Right-drag or hold Shift, Ctrl or Command while dragging to pan. Scroll or drag the middle button to dolly. On a touchscreen, drag one finger to orbit, move two to pan and pinch to zoom. Double-click a surface to make it the new pivot. With the canvas focused, the arrow keys pan and **R** restores the shot. Outside the canvas, left and right step the timeline when the page body has focus. **H** hides the controls.

Choose **Gear** and adjust **Light & lens → Retract**. Switch **Beauty** to **Normals** or **Roughness** and compare the same surface at different distances. Use **Ignition** to try a clock as low as 0.01 Hz or a neighbor radius as small as 0.002 in hull coordinates. A settings change restarts the seeded simulation and replays to the selected time. The clock control governs the inner swarm. Escaped coals keep their faster clock.

The [asset compiler](fitted-assets.cjs) converts the JavaScript mesh, charts, procedural stock, chamber, four poses of baked light transfer and eight rectangular service lights with shadow maps into six tables. Geometry comprises 409,935 vertices and 549,132 triangles, plus 5,088 triangles for the landing gear. The host supplies the camera, controls and gear pose. Loft runs the 96 Hz swarm, hinges, lighting, shadows, sky, material filtering, glass, sparks, AA, lens and jump. Read the [lighting notes](fitted-lighting.md) for approximations and sampling. This is a custom forward schedule using the shared runner, [alloy](../../stdlib/materials/rolled_alloy.wgsl) and [film](../../stdlib/engines/forward_film.loft) modules.

From the repository root, install the target and matching wasm-bindgen CLI described in the [browser host guide](../../extras/loft-web/README.md). The packer uses Node with `Float16Array`. The browser checks and export also need Playwright, Google Chrome, cwebp, FFmpeg with SVT-AV1 and ffprobe. Use the workstation's job wrapper for each bake and GPU run.

```sh
tools/dev.sh build loft-cli --fast
tools/dev.sh build loft-web --fast --target wasm32-unknown-unknown
wasm-bindgen --target no-modules --out-dir out/loft-web target/wasm32-unknown-unknown/lab/loft_web.wasm
agent-build --sim --cpu-cores 1 node scenes/orbital_burn/fitted-web.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 node scenes/orbital_burn/fitted-native.cjs
agent-build --light --cpu-cores 1 node tools/loft-verify/serenity-stock.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/metal-rectangle.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 --max-minutes 5 "Inspect the live film and light channels" node tools/loft-verify/serenity-loft-check.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-score.cjs
tools/gpu_lock.sh --gpu-share --cpu-cores 3 node tools/loft-verify/serenity-loft-film.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 --max-minutes 5 "Capture all fitted views" node tools/loft-verify/serenity-gallery.cjs
agent-build --light --cpu-cores 1 node scenes/orbital_burn/fitted-show.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 node tools/loft-verify/serenity-loft-show.cjs
```

The [gallery capture](../../tools/loft-verify/serenity-gallery.cjs) writes a 2400 × 1040 WebP per camera into the study directory, plus three diagnostic plates per study lens. The ten earlier captures use the player at `19aa7b72` with the same lenses, sun and time, including the new camera coordinates. The player embeds thumbnail copies so it works as a single download.

The live build writes `out/fitted-loft/index.html`. The native script uses `loft render` and defaults to frame 492. Supply `Wash 10.25 2400x1040 out/fitted-loft/wash.png 2` for the normal pass. In a fresh native-only checkout run `node scenes/orbital_burn/fitted-assets.cjs` under the CPU wrapper first. A direct render without table uploads has no model or lens.

For a full movie repeat the export command until all 864 frames are saved. An optional trailing `1` limits each invocation to one new segment. The score comes from a separate deterministic recording of this bundle's GPU prefix. The exporter checks the bundle hash and saves every pre-encode frame hash. The final packer writes `show.html` only when the reference frame matches the live browser capture and the movie, score and viewer hashes match.

### Which code draws a frame?

The downloadable HTML includes the compiled Loft scene, WebGPU runner, mesh, materials, baked light, camera picker and recorded film. It works offline. All cameras look at the same model. **Watch film** decodes a fixed camera move at 48 fps. **Inspect frame in 3D** and **All views** render live, so edits there leave the recorded film unchanged. The older WebGL labs are separate historical studies.

Start with [fitted.loft](fitted.loft). Each `dispatch` or `draw` names a WGSL entry point, its input tables and its outputs. For example, [swarm_tick](swarm.loft) runs four kernels in [swarm.wgsl](swarm.wgsl). The compiler puts that schedule and the shaders in the same bundle for native and browser playback. Changing the neighbor rule means rebuilding the bundle. It requires no Rust change.

| To change | Edit | Runs when |
| --- | --- | --- |
| Metal, glazing or lighting | [Surface shader](fitted-surface.wgsl), [alloy](../../stdlib/materials/rolled_alloy.wgsl), [radiance volume](../../stdlib/lighting/radiance_volume.loft) | WebGPU renders a live frame |
| Baked light or mesh data | [Transfer](transfer.cjs), [asset compiler](fitted-assets.cjs) | Node prepares tables before distribution |
| Camera motion and input | [Lens](fitted-lens.js), [shared controls](../../extras/loft-web/orbit.mjs), [studio](fitted-studio.js) | The browser writes a pose and requests a frame |
| Offline distribution | [Live page](fitted-web.cjs), [film and gallery](fitted-show.cjs) | Node packages the runner, assets and recorded media |

The fitted scene has its own `Lens` table for the flight path, both subpixel projections and close shadows. For a standard camera, [the generic inspector](../../extras/loft-web/README.md) can build a portable HTML page without Serenity’s Node scripts. The [Three.js example](../../web/threejs_demo/README.md) also uses the standard frame layout.

### Matched frame at 10.25 s

To compare both 48 fps releases without rendering, run `uv run --script tools/loft-verify/serenity-compare.py --flight` from a checkout with the history of `19aa7b72`. Open `out/fitted-loft/flight-compare.html` in Chrome. Pause at **Bank**, choose **Neck · 3×**, then drag the divider. **A** shows the earlier movie, **B** the revised movie and **W** restores the split. During playback the decoders can drift by a frame or two. Pausing seeks both movies to the same frame.

The comparison includes changes to the model, light and encoding. See [what the codec alone changed](fitted-lighting.md#how-much-survives-the-movie) for two encodes of the same raw frames.

On Apple Metal, the native 2400 × 1040 PNG and Chrome 159 WebGPU capture differed by **0.000058** of one RGB8 code value on average. Three backward and forward seeks in Chrome reproduced identical uncompressed pixels. This checks agreement before video compression for one frame on one machine. See [the matched crops](fitted-lighting.md#matched-crops) for how the neck, fin and riveted cheek changed since `19aa7b72`.

Use `uv run --script tools/loft-verify/serenity-compare.py --reference PATH` with an earlier top-down RGBA or lossless PNG to regenerate `compare.html`, crop sheets and measurements. [Flight](../../design_docs/screen_studies/cinema/serenity-loft-flight.webp) · [Close-ups](../../design_docs/screen_studies/cinema/serenity-loft-views.webp) · [Channels](../../design_docs/screen_studies/cinema/serenity-loft-controls.webp)

### How to keep the film and close-ups together

The [software preview](https://github.com/nbardy/loft/commit/65e3d6ea) became the [movie source](https://github.com/nbardy/loft/commit/3f4692aa). The [orbital study](https://github.com/nbardy/loft/commit/0f4da982) added a separate WebGL renderer. [Moving that inspection mesh into the film](https://github.com/nbardy/loft/commit/b5b5335e) shared the geometry but left the browser drawing it in WebGL. A matching silhouette alone could never verify which renderer ran.

For a new close-up, add a camera in [framing.js](framing.js) and describe the view in [the gallery list](../../design_docs/screen_studies/serenity-closeups/plates.js). Keep changes to the physical part in the asset generator and changes to its light response in the shaders used by [fitted.loft](fitted.loft). Keep the chart on the resting metal as a hinge moves. For a finish another model can use, pair the [stock packer](../../stdlib/materials/pack_alloy.js) with the [WGSL reader](../../stdlib/materials/rolled_alloy.wgsl). Keep paint identifiers and emitter positions with the ship.

After a change, rebuild the assets and bundle. Compare **Beauty**, **Normals** and **Roughness** at the new camera and at **Flight**. Check the bundle hash in the recording and verify that **Inspect frame in 3D** returns the original uncompressed pixels. The [viewer check](../../tools/loft-verify/serenity-loft-show.cjs) exercises this after changing cameras, materials and firefly clocks.

## Earlier player and WebGL studies

[Inspect the engine collar](../../design_docs/screen_studies/serenity-orbit.html?view=Collar) · [Orbit the ship in live PBR](../../design_docs/screen_studies/serenity-orbit.html) · [Play Serenity Ultra](../../design_docs/screen_studies/serenity-ultra.html) · [Inspect the ship](../../design_docs/screen_studies/serenity-ultra.html#hangar) · [Original Orbital Burn](../../design_docs/screen_studies/orbital.html) · [Gallery](../../design_docs/screen_studies/index.html) · [Hinges](drive.md) · [Planet](weather.md) · [Lighting comparison](../../docs/research/ORBITAL_LIGHT.md) · [Sound](sound.md)

Download the HTML and open it locally in Chrome. The gallery file includes two 48 fps movies, the interactive chamber, a live hangar, the ship, weather and stereo score. **Play** from the poster starts at zero. The poster shows the first pulse at 0.875 seconds (preview frame 21). The camera stays with the drive for the entire flight. Use the chapter buttons or drag the timeline to watch individual flashes.

| Chapter | Time | What to watch |
| --- | ---: | --- |
| Inside | 0 s | Scattered embers light up the obsidian rings. Follow the pulse of red light from the shaft to the outer glass. |
| [Throat](../../design_docs/screen_studies/serenity-ultra.html#reveal) | 4 s | The rim enters from the left as the second wave spreads. Follow the hot center to see the depth of the chamber. |
| Iris | 6 s | The camera clears the collar. Eight arms spread around the bulb. |
| Engine | 8 s | The view turns past the arms to the engine mounts and the wing. |
| Serenity | 10.29 s | The ship banks above the clouds as sparks escape. |
| Jump | 13 s | After a brief drop in pressure at the nozzle a white core opens inside the amber jet. Watch the pressure wave bend the planet’s limb. |

Space toggles playback. Arrow keys step one 24 fps editing tick (two movie frames). Shift with an arrow steps a second. M controls sound and F switches full screen. **Weathered** and **Chrome** switch finishes without moving the camera or resimulating the shot.

![Ten decoded frames from the chamber to the jump](../../design_docs/screen_studies/cinema/serenity-ultra-sheet.webp)

## Try the moving field beta

Open the [standalone player](../../design_docs/screen_studies/serenity-field-film.html#orbit) locally in Chrome. The quick scrub uses a mesh preview. Choose **Render with Loft** to run the WebGPU plan at 10.25 seconds. Compare **Original lighting**, **Beta · wear only**, **Beta · shadows off**, **Beta · direct strips** and **Beta · full lighting** at the same frame. Each selection takes effect on the next render. [See the matched stills](../../design_docs/screen_studies/index.html#field-film) and [how the rig works](lighting.md#field-film-beta).

The [beta hangar](../../design_docs/screen_studies/serenity-field-film.html#hangar) parks the fitted inspection mesh. Try **Registry** and **Flight deck**. The moving field has a separate silhouette and material regions. To experiment on other objects, open the [image-free finish study](../../design_docs/screen_studies/finish-study.html).

```sh
LOFT="$(command -v loft)" node scenes/orbital_burn/build.cjs --beta
node tools/loft-verify/serenity-field-film.cjs
node tools/loft-verify/serenity-pairs.cjs out/orbital_burn/beta/index.html
```

Use the local machine's job wrapper for the offline bake and GPU checks. The standalone file goes to `out/orbital_burn/beta/index.html`. For a full offline WebGPU movie use `node scenes/orbital_burn/export.cjs --beta`, optionally with `--chrome`. The existing `--embed` and `--preview` outputs use the mesh and cannot be combined with `--beta`.

## Inspect the exterior

[Approach](../../design_docs/screen_studies/serenity-orbit.html?view=Approach) and [Overhead](../../design_docs/screen_studies/serenity-orbit.html?view=Overhead) show the ship above the night side. Choose **Radiator** and **Hatch** for the dorsal covers, **Cells** and **Shuttle** for the flank, **Intake** and **Cowl** for the pods, or **Registry** for the illuminated nameplate. Click a stud to focus on it, drag to turn the camera and press **H** to hide the controls. [Compare the earlier build](../../design_docs/screen_studies/index.html#exterior) or [reuse the materials](lighting.md#exterior-close-ups).

## Inside the flight deck

For the ship used in the 48 fps film, start at [Wash in Loft](../../design_docs/screen_studies/serenity-loft.html?view=Wash&time=10.25) and choose **All views**. The controls below belong to the earlier WebGL study.

Open [**Wash**](../../design_docs/screen_studies/serenity-orbit.html?view=Wash) to look across the model dinosaurs on the pilot’s dash. Choose [**Rex**](../../design_docs/screen_studies/serenity-orbit.html?view=Rex) to follow the two rows of teeth up to the painted eye. Switch between **Normals** and **Roughness**. The raised vinyl scales catch a broad highlight while the enamel pupil stays glossy. Click the eye and turn with the arrow keys. Move **Aperture** to zero to see the seats and pressure door behind it. [**Deck**](../../design_docs/screen_studies/serenity-orbit.html?view=Deck) looks forward from the aisle. [**Console**](../../design_docs/screen_studies/serenity-orbit.html?view=Console) takes you to the wraparound switch bank. Use the camera menu on smaller screens, or press **H** to hide the controls.

Open [**Pilot**](../../design_docs/screen_studies/serenity-orbit.html?view=Pilot) in Chrome. Dim **Cabin** while keeping **Reactor** steady. The lamp reflection should leave the yoke as the blue screen goes dark. **Panel** shows both stations, **Scope** looks over the other yoke and **Gauges** brings the needle pivots into focus. Select **Canopy** and click through the glass to turn around a control. **Bridge** takes you outside. **Wing** follows the paired return lines and **Socket** looks up at the belly.

[Compare the changes](../../design_docs/screen_studies/index.html#flightdeck) · [Set references](references.md#flight-deck) · [Materials and lighting](lighting.md#flight-deck)

These views are part of the live WebGL 2 inspection at 10.26 seconds. The instruments show a fixed flight state. The film, orbit viewer and hangar share all twelve sets of fittings. The hangar adds landing gear and its own lights. The swarm lab isolates the chamber.

## Inspect the engine up close

Open [**Collar**](../../design_docs/screen_studies/serenity-orbit.html?view=Collar) in Chrome. Turn **Reactor** down and follow the amber highlight across the steel as it fades. In [**Rivets**](../../design_docs/screen_studies/serenity-orbit.html?view=Rivets), click a head to focus on it, then drag to orbit that point. Set **Aperture** to zero to inspect the scratches all the way to the edge. [**Turbine**](../../design_docs/screen_studies/serenity-orbit.html?view=Turbine) looks along the heat shields of the starboard pod. H clears the controls and double-click restores the opening frame.

[Compare the two castings at the same magnification](../../design_docs/screen_studies/index.html#macro) · [Full-resolution close-up](../../design_docs/screen_studies/cinema/serenity-macro-hero.webp) · [Lighting and lens notes](lighting.md#close-inspection)

## Relight the hull in orbit

[Open Orbital light](../../design_docs/screen_studies/serenity-orbit.html) in Chrome with hardware acceleration. This standalone WebGL 2 viewer freezes the flight at 10.26 seconds. Turn the ship, scrub **Sun**, then lower **Reactor** to zero. Watch the warm light retreat from the bulkhead under the drive. Choose **Glass** to inspect the swirling gas behind the ribs, or **Keel** to check the wear along the cargo doors. **Chrome** keeps the same geometry and light positions.

Drag or use the arrow keys to orbit, scroll to zoom, and press H to hide the controls. **Save frame** exports the canvas as a WebP. Double-click to reset. The [native-resolution comparison](../../design_docs/screen_studies/index.html#orbit) uses the same camera in the flight renderer. See the [lighting notes](lighting.md#orbital-light) for the material layers and limits.

To build just the viewer, run `node scenes/orbital_burn/orbit.cjs` from the root and open `out/orbital_burn/orbit.html`. The [full build](build.cjs) generates both pages. The orbit viewer bakes the open pose. The movie interpolates between four fitted poses, and the parked ship uses the first bake.

## Watch the ignition

Choose **Inside** and press Play. Watch the core flare at 0.88 s, then let the scattered embers fade. The camera starts turning at 2.04 s. The next wave lights the chamber at about 4 s, just before the planet appears. Step through preview frames 19–24 and 94–101 to see the two waves. Each ember has a rounded edge and a moving hot spot. A hit on the glass briefly lights the contact patch, then the parent rebounds and a small droplet escapes. [Isolate the light from the contacts](../../design_docs/screen_studies/index.html#quartz) or [compare the two versions of the second pulse](../../design_docs/screen_studies/index.html#embers). The [Edison bulb study](references.md#glass-under-load) guided the colors. The [reflection calculation](drive.md#light-transfer) follows each ember as it moves.

For the sound, listen for the crackle receding through the **Throat**, the release of the catches in **Iris** and the hushed interval just before **Jump**. The [sound notes](sound.md) explain how to reuse the propagation code in another Loft scene. Swarm lab's live sound uses the GPU light meter. The movie follows individual contacts.

![Heat spreading from the core across black glass](../../design_docs/screen_studies/cinema/serenity-ultra-embers.webp)

## Try the firefly rule

Open [**Swarm lab**](../../design_docs/screen_studies/serenity-ultra.html#swarm). Press **Crackle** or M to hear the chamber. The experiment starts empty. Eight inlets feed the chamber, with the highest concentration near the shaft. **Spawn rate** controls the feed in fireflies per second, and **active** counts the ones still burning. The flow slows as pressure builds. Set the feed to zero and watch the chamber drain. Turn it back up to start a new generation.

Leave **Ripple** running for 20 seconds. The 0.32 Hz clocks start at random phases. Each neighbor within 0.110 units nudges a clock forward by 2% of its current phase. Watch groups emerge among the isolated flashes. One side of the heat wave leads and the direction drifts between pulses. Select **Radial** for the same clock and feed without directional delay. Try **Spiral** and **Backspin** to make the difference larger and reverse its direction. **Swell** brings back a stronger echo and **Flurry** keeps the glass busy. **Tide** and **Cascade** contrast slow and fast echoes. **Flock** forms local clusters and **Unison** pulls them together. Switching the pattern preserves the swarm. **Reset** starts an empty Ripple chamber.

[Watch all ten at the same time](../../design_docs/screen_studies/cinema/serenity-timing.mp4) · [Compare the timing plots](../../design_docs/screen_studies/cinema/serenity-timing.webp) · [See the measurements](drive.md#choosing-a-pattern)

To see smaller groups, try **Radius** 0.020 and **Clock speed** 0.12 Hz. Wait through at least two cycles. Both sliders are logarithmic. The lowest radius is 0.002 chamber units, and the slowest clock is 0.010 Hz (100 seconds per unassisted cycle). At small radii a firefly can spend an entire cycle without a neighbor. **Reset** restores the original timing. These changes are local to the lab, so replay stays synchronized with the score.

Turn **Clocks** on and drag across the chamber to scramble a patch. Watch the **In sync** meter as the neighbors recover. Switch **Nudge** off, drag again and compare. **Radius** controls how far a flash reaches, **Pull** controls how much of a neighbor’s current phase it adds, and **Echoes** sends a second, weaker signal off the glass. **Back to film** or Escape returns to the same frame. The experiment has its own clock so you can leave it running indefinitely.

The lab selects **WebGPU** when available. Its [four Loft passes](swarm.loft) advance the swarm. [A compute pass](lantern.wgsl) lights the glass from the live positions before each draw. Pick **CPU** to try the portable implementation. Changing backend restarts the lab. If WebGPU is unavailable or disconnects the player shows a warning and switches to CPU.

The [film](fireflies.js) uses the same rule with a timed valve, an outside swarm and a launch cue. It records a seeded run at load time to keep scrubbing, rendering and the stereo score together. See the [rule and measurements](drive.md#delayed-replies).

## Inspect the ship

Open [**Hangar**](../../design_docs/screen_studies/serenity-ultra.html#hangar). Drag to orbit, scroll to zoom or use the arrow and +/− keys. Double-click to return to **High aft**, which uses the opening angle of the high tracking study. **Three-quarter** restores the earlier deck-level view. Try **Shoulder** to follow the light along the rolled lip and varnished side panels. Switch finishes at the same angle. **Dorsal** shows the gap between the pods. **Drive** looks back through the closed cage. Escape returns to the film at the pose and finish you left.

Select **Undercarriage** and press **G** or **Retract gear**. The hull lifts, the struts shorten and the rear pair folds just ahead of the nose leg. Press **G** again or choose **Deploy gear** to land. You can reverse the motion at any point. The full stroke takes about 2.5 seconds. The film starts in flight and omits the stowed gear.

![Parked ship with the inspection lights reflected in the chrome](../../design_docs/screen_studies/cinema/serenity-hangar-chrome.webp)

This [WebGL 2 view](hangar.js) draws on demand. It reuses the flight mesh, two-sided transfer at rest and nine levels of the metal and enamel tables. The [tripod](gear.js) adds 5,088 triangles in the hangar. Only its vertex buffer changes during the fold. The overhead shadow map updates when the struts move and stays fixed as you orbit. Once the ship settles, drawing stops until the next input. The half-resolution mirrored view and reflected strip lights move with the lens. See the [lighting notes](lighting.md) and [compare both finishes](../../design_docs/screen_studies/index.html#hangar).

## One hull, two finishes

Open [Bridge](../../design_docs/screen_studies/serenity-ultra.html#bridge) in the hangar and orbit with the right arrow. The center post moves across the throttle and seats. Six panes cover a cutout in the preview mesh. The field renderer intersects seven interior solids only when the lens sees into the cabin. Glass shifts the apparent depth of the instruments. The rear quartz wall also shifts the submerged fireflies while escaped sparks stay on their original trajectories.

[Compare the decoded movies at 10.25 seconds](../../design_docs/screen_studies/index.html#flight). The old software ship had 66,938 triangles. The moving ship now uses the same 372,174 triangles as [Orbital light](../../design_docs/screen_studies/serenity-orbit.html), including the flight deck, pilot’s toys, registry, intake shutters and fasteners. **Chrome** changes the surface response on the same hull. [See how the lights follow the moving hinges](lighting.md#fitted-flight).

[Rolled stock](../../stdlib/materials/rolled_alloy.js) builds two 256 × 256 material patches, one for enamel and one for machined metal. It reduces slopes, slope products, pigment, exposed coating and roughness to the fourth power through nine levels. A coarse pixel sees fewer individual scratches. The remaining slope variance widens its reflection. The [mesh](hull.js) estimates lighting changes from the slopes and probes nearby depth for contact under narrow hardware. The WebGPU [flight pass](flight.wgsl) reads the same five-word rows with [Continuum](../../stdlib/materials/continuum.wgsl) and lights the reconstructed normals. The fitted shader adds coating wear, local instrument light and the filtered materials from the inspection views. The standalone field still uses analytic tool marks without the host table.

![Bridge through the new canopy](../../design_docs/screen_studies/cinema/serenity-ultra-bridge.webp)

| Player mode | Sampling | Light transport |
| --- | --- | --- |
| Play and Fitted flight | Native 2400 × 1040. Two offset shading passes with four coverage samples each while the ship is visible | WebGL 2, moving shadows, two-bounce transfer and HDR lighting. The opening uses the chamber renderer. |
| Field study, film | 1440 × 624 with a cap of eight samples, or 1200 × 520 with a cap of four in fast mode | Traces the [original retro field](../serenity/form.wgsl) and [finish](../serenity/finish.wgsl). Direct shadows, reflected rays, environment and heat follow the current pose. |
| Field study, current frame | 960 × 416 adaptive lookdev up to four, 1920 × 832 adaptive up to sixteen or fixed sixteen | Same Loft field and light transport as the field movie. Save the frame to compare at full resolution. |

- **Native video** plays one of two embedded AV1 movies. Each contains 864 frames over 18 seconds. Pause, chapters, stepping and scrubbing stay on the decoded movie. [Check compression](drive.md#what-survives-compression).
- **Fitted flight** is the default **Render frame** selection in the earlier player. It renders a fresh frame with the same WebGL 2 shading and AA used for export. Save the frame to inspect the result before encoding. The live preview uses 1200 × 520 and a single shading pass. Without WebGL 2 the procedural fallback is the earlier software approximation.
- **Live WebGPU** runs the interactive lab. It computes at 96 Hz and presents on the browser’s display clock. The CPU option runs the same rules in JavaScript.
- **Field study** runs a separate WebGPU scene with a simpler silhouette and different material regions. A completed field movie replaces playback for that finish until reload. Select this path to study tracing and adaptive sampling. **Fitted flight** is the one to choose for the detailed mesh.

The [Loft schedule](main.loft) runs ten passes. The [indirect pass](irradiance.wgsl) traces twelve cosine-weighted directions per active cell near the fixed hull. Secondary surfaces contribute material-tinted light with independent visibility at three orbital sun angles. The dispatch covers only the 20 × 10 × 24 workgroups enclosing the fixed hull. A 128³ table packs those three responses and a normal to reject the wrong side of thin surfaces. The moving cage uses analytical heat transfer outside the static bake. Four bloom scales feed the film display transform. The atmospheric layer uses 2048 × 1024 weather data with eleven mip levels.

The camera uses the [shared adaptive sampler](../../stdlib/sampling/adaptive_film.wgsl) with opposing image and shutter offsets. Every pair is centered in time with limits only at the start and end of the take. The original sampling pattern remains available with `quality=0`. This is a custom field renderer using [shared light transport](../../stdlib/render/field_transport.wgsl). Loft’s [cinema path tracer](../../stdlib/engines/cinema_pathtrace.loft) has its own scene query and light interface. The flight schedule does not execute that path integrator. No comparison against Cycles was run.

## Compare the same shot

Choose **Field study · Lookdev** for the current pose. It traces the field with the weather and indirect bake enabled. **Still** and **Reference** use the same lighting at 1920 × 832. Reference evaluates the full pattern. Changing the finish preserves the pose. See the [kernel study](../../docs/research/ADAPTIVE_FIELD_FILM.md) and the [field camera controls](../../docs/BANDLIMIT_AND_AA.md#field-cameras-and-motion).

Before the final orbit camera change, the 1200 × 520 fast film pass on Apple Metal used the following sample counts. These come from the pre-bloom HDR target. Shared GPU use makes these captures unsuitable for speed comparisons.

| Frame | View | Mean samples per pixel under a cap of four |
| ---: | --- | ---: |
| 110 | Orbit | 2.64 |
| 213 | Iris | 2.56 |
| 247 | Escape | 2.36 |
| 315 | Jump | 2.98 |

A 960 × 416 iris render previously lost the Metal device. [The player](webgpu.js) now splits that close view into submissions of at most 32,768 sample positions while keeping all positions in full-frame coordinates. The retry completed. Frame 79 produced the same WebP bytes before and after splitting.

For ceilings above four, the browser submits one opposing pair per 128 × 32 tile at a time. [The shader](pairs.wgsl) stores the first hit, accumulated linear color, sample count, refinement state and star contribution in a 384 KiB scratch buffer. Once the sampler accepts a pixel, later pairs leave it alone. The [comparison](../../tools/loft-verify/serenity-pairs.cjs) ran the same four-sample exposures both ways on Apple Metal at 259 × 111, deliberately crossing tile boundaries. The chamber, orbit, escape and jump shots all matched in sample counts, summed pre-bloom luminance and displayed pixels.

After building the player, run the included study with Playwright and Chrome. It records the real sample count in the linear target, uses display bytes before compression to compare images, and writes a matched WebP sheet plus an 8× error view under `out/orbital_burn/`. The final two frames measure change over one frame. No timing claim follows from this study.

```sh
tools/gpu_lock.sh node scenes/orbital_burn/study.cjs 240x104 1.333 9.66 13.125 13.1667
```

## Reproduce

From the repository root with Node, a C11 compiler and a lab Loft binary, run the following. Set the LOFT environment variable to use a different executable.

```sh
agent-build --light --cpu-cores 2 node scenes/orbital_burn/build.cjs
open out/orbital_burn/index.html
```

This gives you a small procedural build for iteration. The script generates the player, four-pose light transfer, weather table, compiled shader plan and stereo WAV. The portable gallery copy lives in design_docs/screen_studies/serenity-ultra.html. Run the player for the animation. Without the host tables, the bare Loft schedule opens on the bridge with a scripted drive. The player supplies Weather, Chamber, Swarm and Stock for the full shot. Use [the still](../serenity/main.loft) for a standalone inspection of the original hull.

For MP4 export install Playwright locally with pnpm and use Chrome and FFmpeg with libsvtav1. The export script streams lossless frames to the encoder with a fixed picture clock. For the standalone gallery build, run the following after building the player.

~~~sh
tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 2 node tools/loft-verify/serenity-fitted.cjs
tools/gpu_lock.sh --gpu-share --cpu-cores 3 --mem 2 node scenes/orbital_burn/export.cjs --embed
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-playback.cjs
~~~

For a matched comparison, save the previous playback.mp4 before exporting. [The jump study](drive.md#the-jump) compares the decoded films.

This writes playback.mp4 and playback-chrome.mp4 beside the page. It validates both movies and embeds them into index.html. If interrupted, run the same export command again. To stage one segment append `--cut N`, where N is its first frame (0, 192, 252, 312, 378, 438, 510, 600, 624 or 696). Append `--pack` to join only when every segment is current. Use `--weathered-only` for a single finish. Each encoded segment has a fingerprint covering the procedural page, exporter, Chrome and FFmpeg versions, finish and media bytes. The two finishes share the opening and closing segments because the hull is out of view. That saves 360 of the 1,728 frame draws. The exporter joins the picture first, then adds a single continuous stereo track to keep encoder padding out of the joins. The playback check exercises native decoding, transport, switching finishes, entering the lab and recovery from an invalid video. Running build.cjs again restores the procedural build.

For a single 24 fps MP4, use the first command for the full Loft film or the second for a software proof.

```sh
tools/gpu_lock.sh --cpu-cores 3 node scenes/orbital_burn/export.cjs
agent-build --sim --cpu-cores 3 node scenes/orbital_burn/export.cjs --preview
```

Append `--chrome` for the polished variant, which adds a -chrome suffix. The default files are out/orbital_burn/serenity.mp4 and out/orbital_burn/preview.mp4 respectively. Expect 18 seconds at 24 fps with stereo AAC at 48 kHz.

## Verify the shot

The first check measures how long ignition takes to reach three radii, compares synchronization with and without nudges and exercises shutdown, restart and reverse seeks across deaths. The next two checks catch reversed ear delays and lost material variance. The GPU test compares direct contacts with an all-pairs calculation. It checks echo timing, gesture selection, deterministic restart, shutdown, venting and the indirect draw. The browser study checks matching pixels across scrubs, finish changes and a visit to the lab. It saves WebPs in `out/serenity-ultra/`. The ember study captures all 72 opening frames and writes color measurements and a contact sheet under `out/embers/`. Append `--before path/to/older-player.html` to compare. The final check runs the compiled WGSL on SwiftShader and compares the linear spark contributions with tile culling enabled against every emitter in the shutter. It includes an empty frame after venting.

```sh
node tools/loft-verify/serenity-emission.cjs
agent-build --sim --cpu-cores 1 node tools/loft-verify/serenity-ripples.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-timing-film.cjs
tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 2 node tools/loft-verify/serenity-compression.cjs out/orbital_burn/{index.html,playback.mp4} out/compression
node tools/loft-verify/serenity-audio.cjs
node tools/loft-verify/serenity-stock.cjs
node tools/loft-verify/serenity-gear.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-pairs.cjs
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-hangar.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-tracking.cjs
agent-build --light --cpu-cores 1 node tools/loft-verify/serenity-patterns.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-swarm.cjs
agent-build --sim --cpu-cores 2 node scenes/orbital_burn/ultra-study.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-embers.cjs
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-sparks.cjs
```

See [the drive study](drive.md) for the message rules, arm motion, visibility and light transfer. The [previous flight](../../design_docs/screen_studies/orbital.html) retains the original three-shot edit and engine timing.

## Light and atmosphere

The [matched study](../../docs/research/ORBITAL_LIGHT.md) isolates the compiled sky shader, compares the preview at the same four poses and measures lighting queries at fixed camera sampling. The preview now separates light from the visible planet and sky. The orbital shader shares the cloud, ring shadow and atmosphere calculation between camera and glossy reflections. Rebuild both the light transfer and packed weather when updating from a previous player.

## Loft lessons

Share the field shape operations and material response in [field_geometry.wgsl](../../stdlib/render/field_geometry.wgsl). The still rig and flight rig need different cameras, trace bounds and shutter logic. Both can reuse the same [light transport](../../stdlib/render/field_transport.wgsl). The original zero-drive view stays closed.

The next reusable pieces are a portable packed table binding for stills and films, a schedule player that owns target dimensions and parameter offsets, and a common clock for cuts and audio cues. The browser currently mirrors the camera in [preview.js](preview.js). Keep it aligned with [camera.wgsl](camera.wgsl). The mesh, film and score all sample [one swarm history](fireflies.js). The ship's moving sector IDs, cone reach and occupancy bounds are specific to this model.

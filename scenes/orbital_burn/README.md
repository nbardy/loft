# Serenity Ultra · Fireflies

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

Space toggles playback. Arrow keys step one frame. Shift with an arrow steps a second. M controls sound and F switches full screen. **Weathered** and **Chrome** switch finishes without moving the camera or resimulating the shot.

![Ten preview frames from the chamber to the jump](../../design_docs/screen_studies/cinema/serenity-ultra-sheet.webp)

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

Open [**Wash**](../../design_docs/screen_studies/serenity-orbit.html?view=Wash) to look across the model dinosaurs on the pilot’s dash. Click the tyrannosaur’s eye and turn with the arrow keys. Move **Aperture** to zero to see the seats and pressure door behind it. [**Deck**](../../design_docs/screen_studies/serenity-orbit.html?view=Deck) looks forward from the aisle. [**Console**](../../design_docs/screen_studies/serenity-orbit.html?view=Console) takes you to the wraparound switch bank. Use the camera menu on smaller screens, or press **H** to hide the controls.

Open [**Pilot**](../../design_docs/screen_studies/serenity-orbit.html?view=Pilot) in Chrome. Dim **Cabin** while keeping **Reactor** steady. The lamp reflection should leave the yoke as the blue screen goes dark. **Panel** shows both stations, **Scope** looks over the other yoke and **Gauges** brings the needle pivots into focus. Select **Canopy** and click through the glass to turn around a control. **Bridge** takes you outside. **Wing** follows the paired return lines and **Socket** looks up at the belly.

[Compare the changes](../../design_docs/screen_studies/index.html#flightdeck) · [Set references](references.md#flight-deck) · [Materials and lighting](lighting.md#flight-deck)

These views are part of the live WebGL 2 inspection at 10.26 seconds. The instruments show a fixed flight state. The film, swarm lab and hangar use their own geometry and lighting paths.

## Inspect the engine up close

Open [**Collar**](../../design_docs/screen_studies/serenity-orbit.html?view=Collar) in Chrome. Turn **Reactor** down and follow the amber highlight across the steel as it fades. In [**Rivets**](../../design_docs/screen_studies/serenity-orbit.html?view=Rivets), click a head to focus on it, then drag to orbit that point. Set **Aperture** to zero to inspect the scratches all the way to the edge. [**Turbine**](../../design_docs/screen_studies/serenity-orbit.html?view=Turbine) looks along the heat shields of the starboard pod. H clears the controls and double-click restores the opening frame.

[Compare the two castings at the same magnification](../../design_docs/screen_studies/index.html#macro) · [Full-resolution close-up](../../design_docs/screen_studies/cinema/serenity-macro-hero.webp) · [Lighting and lens notes](lighting.md#close-inspection)

## Relight the hull in orbit

[Open Orbital light](../../design_docs/screen_studies/serenity-orbit.html) in Chrome with hardware acceleration. This standalone WebGL 2 viewer freezes the flight at 10.26 seconds. Turn the ship, scrub **Sun**, then lower **Reactor** to zero. Watch the warm light retreat from the bulkhead under the drive. Choose **Glass** to inspect the swirling gas behind the ribs, or **Keel** to check the wear along the cargo doors. **Chrome** keeps the same geometry and light positions.

Drag or use the arrow keys to orbit, scroll to zoom, and press H to hide the controls. **Save frame** exports the canvas as a WebP. Double-click to reset. The [native-resolution comparison](../../design_docs/screen_studies/index.html#orbit) uses the same camera in the flight renderer. See the [lighting notes](lighting.md#orbital-light) for the material layers and limits.

To build just the viewer, run `node scenes/orbital_burn/orbit.cjs` from the root and open `out/orbital_burn/orbit.html`. The [full build](build.cjs) generates both pages. The orbit viewer bakes the open pose with the extra hardware. The film and hangar retain their original four poses.

## Watch the ignition

Choose **Inside** and press Play. Watch the core flare at 0.88 s, then let the scattered embers fade. The camera starts turning at 2.04 s. The next wave lights the chamber at about 4 s, just before the planet appears. Step through preview frames 19–24 and 94–101 to see the two waves. Each ember has a rounded edge and a moving hot spot. A hit on the glass briefly lights the contact patch, then the parent rebounds and a small droplet escapes. [Isolate the light from the contacts](../../design_docs/screen_studies/index.html#quartz) or [compare the two versions of the second pulse](../../design_docs/screen_studies/index.html#embers). The [Edison bulb study](references.md#glass-under-load) guided the colors. The [reflection calculation](drive.md#light-transfer) follows each ember as it moves.

For the sound, listen for the crackle receding through the **Throat**, the release of the catches in **Iris** and the hushed interval just before **Jump**. The [sound notes](sound.md) explain how to reuse the propagation code in another Loft scene. Swarm lab's live sound uses the GPU light meter. The movie follows individual contacts.

![Heat spreading from the core across black glass](../../design_docs/screen_studies/cinema/serenity-ultra-embers.webp)

## Try the firefly rule

Open [**Swarm lab**](../../design_docs/screen_studies/serenity-ultra.html#swarm). Press **Crackle** or M to hear the chamber. The experiment starts empty. Eight inlets feed the chamber, with the highest concentration near the shaft. **Spawn rate** controls the feed in fireflies per second, and **active** counts the ones still burning. The flow slows as pressure builds. Set the feed to zero and watch the chamber drain. Turn it back up to start a new generation.

Leave **Ripple** running for 20 seconds. The 0.32 Hz clocks start at random phases. Each neighbor within 0.110 units nudges a clock forward by 2% of its current phase. Watch groups emerge among the isolated flashes. One side of the heat wave leads and the direction drifts between pulses. Select **Radial** for the same clock and feed without directional delay. Try **Spiral** and **Backspin** to make the difference larger and reverse its direction. **Swell** brings back a stronger echo and **Flurry** keeps the glass busy. **Tide** and **Cascade** contrast slow and fast echoes. **Flock** forms local clusters and **Unison** pulls them together. Switching the pattern preserves the swarm. **Reset** starts an empty Ripple chamber.

[Watch all ten at the same time](../../design_docs/screen_studies/cinema/serenity-timing.mp4) · [Compare the timing plots](../../design_docs/screen_studies/cinema/serenity-timing.webp) · [See the measurements](drive.md#choosing-a-pattern)

To isolate the ignition signal, press **Reset** and immediately reduce **Radius** to 0.040. Then press **Reset** again and leave it at 0.110. Watch the first pulse. A neighbor must receive the signal to carry the wave farther out. Small flashes between waves come from the embers’ own clocks.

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

Both finishes share the retro silhouette, moving cage, pod hardware and recessed cockpit. Chrome changes the roughness and reflection of the exposed plates. The enamel has separate wear and normal detail. The mesh grew from 55,066 to 66,938 triangles with a formed visor, neck bulkheads, wing trunnions, pressure flanges, recessed screws, harnesses, intake shutters, pod access doors and cooling scoops on the moving staves. [Compare the bridge at the same angle](../../design_docs/screen_studies/index.html#bridge). The earlier cockpit studies both use frame 79 of the previous edit and the weathered finish. The earlier one comes from `3f4692aa`.

[Rolled stock](../../stdlib/materials/rolled_alloy.js) builds two 256 × 256 material patches, one for enamel and one for machined metal. It reduces slopes, slope products, pigment, exposed coating and roughness to the fourth power through nine levels. A coarse pixel sees fewer individual scratches. The remaining slope variance widens its reflection. The [mesh](hull.js) estimates lighting changes from the slopes and probes nearby depth for contact under narrow hardware. The WebGPU [flight pass](flight.wgsl) reads the same five-word rows with [Continuum](../../stdlib/materials/continuum.wgsl) and lights the reconstructed normals. The standalone still uses analytic tool marks without the host table. The three paths share the design, with different geometry and shading costs.

![Bridge through the new canopy](../../design_docs/screen_studies/cinema/serenity-ultra-bridge.webp)

| Player mode | Sampling | Light transport |
| --- | --- | --- |
| Play | 2400 × 1040 inside the chamber, then a 1200 × 520 resolve with four staggered depth and coverage samples per hull pixel | A 66,938-triangle approximation of the original retro field. The CPU bake projects 32 directions per vertex onto both sides of the plates, transfers color twice and stores a separate response to engine emission. |
| Render with Loft, film | 1440 × 624 with a cap of eight samples, or 1200 × 520 with a cap of four in fast mode | Traces the [original retro field](../serenity/form.wgsl) and [finish](../serenity/finish.wgsl). Direct shadows, reflected rays, environment and heat follow the current pose. |
| Render with Loft, current frame | 960 × 416 adaptive lookdev up to four, 1920 × 832 adaptive up to sixteen or fixed sixteen | Same Loft field and light transport as the film. Save the frame to compare at full resolution. |

The film and lab have three rendering paths in addition to the hangar. Check the status under the picture.

- **Native video** plays one of two embedded 2400 × 1040 AV1 movies. Each contains 864 separate frames over 18 seconds. The opening four seconds render at delivery size. For the rest of the shot, scaling the resolved RGB frame before encoding gives each 1200 × 520 pixel its own chroma sample. [Compare the source with the decoded video](drive.md#what-survives-compression). The browser decodes the selected movie and runs its audio clock. Pause holds a decoded frame. Stepping and scrubbing use the 24 fps editing grid and draw the requested pose from the scene.
- **Live WebGPU** runs the interactive lab. It computes at 96 Hz and presents on the browser’s display clock. The CPU option runs the same rules in JavaScript.
- **Render with Loft** traces the field and bakes a still or a 24 fps film on demand. A completed bake takes precedence for its finish.

The instant mesh preview runs without WebGPU. It also handles playback in a source-only build or if the browser cannot decode the embedded AV1. Its smaller sky pass, moving link geometry, reflections and cockpit interior are approximations. The two-sided [bake](transfer.cjs) interpolates the two nearest of four poses and key visibility at eight orbital positions. The player can skip frames to stay on the audio clock. Use the arrows to inspect ignition at frame 312.

**Render with Loft** requires a WebGPU adapter. Film mode bakes all 432 frames into a compressed cache, then enables playback. Keep the tab open. The cache lives in memory until reload. Each finish has its own cache. The default is **Lookdev**, a single 960 × 416 frame. The earlier full-frame draw lost the Metal device on the escape close-up. With paired compute dispatches, **Still** completed that same frame at 1920 × 832 on Apple Metal 3. Frame 247 of the earlier edit used 4.936 primary samples per pixel on average under a ceiling of sixteen. Cancel stops at the next submission. The instant preview and Swarm lab both work without WebGPU.

The [Loft schedule](main.loft) runs ten passes. The [indirect pass](irradiance.wgsl) traces twelve cosine-weighted directions per active cell near the fixed hull. Secondary surfaces contribute material-tinted light with independent visibility at three orbital sun angles. The dispatch covers only the 20 × 10 × 24 workgroups enclosing the fixed hull. A 128³ table packs those three responses and a normal to reject the wrong side of thin surfaces. The moving cage uses analytical heat transfer outside the static bake. Four bloom scales feed the film display transform. The atmospheric layer uses 2048 × 1024 weather data with eleven mip levels.

The camera uses the [shared adaptive sampler](../../stdlib/sampling/adaptive_film.wgsl) with opposing image and shutter offsets. Every pair is centered in time with limits only at the start and end of the take. The original sampling pattern remains available with `quality=0`. This is a custom field renderer using [shared light transport](../../stdlib/render/field_transport.wgsl). Loft’s [cinema path tracer](../../stdlib/engines/cinema_pathtrace.loft) has its own scene query and light interface. The flight schedule does not execute that path integrator. No comparison against Cycles was run.

## Compare the same shot

Choose **Lookdev** for the current pose. It traces the field with the weather and indirect bake enabled. **Still** and **Reference** use the same lighting at 1920 × 832. Reference evaluates the full pattern. Changing the finish preserves the pose. See the [kernel study](../../docs/research/ADAPTIVE_FIELD_FILM.md) and the [field camera controls](../../docs/BANDLIMIT_AND_AA.md#field-cameras-and-motion).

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
agent-build --sim --cpu-cores 4 node scenes/orbital_burn/export.cjs --embed
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-playback.cjs
~~~

For a matched comparison, save the previous playback.mp4 before exporting. [The jump study](drive.md#the-jump) compares the decoded films.

This writes playback.mp4 and playback-chrome.mp4 beside the page. It validates both movies and embeds them into index.html. If interrupted, run the same export command again. Each encoded segment has a fingerprint covering the procedural page, exporter, Chrome and FFmpeg versions, finish and media bytes. The two finishes share the opening and closing segments because the hull is out of view. That saves 360 of the 1,728 frame draws. The exporter joins the picture first, then adds a single continuous stereo track to keep encoder padding out of the joins. The playback check exercises native decoding, transport, switching finishes, entering the lab and recovery from an invalid video. Running build.cjs again restores the procedural build.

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
agent-build --sim --cpu-cores 1 node tools/loft-verify/serenity-compression.cjs out/orbital_burn/{index.html,playback.mp4} out/compression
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

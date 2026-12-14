# Serenity Ultra · Fireflies

[Play Serenity Ultra](../../design_docs/screen_studies/serenity-ultra.html) · [Original Orbital Burn](../../design_docs/screen_studies/orbital.html) · [Gallery](../../design_docs/screen_studies/index.html) · [Hinges](drive.md) · [Planet](weather.md) · [Lighting comparison](../../docs/research/ORBITAL_LIGHT.md) · [Sound](sound.md)

Download the HTML and open it locally in Chrome. The gallery file includes two 48 fps movies, the interactive chamber, the ship, weather and stereo score. **Play** from the poster starts at zero. The poster itself is frame 247. Use the chapter buttons or drag the timeline to watch individual flashes.

| Chapter | Time | What to watch |
| --- | ---: | --- |
| Inside | 0 s | The lens sits in the throat looking forward at the windings. The black core lights first. Watch the embers shed sparks and a wave of orange reach the copper windings. |
| [Bridge](../../design_docs/screen_studies/serenity-ultra.html#bridge) | 3 s | Look through the curved glass at the seats, controls and two cyan displays. |
| Orbit | 4.33 s | The camera cuts wide to reveal the ship and its engine against the rings. |
| Iris | 6 s | The arms bend out, then swing on their journals. Watch light travel across the inside faces. |
| Escape | 10.29 s | 74 of the 633 active sparks have crossed into the hot part of the flow. The orange streaks answer one another outside the glass. |
| Jump | 13 s | After a brief drop in pressure at the nozzle the pilot becomes a blue jet. The front spreads from the point of ignition. |

Space toggles playback. Arrow keys step one frame. Shift with an arrow steps a second. M controls sound and F switches full screen. **Weathered** and **Chrome** switch finishes without moving the camera or resimulating the shot.

![Ten preview frames from the chamber to the jump](../../design_docs/screen_studies/cinema/serenity-ultra-sheet.webp)

## Watch the ignition

Choose **Inside** and press Play for the crackle. Step through frames 12, 18 and 24 for the first wave, or 42, 46 and 48 for the second. Each ember has a dark angular body, a hot fracture, a short tongue of flame and two moving chips. Their light travels across the windings. Look for a brief pale ring where an ember strikes the quartz. The ember rebounds while two fine, curved sparks slip through. [Drag across the glass with and without strikes](../../design_docs/screen_studies/index.html#quartz). The [ember photographs](references.md) show how a spark changes thickness along its path. [Drag to compare the old and new chamber at frame 46](../../design_docs/screen_studies/index.html#embers).

![Heat spreading from the core across the windings](../../design_docs/screen_studies/cinema/serenity-ultra-embers.webp)

## Try the firefly rule

Open [**Swarm lab**](../../design_docs/screen_studies/serenity-ultra.html#swarm). Press **Crackle** or M to hear the chamber. The experiment starts empty. Eight inlets feed the chamber, with the highest concentration near the shaft. **Spawn rate** controls the feed in fireflies per second, and **active** counts the ones still burning. The flow slows as pressure builds. Set the feed to zero and watch the chamber drain. Turn it back up to start a new generation.

Try **Ripple** for a center-out wave, **Tide** for slow echoes, **Cascade** for rapid replies, **Flock** for smaller clusters and **Unison** for the old broad pulse. Switching patterns keeps the fuel and running clocks. Edit a slider to make a custom pattern. **Reset** starts empty with Ripple.

To isolate the ignition signal, press **Reset** and immediately reduce **Radius** to 0.040. Then press **Reset** again and leave it at 0.125. Watch the first pulse. A neighbor must receive the signal to carry the wave farther out. Small flashes between waves come from the embers’ own clocks.

Turn **Clocks** on and drag across the chamber to scramble a patch. Watch the **In sync** meter as the neighbors recover. Switch **Nudge** off, drag again and compare. **Radius** controls how far a flash reaches, **Pull** controls how much of a neighbor’s current phase it adds, and **Echoes** sends a second, weaker signal off the glass. **Back to film** or Escape returns to the same frame. The experiment has its own clock so you can leave it running indefinitely.

The lab selects **WebGPU** when available. Its [four Loft passes](swarm.loft) advance the swarm on the GPU, then draw it directly. Pick **CPU** to try the portable implementation. Changing backend restarts the lab. If WebGPU is unavailable or disconnects the player shows a warning and switches to CPU.

The [film](fireflies.js) uses the same rule with a timed valve, an outside swarm and a launch cue. It records a seeded run at load time to keep scrubbing, rendering and the stereo score together. See the [rule and measurements](drive.md#delayed-replies).

## One hull, two finishes

Open [Bridge](../../design_docs/screen_studies/serenity-ultra.html#bridge) and step forward with the right arrow. The center post moves across the throttle and seats. Six panes cover a cutout in the preview mesh. The field renderer intersects seven interior solids only when the lens sees into the cabin. Glass shifts the apparent depth of the instruments. The rear quartz wall also shifts the submerged fireflies while escaped sparks stay on their original trajectories.

Both finishes share the retro silhouette, moving cage, pod hardware and recessed cockpit. Chrome changes the roughness and reflection of the exposed plates. The enamel has separate wear and normal detail. The preview grew from 48,700 to 55,066 triangles. The comparison uses the earlier player from `0a796a3d` with the new lens at frame 79. Both views use the weathered finish and the same sun angle. [Compare the old and new bridge at the same angle](../../design_docs/screen_studies/index.html#bridge).

![Bridge through the new canopy](../../design_docs/screen_studies/cinema/serenity-ultra-bridge.webp)

| Player mode | Sampling | Light transport |
| --- | --- | --- |
| Play | 1200 × 520 with four depth and coverage samples per hull pixel | A 55,066-triangle approximation of the original retro field. The CPU bake projects 32 directions per vertex onto both sides of the plates, transfers color twice and stores a separate response to engine emission. |
| Render with Loft, film | 1440 × 624 with a cap of eight samples, or 1200 × 520 with a cap of four in fast mode | Traces the [original retro field](../serenity/form.wgsl) and [finish](../serenity/finish.wgsl). Direct shadows, reflected rays, environment and heat follow the current pose. |
| Render with Loft, current frame | 960 × 416 adaptive lookdev up to four, 1920 × 832 adaptive up to sixteen or fixed sixteen | Same Loft field and light transport as the film. Save the frame to compare at full resolution. |

The gallery uses three paths. Check the status under the picture.

- **Native video** plays one of two embedded 1200 × 520 movies. Each contains 864 separately rendered mesh frames over 18 seconds. The browser decodes the selected movie and runs its audio clock. Pause holds a decoded frame. Stepping and scrubbing use the 24 fps editing grid and draw the requested pose from the scene.
- **Live WebGPU** runs the interactive lab. It computes at 96 Hz and presents on the browser’s display clock. The CPU option runs the same rules in JavaScript.
- **Render with Loft** traces the field and bakes a still or a 24 fps film on demand. A completed bake takes precedence for its finish.

The instant mesh preview runs without WebGPU. It also handles playback in a source-only build or if the browser cannot decode the embedded AV1. Its smaller sky pass, moving link geometry, reflections and cockpit interior are approximations. The two-sided [bake](transfer.cjs) interpolates the two nearest of four poses and key visibility at eight orbital positions. The player can skip frames to stay on the audio clock. Use the arrows to inspect ignition at frame 312.

**Render with Loft** requires a WebGPU adapter. Film mode bakes all 432 frames into a compressed cache, then enables playback. Keep the tab open. The cache lives in memory until reload. Each finish has its own cache. The default is **Lookdev**, a single 960 × 416 frame. On the test Mac it saved frame 247 successfully. Earlier larger draws lost the Metal device during the same close-up, including at 1920 × 832. The current player splits the field into smaller draws and lets Cancel stop at the next tile. Full-resolution hardware stability is still unverified. The instant preview and Swarm lab both work without WebGPU.

The [Loft schedule](main.loft) runs ten passes. The [indirect pass](irradiance.wgsl) traces twelve cosine-weighted directions per active cell near the fixed hull. Secondary surfaces contribute material-tinted light with independent visibility at three orbital sun angles. The dispatch covers only the 20 × 10 × 24 workgroups enclosing the fixed hull. A 128³ table packs those three responses and a normal to reject the wrong side of thin surfaces. The moving cage uses analytical heat transfer outside the static bake. Four bloom scales feed the film display transform. The atmospheric layer uses 2048 × 1024 weather data with eleven mip levels.

The camera uses the [shared adaptive sampler](../../stdlib/sampling/adaptive_film.wgsl) with opposing image and shutter offsets. Every pair is centered in time before clipping at edits. The original sampling pattern remains available with `quality=0`. This is a custom field renderer using [shared light transport](../../stdlib/render/field_transport.wgsl). Loft’s [cinema path tracer](../../stdlib/engines/cinema_pathtrace.loft) has its own scene query and light interface. The flight schedule does not execute that path integrator. No comparison against Cycles was run.

## Compare the same shot

Choose **Lookdev** for the current pose. It traces the field with the weather and indirect bake enabled. **Still** and **Reference** use the same lighting at 1920 × 832. Reference evaluates the full pattern. Changing the finish preserves the pose. See the [kernel study](../../docs/research/ADAPTIVE_FIELD_FILM.md) and the [field camera controls](../../docs/BANDLIMIT_AND_AA.md#field-cameras-and-motion).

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

This gives you a small procedural build for iteration. The script generates the player, four-pose light transfer, weather table, compiled shader plan and stereo WAV. The portable gallery copy lives in design_docs/screen_studies/serenity-ultra.html. Run the player for the animation. Without the host tables, the bare Loft schedule opens on the bridge with a scripted drive. The player supplies Weather, Chamber and Swarm for the full shot. Use [the still](../serenity/main.loft) for a standalone inspection of the original hull.

For MP4 export install Playwright locally with pnpm and use Chrome and FFmpeg with libsvtav1. The export script streams lossless frames to the encoder with a fixed picture clock. For the standalone gallery build, run the following after building the player.

~~~sh
agent-build --sim --cpu-cores 2 node scenes/orbital_burn/export.cjs --embed
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-playback.cjs
~~~

This writes playback.mp4 and playback-chrome.mp4 beside the page. It validates both movies and embeds them into index.html. The playback check exercises native decoding, transport, switching finishes, entering the lab and recovery from an invalid video. Running build.cjs again restores the procedural build.

For a single 24 fps MP4, use the first command for the full Loft film or the second for a software proof.

```sh
tools/gpu_lock.sh --cpu-cores 3 node scenes/orbital_burn/export.cjs
agent-build --sim --cpu-cores 3 node scenes/orbital_burn/export.cjs --preview
```

Append `--chrome` for the polished variant, which adds a -chrome suffix. The default files are out/orbital_burn/serenity.mp4 and out/orbital_burn/preview.mp4 respectively. Expect 18 seconds at 24 fps with stereo AAC at 48 kHz.

## Verify the shot

The first check measures how long ignition takes to reach three radii, compares synchronization with and without nudges and exercises shutdown, restart and reverse seeks across deaths. The GPU test compares direct contacts with an all-pairs calculation. It checks echo timing, gesture selection, deterministic restart, shutdown, venting and the indirect draw. The browser study checks matching pixels across scrubs, finish changes and a visit to the lab. It saves WebPs in `out/serenity-ultra/`. The ember study captures all 72 opening frames and writes color measurements and a contact sheet under `out/embers/`. Append `--before path/to/older-player.html` to compare. The final check runs the compiled WGSL on SwiftShader and compares the linear spark contributions with tile culling enabled against every emitter in the shutter. It includes an empty frame after venting.

```sh
node tools/loft-verify/serenity-emission.cjs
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

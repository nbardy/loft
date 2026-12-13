# Serenity · Orbital burn

[Open the offline film](../../design_docs/screen_studies/orbital.html) · [Gallery](../../design_docs/screen_studies/index.html) · [Hinges](drive.md) · [Planet](weather.md) · [Lighting comparison](../../docs/research/ORBITAL_LIGHT.md) · [Sound](sound.md)

Open the downloaded HTML in Chrome. It contains the scene, the weather bake and the score. Toggle **Weathered** and **Chrome** to compare the same retro hull, camera pose and drive opening. A finish switch keeps the clock where it was. Press **Play** for a live software preview. The poster shows frame 32. Play from the poster starts at the beginning. Choose **Iris** to watch the eight leaves unfold, or **Jump** to go to the shock front. Space toggles playback. The arrow keys step one frame, Shift with an arrow steps a second, M controls sound and F switches to full screen.

![Twelve frames from the software preview, from approach through ignition](../../design_docs/screen_studies/cinema/orbital.webp)

## One hull, two finishes

![Matched preview frames. Weathered on the left and chrome on the right](../../design_docs/screen_studies/cinema/orbital-finishes.webp)

Both finishes preserve the bridge, red collar, inset windows, docked shuttles, engraved seams, induction chamber and skids. Chrome changes the reflectance and roughness of exposed metal. The earlier ceramic redesign remains a separate archived still. It is absent from this film.

| Player mode | Sampling | Light transport |
| --- | --- | --- |
| Play | 1200 × 520 with four depth and coverage samples per hull pixel | A 31,272-triangle approximation of the original retro field. The CPU bake projects 32 directions per vertex onto both sides of the plates, transfers color twice and stores a separate response to engine emission. |
| Render with Loft, film | 1440 × 624 with a cap of eight samples, or 1200 × 520 with a cap of four in fast mode | Traces the [original retro field](../serenity/form.wgsl) and [finish](../serenity/finish.wgsl). Direct shadows, reflected rays, environment and heat follow the current pose. |
| Render with Loft, current frame | 960 × 416 adaptive lookdev up to four, 1920 × 832 adaptive up to sixteen or fixed sixteen | Same Loft field and light transport as the film. Save the frame to compare at full resolution. |

The instant mesh preview runs without WebGPU. Its smaller sky pass, moving link geometry, reflections and cockpit interior are approximations. The two-sided [bake](transfer.cjs) interpolates open and closed poses and key visibility at eight orbital positions. The player can skip frames to stay on the audio clock. Use the arrows to inspect ignition at frame 312.

**Render with Loft** requires a WebGPU adapter. Film mode bakes all 432 frames into a compressed cache, then enables playback. Keep the tab open. The cache lives in memory until reload. Each finish has its own cache. A single still is the quickest way to check your adapter.

The [Loft schedule](main.loft) runs ten passes. The [indirect pass](irradiance.wgsl) traces twelve cosine-weighted directions per active cell near the fixed hull. Secondary surfaces contribute material-tinted light with independent visibility at three orbital sun angles. The dispatch covers only the 20 × 10 × 24 workgroups enclosing the fixed hull. A 128³ table packs those three responses and a normal to reject the wrong side of thin surfaces. The moving cage uses analytical heat transfer outside the static bake. Four bloom scales feed the film display transform. The atmospheric layer uses 2048 × 1024 weather data with eleven mip levels.

The camera uses the [shared adaptive sampler](../../stdlib/sampling/adaptive_film.wgsl) with opposing image and shutter offsets. Every pair is centered in time before clipping at edits. The original camera remains available with `quality=0`. This is a custom field renderer using [shared light transport](../../stdlib/render/field_transport.wgsl). Loft’s [cinema path tracer](../../stdlib/engines/cinema_pathtrace.loft) has its own scene query and light interface. The flight schedule does not execute that path integrator. No comparison against Cycles was run.

## Compare the same shot

Choose **Lookdev** for the current pose. It traces the field with the weather and indirect bake enabled. **Still** and **Reference** use the same lighting at 1920 × 832. Reference evaluates the full pattern. Changing the finish preserves the pose. See the [kernel study](../../docs/research/ADAPTIVE_FIELD_FILM.md) and the [field camera controls](../../docs/BANDLIMIT_AND_AA.md#field-cameras-and-motion).

After building the player, run the included study with Playwright and Chrome. It records the real sample count in the linear target, uses display bytes before compression to compare images, and writes a matched WebP sheet plus an 8× error view under `out/orbital_burn/`. The final two frames measure change over one frame. No timing claim follows from this study.

```sh
tools/gpu_lock.sh node scenes/orbital_burn/study.cjs 240x104 1.333 9.66 13.125 13.1667
```

## Reproduce

From the repository root with Node, a C11 compiler and a lab Loft binary, run the following. Set the LOFT environment variable to use a different executable.

```sh
node scenes/orbital_burn/build.cjs
open out/orbital_burn/index.html
```

The script generates the player, two-pose mesh light transfer, packed weather table, compiled shader plan and stereo WAV. To refresh the checked-in gallery, copy the generated HTML to design_docs/screen_studies/orbital.html after review. Launching main.loft without initializing the Weather table leaves out the authored weather.

For MP4 export install Playwright locally with pnpm and use Chrome and FFmpeg with libsvtav1. The export script streams lossless frames to the encoder with a fixed picture clock. Use the first command for the full Loft film or the second for a software proof.

```sh
tools/gpu_lock.sh --cpu-cores 3 node scenes/orbital_burn/export.cjs
agent-build --sim --cpu-cores 3 node scenes/orbital_burn/export.cjs --preview
```

Append `--chrome` for the polished variant, which adds a -chrome suffix. The default files are out/orbital_burn/serenity.mp4 and out/orbital_burn/preview.mp4 respectively. Expect 18 seconds at 24 fps with stereo AAC at 48 kHz.

## What changed in review

| Cue | First observation | Change |
| --- | --- | --- |
| Orbit, 0–6 s | The moon left during the fade. The projected area of the planet occupied a few degrees of the weather map. | Move the moon onto the opening arc. Layer in shorter wind features. Stagger two latitude wraps to avoid stretching a storm into a stripe. |
| Iris, 6–10.625 s | The bright shoulder of the film curve hid the idle pulse. | Lower the trough to dark copper. A visible moving heat band runs along the core. Cool the emission as charge builds. |
| Charge, 10.625–13 s | The first optical flare anticipated the bass impact during the hush. | Gate the flare at the end of the pause. The score hits 1.7 milliseconds into frame 312. |
| Jump, 13–18 s | A fixed vanishing point separated the final spark from the receding hull. | Keep the shock in the coasting frame and the plume on the ship. Start the last spark on the nozzle and converge on the vanishing point. |

## Coverage and lighting checks

The first preview scaled a 1200 × 520 raster to 960 × 416. The new resolve explicitly averages four samples, including transparent samples at silhouettes. The instant preview uses the same vertices and depth tests under both finishes. At frames 20, 232 and 298, the two coverage masks matched at every pixel. Respectively 1651, 2584 and 1791 pixels had partial coverage. With direct visibility unchanged, disabling both indirect color and core return changed 21,557 of 58,125 covered pixels at frame 298 by more than two RGB levels on average.

The old preview switched on a fixed-width stroke just before the shock. The charge now starts with a pilot jet. At frames 255, 267, 278, 289 and 298 the projected nozzle-to-tip distance is 62, 128, 253, 375 and 423 pixels at 1200 × 520. The jet falls back to 43 pixels during the hush. Increasing the length and opening angle together leaves enough space for bright compression bands and a violet shear layer.

## Light and atmosphere

The [matched study](../../docs/research/ORBITAL_LIGHT.md) isolates the compiled sky shader, compares the preview at the same four poses and measures lighting queries at fixed camera sampling. The preview now separates light from the visible planet and sky. The orbital shader shares the cloud, ring shadow and atmosphere calculation between camera and glossy reflections. Rebuild both the light transfer and packed weather when updating from a previous player.

## Loft lessons

Share the field shape operations and material response in [field_geometry.wgsl](../../stdlib/render/field_geometry.wgsl). The still rig and flight rig need different cameras, trace bounds and shutter logic. Both can reuse the same [light transport](../../stdlib/render/field_transport.wgsl). The original zero-drive view stays closed.

The next reusable pieces are a portable packed table binding for stills and films, a schedule player that owns target dimensions and parameter offsets, and a common clock for cuts and audio cues. The browser currently mirrors camera and drive timing in [preview.js](preview.js). Keep it aligned with [camera.wgsl](camera.wgsl). The ship's moving sector IDs, cone reach and occupancy bounds are specific to this model.

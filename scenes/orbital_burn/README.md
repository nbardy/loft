# Serenity · Orbital burn

[Open the offline film](../../design_docs/screen_studies/orbital.html) · [Gallery](../../design_docs/screen_studies/index.html) · [Hinges](drive.md) · [Planet](weather.md) · [Sound](sound.md)

Open the downloaded HTML in Chrome. It contains the scene, the weather bake and the score. Press **Play** for a live software preview. The poster shows frame 32. Play from the poster starts at the beginning. Choose **Iris** to watch the eight leaves unfold, or **Jump** to go to the shock front. Space toggles playback. The arrow keys step one frame, Shift with an arrow steps a second, M controls sound and F switches to full screen.

![Twelve frames from the software preview, from approach through ignition](../../design_docs/screen_studies/cinema/orbital.webp)

## Two paths through the shot

The live preview uses a triangle mesh with a depth buffer, a smaller sky pass and an approximation of the optics. It runs without WebGPU. Slow machines can skip frames to stay on the audio clock. Use the arrows to inspect the ignition at frame 312.

Select **Current frame** and **Render with Loft** for a four-sample 1920 × 832 still. **Film** runs all 432 frames first, then plays them from a compressed cache. The 1440 × 624 setting uses four samples per frame, shutter timing and the full material pass. A complete bake may take several minutes. Keep this tab open. The frame cache lives in memory until reload. WebGPU requires a supported browser and an available adapter. Confirm an adapter by trying one still before running the full film.

The WebGPU path consumes the compiled [Loft schedule](main.loft). Its ten passes build indirect light, trace the original [Serenity Modern](../serenity_modern/form.wgsl) field with the moving drive, reconstruct bloom at four scales and apply the film display transform. A 128³ volume holds cosine-weighted return light around the fixed hull. Only cells near the surface trace the sixteen cone directions. The moving drive is outside that approximation. Its radiance, direct shadows and reflections stay live. The atmospheric layer uses 2,048 × 1,024 baked cloud data with 11 mip levels. A second, shorter scale of the same wind field supplies storm detail at orbital altitude.

## Reproduce

From the repository root with Node, a C11 compiler and a lab Loft binary, run the following. Set the LOFT environment variable to use a different executable.

```sh
node scenes/orbital_burn/build.cjs
open out/orbital_burn/index.html
```

The script generates the player, packed weather table, compiled shader plan and stereo WAV. To refresh the checked-in gallery, copy the generated HTML to design_docs/screen_studies/orbital.html after review. Launching main.loft without initializing the Weather table leaves out the authored weather.

For MP4 export install Playwright locally with pnpm and use Chrome and FFmpeg with libsvtav1. The export script streams lossless frames to the encoder with a fixed picture clock. Use the first command for the full Loft film or the second for a software proof.

```sh
tools/gpu_lock.sh --cpu-cores 3 node scenes/orbital_burn/export.cjs
agent-build --sim --cpu-cores 3 node scenes/orbital_burn/export.cjs --preview
```

The files are out/orbital_burn/serenity.mp4 and out/orbital_burn/preview.mp4 respectively. Expect 18 seconds at 24 fps with stereo AAC at 48 kHz.

## What changed in review

| Cue | First observation | Change |
| --- | --- | --- |
| Orbit, 0–6 s | The moon left during the fade. The projected area of the planet occupied a few degrees of the weather map. | Move the moon onto the opening arc. Layer in shorter wind features. Stagger two latitude wraps to avoid stretching a storm into a stripe. |
| Iris, 6–10.625 s | The bright shoulder of the film curve hid the idle pulse. | Lower the trough to dark copper. A visible moving heat band runs along the core. Cool the emission as charge builds. |
| Charge, 10.625–13 s | The first optical flare anticipated the bass impact during the hush. | Gate the flare at the end of the pause. The score hits 1.7 milliseconds into frame 312. |
| Jump, 13–18 s | A fixed vanishing point separated the final spark from the receding hull. | Keep the shock in the coasting frame and the plume on the ship. Start the last spark on the nozzle and converge on the vanishing point. |

## Loft lessons

Share the field shape operations and material response in [field_geometry.wgsl](../../stdlib/render/field_geometry.wgsl). The still rig and flight rig need different cameras, trace bounds and shutter logic. Both can reuse the same [light transport](../../stdlib/render/field_transport.wgsl). The original zero-drive view stays closed.

The next reusable pieces are a portable packed table binding for stills and films, a schedule player that owns target dimensions and parameter offsets, and a common clock for cuts and audio cues. The browser currently mirrors camera and drive timing in [preview.js](preview.js). Keep it aligned with [camera.wgsl](camera.wgsl). The ship's moving sector IDs, cone reach and occupancy bounds are specific to this model.

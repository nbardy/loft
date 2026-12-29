# North Shore v6 · Cedar Bend

The [study viewer](../out/studies/shore-clearing-20261228/index.html) opens on the 1152 × 648 Cinema print at 24 samples per pixel. **Show raw paths** reveals its unfiltered exposure. **Creek** shows the live frame at 1600 × 900. **Sampling** uses two raw 32-sample exposures of the same scene. The earlier lighting and baseline have their original cameras and serve as visual comparisons only.

## Why the middle went black

The stone mesh folded back into a groove. The material placed a dark band along the same curve. The revised face has shallow ledges, a solid lower half and a level seat under the lantern. A fallen cedar now follows the bank. Two trunks were in the channel and a third hid the bend. Moving these trees made a path for the eye from the near water to the mist. The new orbit target is (−0.21, 1.29, −1.60) m with a 6.25 m radius, a 1 m rise and a 43° vertical field of view.

The previous study measured agreement with Cinema. It did not establish a pleasing exposure. The revised scene keeps the directional RGB bake and the 1.76 film multiplier. An opening in the upper canopy sets the footprint of the sun, skylight and light in mist. The key catches the fern beside the lantern. Sky along the horizon fades into distant forest. Both cameras account for haze in reflected paths over water. The near creek keeps a quiet surface between submerged rocks.

## Paired sampling test

At an ordinary surface the previous integrator depended on the next scattered ray to find a gap in the canopy. It also sometimes multiplied a noisy correction to a plant's sun visibility by four. Cinema now traces that shadow directly. The first two non-specular opportunities in bounces 0 and 1 each get an extra sky ray. Its density is a mixture of cosine sampling around world up and uniform area sampling on the canopy ellipse, converted to solid angle. Sky and material rays use balance weights only on direct escapes. Wet surfaces add a sampling lobe for the film. Roulette begins at the third hit. This increases the work per path.

Both runs used the same 640 × 360 camera, scene, mist, water, shaders for material evaluation, and display curve. The control uses the earlier integrator and its visibility hint. Each capture contains the same first 16 paths as its 32-path continuation. The input to the score was the pair of linear half-float RGB readbacks per run. The display measurements used lossless PNGs.

| Measure before denoising | Previous integrator | Revised integrator |
| --- | ---: | ---: |
| Mean linear luminance at 32 samples | 0.035208 | 0.035251 |
| RMS luminance change from 16 to 32 | 0.014073 | 0.006706 |
| Median absolute display change, levels out of 255 | 8.43 | 3.43 |
| 90th percentile absolute display change | 26.27 | 10.28 |

The 52.35% drop in RMS measures stability at equal sample counts. It does not establish performance at equal wall time or error relative to a converged reference. A separate fix scrambles each new block of 256 Sobol points. That bug could not have caused the grain in the earlier 128-sample image. The guided HDR filter uses color, albedo and normals before the display curve. It is only applied to the offline print.

## Verification and replay

- Apple M4, Metal, shared machine. The live frame survived an 18° orbit and return byte for byte at 640 × 360. Views at −10.5°, 0° and +18° were inspected. All 230,400 film counts read 16, then 32. A camera move during a readback cleared every count and the next sample restarted each at one.
- GPU tests passed for all 48 Sobol dimensions and directional irradiance (maximum residual 4.77 × 10⁻⁷). Both scene entry points and both grammar recognizers passed. The full repository run stopped at the machine's ten-minute limit during the grammar sweep. No frozen image approvals changed.
- Local evidence lives under `out/studies/shore-clearing-20261228`. Preserve the raw planes and `sampler-control` for replay. From the main checkout with the lab binaries available, run `study.py` with fresh names beginning with `live` and `cinema` under the GPU scheduler. The score script reads the saved `original-sampling` and `cinema2` directories. Use the following commands to rescore those captures and make a new print with the local CPU denoiser.

```sh
D="$PWD/out/studies/shore-clearing-20261228"
export PATH="$D/oidn/oidn-2.5.1.arm64.macos/bin:$PATH"
export OIDN_DEFAULT_DEVICE=cpu OIDN_DEVICE_METAL=0 OIDN_NUM_THREADS=2
uv run --no-project --with pillow --with numpy python "$D/compare.py"
~/.local/bin/agent-build --gpu-burst --gpu-util 50 --cpu-cores 2 --mem 1.2 \
  --max-minutes 5 "Cedar Bend print" uv run --no-project --with numpy --with pillow \
  python scenes/north_shore_v6/cinema.py "$D/reprint" --spp 24 --batch 2 \
  --size 1152x648 --keep-intermediates
```
